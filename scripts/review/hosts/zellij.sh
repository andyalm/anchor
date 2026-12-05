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
  command -v zellij >/dev/null 2>&1 || return 1
  if zellij_host_from_wsl; then
    command -v wsl.exe >/dev/null 2>&1 || return 1
  fi
  zellij action show-floating-panes --help >/dev/null 2>&1
}

# Is the pane $1 still on screen? "Cannot tell" answers yes, for the reason
# iterm2_pane_alive gives: abandoning a live edit costs the user their text.
zellij_pane_alive() {
  local panes
  panes=$(zellij action list-panes 2>/dev/null) || return 0
  awk -v id="$1" '$1 == id { found = 1 } END { exit !found }' <<<"$panes"
}

# A pane opened beside the calling one does not take the focus, and zellij
# raises a tab's floating panes only for a new pane that does, so on a tab whose
# floating panes are hidden the review would open out of sight. Raise them on
# the review's own tab, never the one the user is looking at. Status 2 is
# "already showing"; 1 is a tab with no floating pane yet, which is the review's
# own pane a moment before it lands.
zellij_pane_show() {
  local id="${1#terminal_}" tab="" rc tries=0
  tab=$(zellij action list-panes --tab --json 2>/dev/null \
    | jq -r --arg id "$id" \
        'first(.[] | select(.is_plugin == false and (.id | tostring) == $id) | .tab_id) // empty' \
        2>/dev/null) || tab=""
  [[ -n "$tab" ]] || return 0
  while [[ "$tries" -lt 10 ]]; do
    rc=0
    zellij action show-floating-panes --tab-id "$tab" >/dev/null 2>&1 || rc=$?
    [[ "$rc" -eq 1 ]] || return 0
    sleep 0.2
    tries=$((tries + 1))
  done
}

# Reads the reserved statuses and the launch-script writer the dispatcher
# defines; shellcheck lints a host standalone, since the dispatcher builds its
# path at run time and cannot be followed across.
# shellcheck disable=SC2154
review_host_run() {
  local cmd="$1" sentinel launch pane rc=0
  local -a run=()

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
  pane=$(zellij run --floating --near-current-pane --close-on-exit \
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
