# --json: machine-readable output for the Quickshell "Servers" app.
#
# stdout carries only JSON lines (one object per line, each with an "event" key);
# everything a person would read goes to the run log instead. Events:
#   start      { mode, servers, log, ctl }            ctl: the run's control folder (in
#                $XDG_RUNTIME_DIR): create abort.<server> (or abort._all) in it to stop at the
#                next safe point
#   log        { level: info|ok|warn|error|title, text, server? }
#   phase      { server, text, log? }                 what a server is doing (the live line)
#   step       { server, n, of, key, name, state: now|skip, log? }   the server's step; the
#                first step of a server in a run carries log (its own output file). Keys:
#                update (of 8): look checks snapshot images containers packages reboot verify
#                (with a reboot coming, containers is skip and the recreate happens inside
#                reboot; when no reboot is needed after all, containers comes again as now
#                after packages) · scan (of 4, of 5 with --checks): connect packages reboot
#                containers checks · check (of 1): checks
#   wait       { server, reason: server|wave|host|guests|hold, for: [names], text }
#                the server waits (ended by its next step)
#   plan       { waves: [[names]], groups: [[[names]]] }   groups: the configured wave groups
#                (servers.json waveGroups), each with this run's waves (may be empty)
#   hold       { group, because: [names] }            later groups are not started: a server
#                of an earlier group failed or was rolled back
#   verify     { server, until (epoch seconds), timeout (seconds) }   the update waits until
#                then for everything to be healthy again
#   ask        { id, server, question, detail, options: [labels], answer: <file to write the
#                chosen label into>, timeout }      (--ask: answer by writing that file)
#   asked      { id, server, answer, timeout }       (the question is settled)
#   aborted    { server }                            (its scan was cut off by the user)
#   scan       { server, reachable, error, pm, os: { id, name }, docker, proxmox, pbs, reboot,
#                packages: [{ name, old, new, security }], containers: [{ name, project, service,
#                image, oldVersion, newVersion, oldId, newId, state: pulled | remote }],
#                plain: [{ name, image, oldId, oldVersion }] (docker run containers with a newer image),
#                aio: [{ name, image, oldId, oldVersion }] (Nextcloud AIO containers with a newer image),
#                skipped: [{ name, kind: plain | aio | missing, reason }], warnings, time }
#   check      { server, reachable, checks: [{ type, name, target, ok, detail }],
#                containers: [{ name, status, health }], issues, time, during? }
#                (during: "verify" = a round of an update's verification; not kept in state/)
#   result     { server, status, summary (one sentence), look: [{ kind, name }], reboot, snapshot,
#                packages, containers, problems, notes, log, seconds }   (update: one per
#                finished server; status held = not started, see hold)
#   snapshots  { snapshots: [{ id, node, tool, vmid, name, snapshot, ageDays }], pools }
#   deleted    { id, ok }
#   error      { error }
#   done       { mode, result, report?, log, exit }
# The latest scan / check of every server is also kept in state/last-scan.json and
# state/last-check.json ({ servers: { <name>: <scan / check event> } }), merged per server
# as soon as it is done (under state/.lock), so scans and updates may run side by side.

JSON=0
STATE_DIR="$DATA_DIR/state"

# emit <jq args…> <filter> — print one JSON event (only with --json). fd 3 is the
# real stdout: in --json mode fd 1 goes to the run log so stray output can't mix in.
emit() {
  [ "$JSON" = 1 ] || return 0
  jq -cn "$@" >&3
}

# say's colours → a level
level_of() {
  case "$1" in
    1) echo error ;; 2) echo ok ;; 3) echo warn ;; title) echo title ;; *) echo info ;;
  esac
}

emit_log() { # emit_log <colour|title> <text>
  emit --arg l "$(level_of "$1")" --arg t "$2" --arg s "${WORKER_SERVER:-}" \
    '{event: "log", level: $l, text: $t} + (if $s != "" then {server: $s} else {} end)'
}

