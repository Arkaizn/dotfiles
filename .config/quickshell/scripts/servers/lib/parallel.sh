# Parallel updates: servers run update_server in background workers, grouped in WAVES.
#
# Each worker writes everything to its own log ($LOG_DIR/<ts>-update.<server>.log) and
# talks to the main process through files in $RUN_DIR:
#   phase.<server>     what it is doing right now (status board)
#   ask.<server>       a question for the user (header line + options), answered
#                      through answer.<server>
#   result.<server>    its R_* report fields, sourced by the main process when it ends

declare -A WORKER_PID STARTED LAST_PHASE
BOARD_LINES=0
STOP_REQUESTED=0
SPINNER=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)

# a server's own output file in this run (every mode: update, scan, check)
server_log() { echo "$LOG_DIR/${RUN_TAG}-${RUN_MODE:-update}.$1.log"; }

fmt_dur() { printf '%d:%02d' $(($1 / 60)) $(($1 % 60)); }

# The worker's report fields as bash assignments, so the main process can source them
save_result() {
  local s="$1" arr
  for arr in R_STATUS R_PKGS R_CT R_REBOOT R_SNAP R_ISSUES R_NOTES; do
    local -n field="$arr"
    [ -n "${field[$s]+set}" ] && printf '%s[%q]=%q\n' "$arr" "$s" "${field[$s]}"
    unset -n field
  done
}

# ── Running next to other runs ────────────────────────────────────────────────
# Several runs can work at the same time, with no cap on how many servers at once. What
# keeps them out of each other's way are lock files in state/locks, held by the worker
# of a server for as long as it works on it (they go away by themselves when it ends,
# also when it is killed). Taken in this order, waits always poll (2 s) and stop on abort:
#   server.<name>   one changing task (update, command) per server (policy
#                   oneTaskPerServer, default on): a second one waits. Off: taken shared,
#                   so a scan still sees that the server is being changed.
#   host.<node>     a Proxmox host is not updated while one of its guests is, and the
#                   other way round (guests share it, the host needs it alone).
#   intent, world   holdOthers: the update of such a server takes intent, then world
#                   exclusively; every other worker of every mode (update, scan, check,
#                   command) waits while intent is taken and holds world shared while it
#                   works. work.<name> (shared) says which servers are being worked on.
#   snap.<node>     one snapshot at a time per node (lib/snapshot.sh).
# And the waves hold across runs: a server waits while a server of an earlier wave is
# being updated by any run (the proxy still goes after the Docker hosts).

# is_locked <lock name> — someone holds it right now (shared or exclusive)
is_locked() { [ -e "$LOCK_DIR/$1" ] && ! flock -n "$LOCK_DIR/$1" true; }

# lock_server <server> — the one-task-per-server lock (fd SERVER_FD); 1 = aborted while waiting
lock_server() {
  local s="$1"
  exec {SERVER_FD}>> "$LOCK_DIR/server.$s"
  if [ "$ONE_TASK" != 1 ]; then
    flock -n -s "$SERVER_FD" || true          # best effort: only so scans see it
    return 0
  fi
  until flock -n "$SERVER_FD"; do
    phase "waiting: another task is changing $s"
    wait_ev "$s" server "waits for another task on $s to finish" "$s"
    aborted "$s" && return 1
    sleep 2
  done
  return 0
}

