#!/usr/bin/env bash
# zellij — a review host. Sourced by scripts/lib/review-host.sh once host
# selection settles; the contract these functions answer to is documented at the
# top of that file.
#
# A floating pane, zellij's counterpart to a tmux popup: it borrows no layout of
# the user's and closes itself when the command exits. It opens beside the
# calling pane rather than wherever the user's focus is, so a review that
# arrives after they have moved to another tab stays with the session that
# asked for it.
#
# `zellij run` is left unblocked. Its blocking forms return the command's status
# for a command that ran and an error status for a pane that never opened, and
# the two share numbers; unblocked, it prints the pane's id or fails, which is
# the one thing that says whether anything ran. The status comes back through
# the sentinel the launch script writes, and the id is what the wait asks after.

# Is zellij running on the Windows side of a WSL session? ZELLIJ reaches a WSL
# shell from a Windows zellij only by being named in WSLENV, and a zellij
# running inside WSL sets it without that.
zellij_host_from_wsl() {
  [[ -n "${WSL_DISTRO_NAME:-}" ]] || return 1
  [[ ":${WSLENV:-}:" =~ :ZELLIJ(/[a-z]*)?: ]]
}

# The zellij CLI. From WSL a zellij on Windows is a Windows program, which WSL
# runs only by its full name, and the session and pane it is asked about reach
# it only through WSLENV, the resolved session name included.
zellij_cli() {
  if zellij_host_from_wsl; then
    WSLENV="${WSLENV:+$WSLENV:}ZELLIJ_SESSION_NAME:ZELLIJ_PANE_ID" zellij.exe "$@"
  else
    zellij "$@"
  fi
}

# The id output and `show-floating-panes --tab-id` both arrived in zellij 0.44,
# so the action's own help answers for the version without parsing one. Asked
# here rather than found out at launch, so an older zellij is passed over for
# the next host instead of failing every review it is given.
#
# Not from a native Windows shell: zellij there starts Windows programs, and the
# launch script is a `sh` one with a path only this shell can read.
review_host_available() {
  [[ -n "${ZELLIJ:-}" ]] || return 1
  case "$(uname -s 2>/dev/null || true)" in
    MINGW*|MSYS*|CYGWIN*) return 1 ;;
  esac
  if zellij_host_from_wsl; then
    command -v zellij.exe >/dev/null 2>&1 || return 1
    command -v wsl.exe >/dev/null 2>&1 || return 1
  else
    command -v zellij >/dev/null 2>&1 || return 1
  fi
  zellij_cli action show-floating-panes --help >/dev/null 2>&1
}

# Is the pane $1 still on screen? "Cannot tell" answers yes, for the reason
# iterm2_pane_alive gives: abandoning a live edit costs the user their text.
zellij_pane_alive() {
  local panes
  panes=$(zellij_cli action list-panes 2>/dev/null) || return 0
  awk -v id="$1" '$1 == id { found = 1 } END { exit !found }' <<<"$panes"
}

# A pane opened beside the calling one does not take the focus, and zellij
# raises a tab's floating panes only for a new pane that does, so on a tab whose
# floating panes are hidden the review would open out of sight. Raise them on
# the review's own tab, never the one the user is looking at. The pane may not
# be listed yet a moment after `zellij run` returns its id, so the tab lookup is
# what waits; once the tab is found, showing its floating panes needs one call.
zellij_pane_show() {
  local id="${1#terminal_}" tab="" tries=0
  while [[ -z "$tab" && "$tries" -lt 10 ]]; do
    tab=$(zellij_cli action list-panes --tab --json 2>/dev/null \
      | jq -r --arg id "$id" \
          'first(.[] | select(.is_plugin == false and (.id | tostring) == $id) | .tab_id) // empty' \
          2>/dev/null) || tab=""
    [[ -n "$tab" ]] && break
    sleep 0.2
    tries=$((tries + 1))
  done
  [[ -n "$tab" ]] || return 0
  zellij_cli action show-floating-panes --tab-id "$tab" >/dev/null 2>&1 || true
}

# The names of the running sessions, one a line. An exited session is listed
# too, kept so it can be resurrected, and a command sent to one never returns.
zellij_sessions_running() {
  zellij_cli list-sessions --no-formatting 2>/dev/null </dev/null \
    | sed -n '/(EXITED/!s/ \[Created.*//p'
}

# The terminal this pane is on. A script an agent runs often has no terminal of
# its own, so the search climbs to the nearest ancestor that has one.
zellij_own_tty() {
  local pid=$$ tty
  while [[ "${pid:-0}" -gt 1 ]]; do
    tty=$(ps -o tty= -p "$pid" 2>/dev/null | tr -d ' ') || return 1
    case "$tty" in
      ''|'?'|'??'|-) ;;
      *) [[ -w "/dev/$tty" ]] || return 1
         printf '/dev/%s' "$tty"
         return 0 ;;
    esac
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ') || return 1
  done
  return 1
}