# scan_json <server> <raw scan file> — the scan event of one server
scan_json() {
  jq -Rnc --arg s "$1" --arg time "$(date -Iseconds)" '
    [inputs] as $l |
    def f($t): $l | map(select(startswith($t + "|")) | .[($t | length) + 1:]);
    f("SEC") as $sec |
    { event: "scan", server: $s, time: $time,
      reachable: (f("UNREACHABLE") | length == 0),
      error: (f("UNREACHABLE")[0] // null | if . then gsub("[\\r\\n]+$"; "") else . end),
      pm: (f("PM")[0] // null),
      os: (f("OS")[0] // "" | split("|") | {id: (.[0] // ""), name: (.[1:] | join("|"))}),
      docker: (f("DOCKER") | length > 0),
      proxmox: (f("PROXMOX") | length > 0),
      pbs: (f("PBS") | length > 0),
      reboot: (f("REBOOT")[0] == "1"),
      packages: [f("PKG")[] | (capture("^(?<name>\\S+) (?<old>\\S+) -> (?<new>\\S+)") // {name: ., old: "", new: ""})
                 | . + {security: (.name as $n | $sec | any(. == $n))}],
      containers: [f("CTUPD")[] | split("|")
                   | {name: .[0], project: .[1], service: .[2], image: .[3], oldId: .[4], newId: .[5],
                      oldVersion: .[6], newVersion: .[7], state: (.[10] // "pulled")}],
      plain: [f("PLAINUPD")[] | split("|") | {name: .[0], image: .[1], oldId: .[2], oldVersion: .[3]}],
      aio: [f("AIOUPD")[] | split("|") | {name: .[0], image: .[1], oldId: .[2], oldVersion: .[3]}],
      skipped: [f("CTSKIP")[] | split("|") | {name: .[0], kind: .[1], reason: (.[2:] | join("|"))}],
      warnings: f("WARN") }' < "$2"
}

# check_json <server> <reachable 0|1> [phase] [issues] — the check event of one server
# (after run_checks <server> <phase>; default pre, issues default R_ISSUES)
check_json() {
  local s="$1" ph="${3:-pre}" type name target expect st
  {
    while IFS=$'\t' read -r type name target expect; do
      [ -n "$type" ] || continue
      st=${CHECK[$ph|$s|$name]}
      jq -cn --arg t "$type" --arg n "$name" --arg g "$target" --arg st "$st" \
        '{kind: "check", type: $t, name: $n, target: $g, ok: ($st == "ok"), detail: ($st | sub("^fail: "; ""))}'
    done <<< "$(check_lines "$s")"
    printf '%s\n' "${CTSTATE[$ph|$s]}" | jq -Rc 'select(startswith("STATE|")) | split("|")
      | {kind: "ct", name: .[1], status: .[2], health: .[3]}'
  } | jq -sc --arg s "$s" --argjson r "$([ "$2" = 1 ] && echo true || echo false)" \
       --arg issues "${4-${R_ISSUES[$s]}}" --arg time "$(date -Iseconds)" '
    { event: "check", server: $s, time: $time, reachable: $r,
      checks: [.[] | select(.kind == "check") | del(.kind)],
      containers: [.[] | select(.kind == "ct") | del(.kind)],
      issues: ($issues | split("\n") | map(select(length > 0))) }'
}

# state_merge <file name> <event file…> — merge events into state/<file> by server
state_merge() {
  local file="$STATE_DIR/$1" tmp
  shift
  [ $# -gt 0 ] || return 0
  mkdir -p "$STATE_DIR"
  (
    flock 8
    tmp=$(mktemp "$file.XXXX")
    { [ -s "$file" ] && cat "$file" || echo '{"servers": {}}'; cat "$@"; } \
      | jq -s '.[0] as $old | reduce .[1:][] as $e ($old; .servers[$e.server] = $e)' > "$tmp" \
      && mv "$tmp" "$file" || rm -f "$tmp"
  ) 8> "$STATE_DIR/.lock"
}

# state_mark_stale <server…> — after an update: the last scan of these is out of date
state_mark_stale() {
  local file="$STATE_DIR/last-scan.json" tmp
  [ -s "$file" ] && [ $# -gt 0 ] || return 0
  (
    flock 8
    tmp=$(mktemp "$file.XXXX")
    jq --args '.servers |= with_entries(if (.key | IN($ARGS.positional[])) then .value.stale = true else . end)' \
      "$@" < "$file" > "$tmp" && mv "$tmp" "$file" || rm -f "$tmp"
  ) 8> "$STATE_DIR/.lock"
}

# ── steps and waits (what the app's Activity page shows per server) ─────────────────
# STEP_MODE (update | scan | check) picks the step list; the names are the display text.
STEP_MODE=update
step_list() {
  case "$STEP_MODE" in
    update) printf '%s\n' "look|Look" "checks|Checks before" "snapshot|Snapshot" "images|Images" \
              "containers|Containers" "packages|Packages" "reboot|Reboot" "verify|Verify" ;;
    scan)   printf '%s\n' "connect|Connect" "packages|Packages" "reboot|Reboot needed?" "containers|Containers" "checks|Health checks" ;;
    check)  printf '%s\n' "checks|Health checks" ;;
  esac
}
step_of() {
  case "$STEP_MODE" in update) echo 8 ;; scan) [ "${WITH_CHECKS:-0}" = 1 ] && echo 5 || echo 4 ;; *) echo 1 ;; esac
}

# step <server> <n> [now|skip] — the step event. The first one of a server in this run
# carries its output file. Markers in $RUN_DIR (stepped.<server>, step.<server>.<n>) make
# this work across the worker processes and pipelines that send them.
declare -A STEP_SENT
step() {
  local s="$1" n="$2" st="${3:-now}" key name log=""
  STEP_SENT[$s|$n]=1
  : > "$RUN_DIR/step.$s.$n"
  IFS='|' read -r key name <<< "$(step_list | sed -n "${n}p")"
  log "[step] $s $n/$(step_of) $name ($st)"
  [ "$JSON" = 1 ] || return 0
  if [ ! -e "$RUN_DIR/stepped.$s" ]; then
    : > "$RUN_DIR/stepped.$s"
    log=$(server_log "$s")
  fi
  emit --arg s "$s" --argjson n "$n" --argjson of "$(step_of)" --arg k "$key" --arg nm "$name" --arg st "$st" --arg log "$log" \
    '{event: "step", server: $s, n: $n, of: $of, key: $k, name: $nm, state: $st} + (if $log != "" then {log: $log} else {} end)'
}

# steps_rest <server> <from> <to> — every step from..to not sent yet goes out as skip
steps_rest() {
  local s="$1" n
  for ((n = $2; n <= $3; n++)); do [ -n "${STEP_SENT[$s|$n]}" ] || [ -e "$RUN_DIR/step.$s.$n" ] || step "$s" "$n" skip; done
}

# wait_ev <server> <reason> <text> [for…] — the server waits; sent again only when the
# reason or the list changes (callers poll every 2 s)
declare -A WAIT_LAST
wait_ev() {
  local s="$1" reason="$2" text="$3"
  shift 3
  local key="$reason|$*"
  [ "${WAIT_LAST[$s]}" = "$key" ] && return 0
  WAIT_LAST[$s]=$key
  log "[wait] $s: $text"
  emit --arg s "$s" --arg r "$reason" --arg t "$text" --args '{event: "wait", server: $s, reason: $r, for: $ARGS.positional, text: $t}' "$@"
}
wait_done() { unset "WAIT_LAST[$1]"; }