# busy_servers [except] — the servers some worker of any run is working on right now
busy_servers() {
  local f n
  for f in "$LOCK_DIR"/work.*; do
    [ -e "$f" ] || continue
    n=${f##*/work.}
    [ "$n" = "$1" ] && continue
    flock -n "$f" true || echo "$n"
  done
}

# hold_enter <server> [update] — the holdOthers gate, right before the work starts.
# An update of a holdOthers server takes intent + world exclusively (waits for everyone
# else to finish); every other worker waits while intent is taken, then holds world
# shared. Also marks the server as being worked on (work.<name>). 1 = aborted.
hold_enter() {
  local s="$1" who list
  if [ "$2" = update ] && in_list "$s" "${HOLD_OTHERS[@]}"; then
    exec {INTENT_FD}>> "$LOCK_DIR/intent"
    until flock -n "$INTENT_FD"; do
      who=$(cat "$LOCK_DIR/intent.name" 2>/dev/null)
      phase "waiting: ${who:-another server} makes every other task wait"
      wait_ev "$s" hold "waits for ${who:-another server}" ${who:+"$who"}
      aborted "$s" && return 1
      sleep 2
    done
    printf '%s\n' "$s" > "$LOCK_DIR/intent.name"
    exec {WORLD_FD}>> "$LOCK_DIR/world"
    until flock -n "$WORLD_FD"; do
      mapfile -t list < <(busy_servers "$s")
      phase "waiting until the other tasks are done (it makes them wait)"
      wait_ev "$s" hold "waits until the other tasks are done$([ ${#list[@]} -gt 0 ] && echo ": $(join_names "${list[@]}")")" "${list[@]}"
      if aborted "$s"; then
        flock -u "$INTENT_FD"
        return 1
      fi
      sleep 2
    done
  else
    while :; do
      if is_locked intent; then
        who=$(cat "$LOCK_DIR/intent.name" 2>/dev/null)
        phase "waiting: ${who:-another server} is updated, everything else waits"
        wait_ev "$s" hold "waits for ${who:-another server}" ${who:+"$who"}
      else
        exec {WORLD_FD}>> "$LOCK_DIR/world"
        flock -n -s "$WORLD_FD" && break
        exec {WORLD_FD}>&-
      fi
      aborted "$s" && return 1
      sleep 2
    done
  fi
  exec {WORK_FD}>> "$LOCK_DIR/work.$s"
  flock -n -s "$WORK_FD" || true
  return 0
}

# wait_turn <server> — returns 1 when the user aborted the wait
wait_turn() {
  local s="$1" w e i mine=-1 node type vmid waited g gs=()
  # 1. servers of earlier waves that another run is updating
  for i in "${!WAVES[@]}"; do [[ " ${WAVES[$i]} " == *" $s "* ]] && mine=$i; done
  while :; do
    waited=()
    if [ "$mine" -gt 0 ]; then
      for ((i = 0; i < mine; i++)); do
        for e in ${WAVES[$i]}; do is_locked "server.$e" && waited+=("$e"); done
      done
    fi
    [ ${#waited[@]} -eq 0 ] && break
    phase "waiting for ${waited[*]} (an earlier wave, in another run)"
    # its own guests (a Proxmox host after them): say so
    g=guests
    for e in "${waited[@]}"; do [ "${GUESTS[$e]%% *}" = "$s" ] || g=wave; done
    if [ "$g" = guests ]; then
      wait_ev "$s" guests "waits for its guests: $(join_names "${waited[@]}")" "${waited[@]}"
    else
      wait_ev "$s" wave "waits for $(join_names "${waited[@]}") (an earlier wave)" "${waited[@]}"
    fi
    aborted "$s" && return 1
    sleep 2
  done
  # 2. its Proxmox host / its guests
  read -r node type vmid <<< "${GUESTS[$s]}"
  if [ -n "$node" ]; then
    exec {HOST_FD}>> "$LOCK_DIR/host.$node"
    until flock -n -s "$HOST_FD"; do
      phase "waiting: its Proxmox host $node is being updated"
      wait_ev "$s" host "waits for its Proxmox host $node" "$node"
      aborted "$s" && return 1
      sleep 2
    done
  else
    for g in "${!GUESTS[@]}"; do [ "${GUESTS[$g]%% *}" = "$s" ] && gs+=("$g"); done
    if [ ${#gs[@]} -gt 0 ]; then
      exec {HOST_FD}>> "$LOCK_DIR/host.$s"
      until flock -n "$HOST_FD"; do
        waited=()
        for g in "${gs[@]}"; do is_locked "server.$g" && waited+=("$g"); done
        phase "waiting for its guests' updates to finish"
        wait_ev "$s" guests "waits for its guests$([ ${#waited[@]} -gt 0 ] && echo ": $(join_names "${waited[@]}")")" "${waited[@]}"
        aborted "$s" && return 1
        sleep 2
      done
    fi
  fi
  return 0
}

start_worker() {
  local s="$1"
  : > "$RUN_DIR/phase.$s"
  emit --arg s "$s" --arg log "$(server_log "$s")" '{event: "phase", server: $s, text: "starting", log: $log}'
  (
    # SIGINT is ignored so Ctrl-C never kills a package manager halfway
    trap '' INT
    WORKER_SERVER=$s
    PARENT_INTERACTIVE=$INTERACTIVE
    INTERACTIVE=0
    LOG_FILE=$(server_log "$s")
    exec < /dev/null > /dev/null 2>> "$LOG_FILE"
    STEP_SENT[$s|1]=1                       # look: sent by the scan
    WAIT_LAST=()                            # its own waits from here on
    local waited=0
    [ "$ONE_TASK" = 1 ] && is_locked "server.$s" && waited=1
    if lock_server "$s" && wait_turn "$s" && hold_enter "$s" update; then
      if [ "$waited" = 1 ] && ! refresh_after_wait "$s"; then
        :                                   # another task already did it all
      else
        update_server "$s"
      fi
    else
      R_STATUS[$s]=aborted
      r_add R_NOTES "$s" "aborted while it waited for other tasks to finish"
    fi
    steps_rest "$s" 2 8
    phase "done"
    save_result "$s" > "$RUN_DIR/result.$s.tmp" && mv "$RUN_DIR/result.$s.tmp" "$RUN_DIR/result.$s"
  ) &
  WORKER_PID[$s]=$!
  STARTED[$s]=$SECONDS
}

# refresh_after_wait <server> — it waited for another task on the same server: look at
# it again and keep only what is still to do. 1 = nothing is left (result up-to-date).
refresh_after_wait() {
  local s="$1" out p name keep="" left=0
  phase "looking again (another task changed it meanwhile)"
  say 8 "$s: another task worked on it meanwhile, looking again..."
  out=$(remote "$s" scan 2>> "$LOG_FILE") || return 0     # can't tell: go on as planned
  if [ "${SEL_OS[$s]}" = 1 ] && ! grep -q '^PKG|' <<< "$out"; then SEL_OS[$s]=""; fi
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    name=$(ct_name "$p")
    grep -q "^CTUPD|$name|" <<< "$out" && keep+="$p"$'\n'
  done <<< "${SEL_CT[$s]}"
  SEL_CT[$s]=${keep%$'\n'}
  keep=""
  while IFS= read -r p; do
    [ -n "$p" ] && grep -q "^PLAINUPD|$p|" <<< "$out" && keep+="$p"$'\n'
  done <<< "${SEL_PLAIN[$s]}"
  SEL_PLAIN[$s]=$keep
  grep -q '^AIOUPD|' <<< "$out" || SEL_AIO[$s]=""
  grep -qx 'REBOOT|1' <<< "$out" && REBOOT_PENDING[$s]=1 || REBOOT_PENDING[$s]=0
  [ -n "${SEL_CT[$s]}${SEL_OS[$s]}${SEL_PLAIN[$s]}${SEL_AIO[$s]}" ] && left=1
  [ "${REBOOT_PENDING[$s]}" = 1 ] && reboot_allowed "$s" && left=1
  [ "$left" = 1 ] && return 0
  R_STATUS[$s]=up-to-date
  r_add R_NOTES "$s" "nothing left to do: another task already updated it"
  say 2 "$s: nothing left to do, another task already updated it."
  return 1
}

# collect_worker <server> — pick up a finished worker's results and print its summary
collect_worker() {
  local s="$1" took parts=()
  wait "${WORKER_PID[$s]}" 2>/dev/null
  if [ -f "$RUN_DIR/result.$s" ]; then
    # shellcheck source=/dev/null
    source "$RUN_DIR/result.$s"
  else
    R_STATUS[$s]=failed
    r_add R_ISSUES "$s" "update process ended unexpectedly — see $(server_log "$s")"
  fi
  took=$(fmt_dur $((SECONDS - STARTED[$s])))

  [ -n "${R_CT[$s]}" ] && parts+=("$(count_lines "${R_CT[$s]}") containers")
  [ -n "${R_PKGS[$s]}" ] && parts+=("$(count_lines "${R_PKGS[$s]}") packages")
  case "${R_REBOOT[$s]}" in
    rebooted) parts+=("rebooted") ;;
    pending) parts+=("reboot pending") ;;
    manual) parts+=("REBOOT MANUALLY") ;;
  esac
  local color=2
  case "${R_STATUS[$s]}" in
    failed) color=1 ;;
    rolled-back|skipped|aborted|needs-look|held) color=3 ;;
  esac
  say "$color" "$(status_icon "${R_STATUS[$s]}") $s finished in $took — ${R_STATUS[$s]}$(printf ' · %s' "${parts[@]}")"
  emit --argjson r "$(server_json "$s")" --arg log "$(server_log "$s")" --argjson took "$((SECONDS - STARTED[$s]))" \
    '{event: "result"} + $r + {log: $log, seconds: $took}'
  while IFS= read -r line; do
    [ -n "$line" ] && say 1 "    ✘ $line"
  done <<< "${R_ISSUES[$s]}"
  say 8 "    log: $(server_log "$s")"
  unset "WORKER_PID[$s]"
}

