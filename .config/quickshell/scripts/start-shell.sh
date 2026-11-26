#!/usr/bin/env bash
# Starts the shell (qs) only once niri has a GPU renderer, i.e. lists an output.
# A qs started earlier falls back to Mesa's llvmpipe for its whole life: bars and
# panels drawn by the CPU (Gotchas → "Shell started before niri has a GPU…",
# THEMES.md → Q4). Seen 2026-11-17: niri's renderer came 12 s after its start.
#
# startup.kdl: spawn-sh-at-startup "QS_LOCK_AT_START=1 … bash ~/.config/quickshell/scripts/start-shell.sh"
# Arguments go to qs unchanged. Not under niri (no NIRI_SOCKET): starts qs at once.
# Waits at most WAIT_MAX seconds, then starts qs anyway: the login lock must come
# up, GPU or not. lock-watchdog.sh counts this script as "the shell is starting"
# (its MAX_WAIT is longer than WAIT_MAX).
WAIT_MAX=${QS_GPU_WAIT_MAX:-20}

log() {
    logger -t start-shell "$*" 2>/dev/null
    [ "${QS_LOCK_TIMING:-}" = 1 ] &&
        printf '%9.3f  start-shell: %s\n' "$(cut -d' ' -f1 /proc/uptime)" "$*" >> "${XDG_CACHE_HOME:-$HOME/.cache}/lock-timing.log"
}
now() { cut -d' ' -f1 /proc/uptime; }

if [ -n "${NIRI_SOCKET:-}" ]; then
    # for lock-watchdog.sh: "the shell is starting" while this waits (exec keeps the PID,
    # so afterwards the same PID is qs). Private runtime dir only, like the login-lock marker.
    [ -n "${XDG_RUNTIME_DIR:-}" ] && echo $$ > "$XDG_RUNTIME_DIR/quickshell-start-shell.pid"
    t0=$(now) waited=ok
    # an output has a "name" key; before the renderer is up niri answers {} (or nothing)
    until niri msg --json outputs 2>/dev/null | grep -q '"name"'; do
        if awk -v a="$t0" -v b="$(now)" -v m="$WAIT_MAX" 'BEGIN { exit !(b - a >= m) }'; then
            log "no output after ${WAIT_MAX}s: starting qs anyway (it may render in software)"
            waited=timeout; break
        fi
        sleep 0.1
    done
    [ "$waited" = ok ] && log "outputs ready after $(awk -v a="$t0" -v b="$(now)" 'BEGIN { printf "%.1f", b - a }')s"
fi
exec qs "$@"
