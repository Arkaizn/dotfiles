#!/usr/bin/env bash
# Run a shell snippet on servers over SSH (the Servers app's "Run command").
# Prints the same JSON lines as manage-svs.sh --json, so the app's activity panel
# shows it: start, phase, log (each output line), result, done.
#
#   run-command.sh <title> <snippet> <name|dest|port>...
#
# Every server at once; BatchMode (keys only, never a password prompt).
# A server can be cut off: create abort.<name> (or abort._all) in the control folder
# ("ctl" of the start event, in $XDG_RUNTIME_DIR); its ssh is killed and it's reported as
# aborted. The snippet goes to `bash -s` on the server through stdin, never into a
# command line.
# With SVS_DATA (the engine's data folder, set by the Servers app) it keeps to the
# engine's locks (lib/parallel.sh): one changing task per server (servers.json
# policy.oneTaskPerServer, default on: it waits, `wait` event reason "server"), and a
# server whose update holds every other task (holdOthers, reason "hold").
set -uo pipefail

title=$1 snippet=$2
shift 2
command -v jq >/dev/null || { echo '{"event":"error","error":"jq is missing"}'; exit 1; }

ev() { jq -cn "$@"; }
names=()
for spec in "$@"; do names+=("${spec%%|*}"); done
ctl=$(mktemp -d -p "${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR is not set}" svs-cmd.XXXXXXXX) || exit 1
trap 'rm -rf "$ctl"' EXIT
ev --arg t "$title" --arg ctl "$ctl" --args '{event: "start", mode: "command", title: $t, servers: $ARGS.positional, ctl: $ctl}' "${names[@]}"
is_aborted() { [ -e "$ctl/abort._all" ] || [ -e "$ctl/abort.$1" ]; }

locks=""
one_task=1
if [ -n "${SVS_DATA:-}" ] && [ -d "$SVS_DATA" ]; then
  locks="$SVS_DATA/state/locks"
  mkdir -p "$locks"
  # (not `// true`: jq's // treats false as missing, so an explicit false would read as true)
  [ "$(jq -r 'if .policy.oneTaskPerServer == false then "false" else "true" end' "$SVS_DATA/servers.json" 2>/dev/null)" = false ] && one_task=0
fi
wait_ev() { # wait_ev <server> <reason> <text> <for…>
  local s=$1 r=$2 t=$3
  shift 3
  ev --arg s "$s" --arg r "$r" --arg t "$t" --args '{event: "wait", server: $s, reason: $r, for: $ARGS.positional, text: $t}' "$@"
}
held() { [ -e "$locks/$1" ] && ! flock -n "$locks/$1" true; }

# take_locks <name> — the engine's locks for this server (nothing without SVS_DATA);
# 1 = aborted while waiting
take_locks() {
  local name=$1 said="" who fd
  [ -n "$locks" ] || return 0
  [[ "$name" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || return 1   # never a lock path from a bad name
  exec {fd}>> "$locks/server.$name"
  if [ "$one_task" = 1 ]; then
    until flock -n "$fd"; do
      [ "$said" = server ] || { wait_ev "$name" server "waits for another task on $name to finish" "$name"; said=server; }
      is_aborted "$name" && return 1
      sleep 2
    done
  else
    flock -n -s "$fd" || true
  fi
  while :; do
    if held intent; then
      who=$(cat "$locks/intent.name" 2>/dev/null)
      [ "$said" = "hold$who" ] || { wait_ev "$name" hold "waits for ${who:-another server}" ${who:+"$who"}; said="hold$who"; }
    else
      exec {fd}>> "$locks/world"
      flock -n -s "$fd" && break
      exec {fd}>&-
    fi
    is_aborted "$name" && return 1
    sleep 2
  done
  exec {fd}>> "$locks/work.$name"
  flock -n -s "$fd" || true
  return 0
}

run_one() {
  local name=$1 dest=$2 port=$3 rc start=$SECONDS
  echo "$BASHPID" > "$ctl/pid.$name"
  take_locks "$name" || return 130      # aborted while it waited: the main process reports it
  ev --arg s "$name" '{event: "phase", server: $s, text: "running"}'
  printf '%s\n' "$snippet" | ssh -T -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new \
      -p "$port" -- "$dest" 'bash -s' 2>&1 \
    | while IFS= read -r line; do
        ev --arg s "$name" --arg t "$line" '{event: "log", level: "info", server: $s, text: $t}'
      done
  rc=${PIPESTATUS[1]}
  is_aborted "$name" && return 130      # cut off: the main process reports it
  : > "$ctl/done.$name"
  ev --arg s "$name" --argjson rc "$rc" --argjson sec "$((SECONDS - start))" \
    '{event: "result", server: $s, status: (if $rc == 0 then "ok" elif $rc == 255 then "unreachable" else "failed" end),
      problems: (if $rc == 0 then [] elif $rc == 255 then ["SSH failed"] else ["exit \($rc)"] end), seconds: $sec}'
  return "$rc"
}

failed=0
pids=()
for spec in "$@"; do
  IFS='|' read -r name dest port <<< "$spec"
  [[ "$name" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ && "$port" =~ ^[0-9]+$ && -n "$dest" && "$dest" != -* ]] || {
    ev --arg s "$name" '{event: "result", server: $s, status: "failed", problems: ["bad server entry"]}'; failed=1; continue; }
  run_one "$name" "$dest" "$port" &
  pids+=($!)
done
# wait for them; cut off the ones that get aborted
while [ -n "$(jobs -rp)" ]; do
  for name in "${names[@]}"; do
    if is_aborted "$name" && [ -s "$ctl/pid.$name" ] && [ ! -e "$ctl/done.$name" ]; then
      p=$(cat "$ctl/pid.$name"); rm -f "$ctl/pid.$name"
      pkill -TERM -P "$p" 2>/dev/null
      ev --arg s "$name" '{event: "result", server: $s, status: "aborted", problems: [], seconds: 0}'
    fi
  done
  sleep 0.5
done
# a server that saw its abort itself (while it waited for a lock, or right as its ssh
# ended) and was the last job left: the loop above never got to report it
for name in "${names[@]}"; do
  if is_aborted "$name" && [ -e "$ctl/pid.$name" ] && [ ! -e "$ctl/done.$name" ]; then
    rm -f "$ctl/pid.$name"
    ev --arg s "$name" '{event: "result", server: $s, status: "aborted", problems: [], seconds: 0}'
  fi
done
for p in "${pids[@]}"; do wait "$p"; rc=$?; [ "$rc" -eq 0 ] || [ "$rc" -eq 130 ] || failed=1; done

ev --argjson f "$failed" '{event: "done", mode: "command", result: (if $f == 0 then "OK" else "FAILED" end), exit: $f}'
exit "$failed"