# answer_question <server> — show a worker's question and hand back the answer
answer_question() {
  local s="$1" lines answer
  mapfile -t lines < "$RUN_DIR/ask.$s"
  rm -f "$RUN_DIR/ask.$s"
  board_clear
  printf '\a'
  answer=$(gum choose --header "[$s] ${lines[0]}" "${lines[@]:1}") || answer=""
  log "[$s] ${lines[0]} -> ${answer:-<cancelled>}"
  printf '%s' "$answer" > "$RUN_DIR/answer.$s.tmp" && mv "$RUN_DIR/answer.$s.tmp" "$RUN_DIR/answer.$s"
}

board_clear() {
  [ "$BOARD_LINES" -gt 0 ] || return 0
  printf '\033[%dA\033[J' "$BOARD_LINES"
  BOARD_LINES=0
}

# board_draw <header> <server>... — live status of running and queued servers
board_draw() {
  local header="$1" s cur last width spin
  shift
  width=$(tput cols 2>/dev/null || echo 120)
  spin=${SPINNER[SECONDS % ${#SPINNER[@]}]}
  local out
  out=$(printf '\033[1;35m%s\033[0m' "$header")
  for s in "$@"; do
    if [ -n "${WORKER_PID[$s]}" ]; then
      cur=$(cat "$RUN_DIR/phase.$s" 2>/dev/null)
      last=$(tail -n1 "$(server_log "$s")" 2>/dev/null \
        | sed -E 's/^[0-9-]{10} [0-9:]{8} //' | tr -d '\r\033' | tr '\t' ' ')
      last=${last:0:$((width > 70 ? width - 66 : 0))}
      out+=$(printf '\n\033[35m%s\033[0m %-15s %6s  %-40.40s \033[90m%s\033[0m' \
        "$spin" "$s" "$(fmt_dur $((SECONDS - STARTED[$s])))" "$cur" "$last")
    else
      out+=$(printf '\n\033[90m· %-15s %6s  queued\033[0m' "$s" "")
    fi
  done
  board_clear
  printf '%s\n' "$out"
  BOARD_LINES=$(($# + 1))
}

# Without a terminal (cron): print phase changes as plain log lines instead of a board
board_log() {
  local s cur
  for s in "$@"; do
    [ -n "${WORKER_PID[$s]}" ] || continue
    cur=$(cat "$RUN_DIR/phase.$s" 2>/dev/null)
    if [ -n "$cur" ] && [ "$cur" != "${LAST_PHASE[$s]}" ]; then
      LAST_PHASE[$s]=$cur
      say 8 "  $s: $cur"
    fi
  done
}

# run_wave <header> <server>... — update the servers, all at once
run_wave() {
  local header="$1" s
  shift
  local queue=("$@") running=() still=()
  while [ ${#queue[@]} -gt 0 ] || [ ${#running[@]} -gt 0 ]; do
    # the whole run was aborted (Servers app): nothing new starts
    if [ -e "$RUN_DIR/abort._all" ] && [ "$STOP_REQUESTED" != 1 ]; then
      STOP_REQUESTED=1
      say 3 "Abort: the running servers stop at their next safe point, nothing new is started."
    fi
    if [ "$STOP_REQUESTED" = 1 ] && [ ${#queue[@]} -gt 0 ]; then
      for s in "${queue[@]}"; do
        R_STATUS[$s]=skipped
        r_add R_NOTES "$s" "not updated: run was interrupted"
      done
      queue=()
    fi
    for s in "${queue[@]}"; do
      start_worker "$s"
      running+=("$s")
    done
    queue=()

    still=()
    for s in "${running[@]}"; do
      if [ -f "$RUN_DIR/ask.$s" ] && use_gum; then
        answer_question "$s"
      fi
      if kill -0 "${WORKER_PID[$s]}" 2>/dev/null; then
        still+=("$s")
      else
        use_gum && board_clear
        collect_worker "$s"
      fi
    done
    running=("${still[@]}")

    if [ ${#running[@]} -gt 0 ]; then
      if use_gum; then
        board_draw "$header · ${#running[@]} running" "${running[@]}"
      else
        [ "$JSON" = 1 ] || board_log "${running[@]}"
      fi
      sleep 1
    fi
  done
  use_gum && board_clear
  return 0
}

# build_waves <server>... — WAVE_LIST: one space-separated server list per wave, in
# WAVES order, holding only the given servers; WAVE_LIST_GRP: the group of each. Unlisted
# servers form a final wave, in the last group.
build_waves() {
  local i wave s rest=() listed=() members
  WAVE_LIST=() WAVE_LIST_GRP=()
  for i in "${!WAVES[@]}"; do
    members=()
    for s in ${WAVES[$i]}; do
      listed+=("$s")
      in_list "$s" "$@" && members+=("$s")
    done
    if [ ${#members[@]} -gt 0 ]; then
      WAVE_LIST+=("${members[*]}")
      WAVE_LIST_GRP+=("${WAVE_GRP[$i]:-1}")
    fi
  done
  for s in "$@"; do
    in_list "$s" "${listed[@]}" || rest+=("$s")
  done
  if [ ${#rest[@]} -gt 0 ]; then
    WAVE_LIST+=("${rest[*]}")
    WAVE_LIST_GRP+=("$GROUP_COUNT")
  fi
  return 0
}

# plan_json — the plan event: the waves, and the configured groups with this run's waves
plan_json() {
  local i g lines=()
  for i in "${!WAVE_LIST[@]}"; do lines+=("${WAVE_LIST_GRP[$i]}|${WAVE_LIST[$i]}"); done
  emit --argjson n "$GROUP_COUNT" --args '
    ($ARGS.positional | map(split("|") | {g: (.[0] | tonumber), w: (.[1] | split(" "))})) as $l |
    {event: "plan", waves: ($l | map(.w)), groups: [range(1; $n + 1) as $g | $l | map(select(.g == $g) | .w)]}' "${lines[@]}"
}

join_names() { local IFS=,; sed 's/,/, /g' <<< "$*"; }

# hold_later <wave index> <group> <name…> — a server of <group> failed or was rolled back:
# the later groups are not started; their servers end "held"
hold_later() {
  local from="$1" g="$2" i s text bad=() rb=()
  shift 2
  for s in "$@"; do
    if [ "${R_STATUS[$s]}" = rolled-back ]; then rb+=("$s"); else bad+=("$s"); fi
  done
  text="Not started: "
  [ ${#bad[@]} -gt 0 ] && text+="$(join_names "${bad[@]}") failed"
  [ ${#bad[@]} -gt 0 ] && [ ${#rb[@]} -gt 0 ] && text+=", "
  [ ${#rb[@]} -gt 0 ] && text+="$(join_names "${rb[@]}") rolled back"
  text+=" in group $g"
  say 1 "Group $g: $(printf '%s ' "$@")— the later groups are not started."
  emit --argjson g "$((g + 1))" --args '{event: "hold", group: $g, because: $ARGS.positional}' "$@"
  for ((i = from; i < ${#WAVE_LIST[@]}; i++)); do
    for s in ${WAVE_LIST[$i]}; do
      R_STATUS[$s]=held
      r_add R_NOTES "$s" "$text"
      emit --argjson r "$(server_json "$s")" '{event: "result"} + $r + {log: "", seconds: 0}'
    done
  done
}

# run_parallel <server>... — the groups one after another, inside a group the waves,
# stopping (or asking) after a wave with failures; a group that ended with a failed or
# rolled-back server holds the later groups
run_parallel() {
  local i j s failed=() servers g next bad ran
  build_waves "$@"
  trap 'STOP_REQUESTED=1; say 3 "Ctrl-C: running servers will finish, nothing new is started."' INT

  for i in "${!WAVE_LIST[@]}"; do
    read -ra servers <<< "${WAVE_LIST[$i]}"
    g=${WAVE_LIST_GRP[$i]}
    next=${WAVE_LIST_GRP[$((i + 1))]:-}
    ran=0
    if [ "$STOP_REQUESTED" = 1 ] || [ ${#failed[@]} -gt 0 ]; then
      for s in "${servers[@]}"; do
        R_STATUS[$s]=skipped
        if [ "$STOP_REQUESTED" = 1 ]; then
          r_add R_NOTES "$s" "not updated: run was interrupted"
        else
          r_add R_ISSUES "$s" "not updated: stopped after failures on ${failed[*]}"
        fi
      done
    else
      # the servers of the later waves wait for this one
      for ((j = i + 1; j < ${#WAVE_LIST[@]}; j++)); do
        for s in ${WAVE_LIST[$j]}; do
          wait_ev "$s" wave "waits for wave $((i + 1)): $(join_names "${servers[@]}")" "${servers[@]}"
        done
      done
      title "Wave $((i + 1))/${#WAVE_LIST[@]}: ${servers[*]}"
      run_wave "Wave $((i + 1))/${#WAVE_LIST[@]}" "${servers[@]}"
      ran=1
      for s in "${servers[@]}"; do
        [ "${R_STATUS[$s]}" = failed ] && failed+=("$s")
      done
    fi

    # the end of a group: a failed or rolled-back server holds the later groups (no ask)
    if [ -n "$next" ] && [ "$next" != "$g" ]; then
      [ "$STOP_REQUESTED" = 1 ] && continue
      bad=()
      for ((j = 0; j <= i; j++)); do
        [ "${WAVE_LIST_GRP[$j]}" = "$g" ] || continue
        for s in ${WAVE_LIST[$j]}; do
          case "${R_STATUS[$s]}" in failed|rolled-back) bad+=("$s") ;; esac
        done
      done
      if [ ${#bad[@]} -gt 0 ]; then
        hold_later "$((i + 1))" "$g" "${bad[@]}"
        break
      fi
      failed=()
      continue
    fi

    if [ "$ran" = 1 ] && [ ${#failed[@]} -gt 0 ] && [ $((i + 1)) -lt ${#WAVE_LIST[@]} ]; then
      if use_gum; then
        ask "Failures on ${failed[*]}. Continue with the remaining waves anyway?" && failed=()
      elif [ "$ASK_JSON" = 1 ]; then
        # the Servers app: ask; no answer → the svs.conf policy
        local opt_go="Continue with the remaining waves" opt_stop="Stop here" answer
        ASK_DETAIL="Failed: ${failed[*]}.
Still to do: $(printf '%s; ' "${WAVE_LIST[@]:$((i + 1))}")
Continue if the failure only concerns that server. Stop if it could hit the others too (a broken package, DNS or the network)."
        if answer=$(prompt_choice "A server failed. Go on with the next waves?" "$opt_go" "$opt_stop"); then
          [ "$answer" = "$opt_go" ] && failed=()
        elif [ "$STOP_ON_FAILURE" != yes ]; then
          failed=()
        fi
        ASK_DETAIL=""
      elif [ "$STOP_ON_FAILURE" != yes ]; then
        failed=()
      fi
      [ ${#failed[@]} -gt 0 ] && say 1 "Stopping: the remaining waves are not started."
    fi
  done
  trap - INT
}