# The title the session $1 has for the pane with this pane's id.
zellij_pane_title() {
  ZELLIJ_SESSION_NAME="$1" zellij_cli action list-panes --json 2>/dev/null </dev/null \
    | jq -r --arg id "${ZELLIJ_PANE_ID:-}" \
        'first(.[] | select(.is_plugin == false and (.id | tostring) == $id) | .title) // empty' \
        2>/dev/null
}

# Points ZELLIJ_SESSION_NAME at the session this pane is in now. A pane is given
# the name once, when it starts, and zellij offers a program inside it nothing
# else to find its session by. Once the session is renamed the name is stale: a
# command sent to it never returns, or reaches a newer session that took the
# name. Pane ids repeat from session to session, so the id alone settles
# nothing either.
#
# The pane's terminal is the one line to the right session that needs no name.
# A title unlike any other is written to it, and the running session whose pane
# of this id carries that title is the one. The title in place is pushed first
# and popped after, so the pane keeps the one it had.
#
# With no terminal to write to, or no session answering, the name stands as it
# was given if a session of that name is running. Only a name that no running
# session has fails, which is the case that would otherwise hang.
zellij_session_resolve() {
  local sessions named="${ZELLIJ_SESSION_NAME:-}" tty marker name found=""
  [[ -n "${ZELLIJ_PANE_ID:-}" ]] || return 0
  sessions=$(zellij_sessions_running) || return 0
  [[ -n "$sessions" ]] || return 0

  if tty=$(zellij_own_tty); then
    marker="anchor-review-$$-$RANDOM"
    if printf '\033[22;0t\033]2;%s\007' "$marker" 2>/dev/null > "$tty"; then
      # The named session is asked first, so a session that kept its name
      # costs one question. The title takes a moment to arrive, hence the
      # second round.
      for _ in 1 2; do
        sleep 0.2
        while IFS= read -r name <&3; do
          [[ -n "$name" && "$(zellij_pane_title "$name")" == "$marker" ]] || continue
          found="$name"
          break 2
        done 3< <(grep -Fx -- "$named" <<<"$sessions"; grep -Fxv -- "$named" <<<"$sessions")
      done
      printf '\033[23;0t' 2>/dev/null > "$tty" || true
    fi
  fi

  if [[ -n "$found" ]]; then
    export ZELLIJ_SESSION_NAME="$found"
    return 0
  fi
  grep -Fxq -- "$named" <<<"$sessions" && return 0
  echo "review-diff.sh: no running zellij session is named '$named', and the one this pane is in could not be found; it was probably renamed. Set ZELLIJ_SESSION_NAME to its name now." >&2
  return 1
}

# Reads the reserved statuses and the launch-script writer the dispatcher
# defines; shellcheck lints a host standalone, since the dispatcher builds its
# path at run time and cannot be followed across.
# shellcheck disable=SC2154
review_host_run() {
  local cmd="$1" sentinel launch pane rc=0
  local -a run=()

  zellij_session_resolve || return "$anchor_host_rc_no_pane"

  sentinel=$(mktemp "${TMPDIR:-/tmp}/anchor-host-rc.XXXXXX")
  launch=$(mktemp "${TMPDIR:-/tmp}/anchor-host-launch.XXXXXX")

  anchor_host_launch_script "$cmd" > "$launch"
  chmod +x "$launch"

  # A zellij on Windows can only start a Windows program, so the pane runs
  # wsl.exe and that runs the script — in the distribution this session is in,
  # which is not necessarily the default one.
  if zellij_host_from_wsl; then run=(wsl.exe -d "$WSL_DISTRO_NAME" -e); fi

  # The paths reach the script as argv, so neither has to survive a round of
  # quoting in a shell of the pane's own.
  pane=$(zellij_cli run --floating --near-current-pane --close-on-exit \
    --name 'anchor review' --width 90% --height 90% -x 5% -y 5% \
    -- ${run[@]+"${run[@]}"} "$launch" "$sentinel" 2>&1 </dev/null) || pane="error: $pane"
  if [[ ! "$pane" =~ ^terminal_[0-9]+$ ]]; then
    echo "review-diff.sh: could not open a zellij pane: ${pane:-zellij named no pane}" >&2
    rm -f "$sentinel" "$launch"
    return "$anchor_host_rc_no_pane"
  fi
  zellij_pane_show "$pane"

  rc=$(anchor_host_await "$sentinel" zellij_pane_alive "$pane") || rc=$?
  rm -f "$sentinel" "$launch"
  return "$rc"
}
