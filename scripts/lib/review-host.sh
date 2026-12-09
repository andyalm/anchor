#!/usr/bin/env bash
# Put a command on screen where the user is already looking, and return its
# status.
#
# Sourced, not executed. Both review modes want the same thing — somewhere to
# render a program the reviewer reads and types into — so host selection lives
# here rather than once per mode. `edit` needs it for the editor it opens,
# `diff` for the viewer, and neither should reach further than the other.
#
# ## The host contract
#
# scripts/review/hosts/<name>.sh is sourced once selection settles and defines:
#
#   review_host_available <mode> <editor>
#                          can this host open here? `mode` is `edit` or `diff`,
#                          since a host may serve one and not the other;
#                          `editor` is the resolved editor in `edit` mode and
#                          empty in `diff`.
#   review_host_run <cmd>  run the `sh` command string, returning the command's
#                          own status — or one of the reserved statuses below,
#                          where the host never got it on screen. A host that
#                          returns `anchor_host_rc_no_pane` first calls
#                          `anchor_host_classify_open_failure "<its error>"`,
#                          since the modes read that, not the status. A host
#                          builds its script with `anchor_host_launch_script`,
#                          which carries the caller's after-command with it.
#
# Hosts are ranked most direct first (`anchor_review_hosts`). One ranking serves
# both modes; a host that serves only one says so itself, in its own
# `review_host_available`.
#
# There is no host for the caller's own terminal, because a plugin has none:
# Claude Code runs these scripts through a tool call with no controlling TTY on
# every surface it ships. A host that could never be selected is a rung the
# fallback ladder has to reason about for nothing.

# Statuses a host reports for its own failures rather than the command's, kept
# apart so a caller can name the cause instead of quoting a status the command
# never produced. Each is printed on stderr as well; a command returning the
# same number is what `anchor_host_open_failure` disambiguates.
anchor_host_rc_no_result=124   # the host went away before the command reported
anchor_host_rc_no_pane=125     # the host could not be opened, so nothing ran

# Set by a host only when opening its pane failed. A program that actually ran
# can exit 125 too. Keep its status separate from the host's launch diagnostic.
anchor_host_open_failure=""
anchor_host_classify_open_failure() {
  anchor_host_open_failure=no-pane
  if [[ -n "${CODEX_SANDBOX:-}" ]]; then
    case "$1" in
      *"Operation not permitted"*|*"Permission denied"*|*"(-1743)"*|*"application id \"com.googlecode.iterm2\""*"(-1728)"*)
        anchor_host_open_failure=sandboxed ;;
    esac
  fi
}

anchor_host_no_pane_reason() {
  if [[ "$anchor_host_open_failure" == sandboxed ]]; then
    printf 'the review pane could not be opened from inside the agent sandbox (CODEX_SANDBOX=%s); run the same command again outside the sandbox' "$CODEX_SANDBOX"
  else
    printf 'the review pane could not be opened'
  fi
}

# Where the hosts are listed for a user, named by every no-host message rather
# than a list of its own that drifts from the set.
anchor_review_hosts_doc='https://chris-peterson.github.io/anchor/#/guides/configuring?id=review-hosts'

# Shell-quote one argument for the command string a host's `sh` reads.
anchor_host_sq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

# The hosts, most direct first. `gui` is a blocking editor's own window, so its
# own availability answers `edit` alone and `diff` passes over it.
anchor_review_hosts() {
  printf '%s\n' tmux zellij gui iterm2 agterm
}

# Resolved once, as sourced: a review can change directory before its host is
# selected (a --files review moves into its scratch repo), which would strand a
# path relative to how the dispatcher was invoked.
anchor_review_hosts_path="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../review/hosts"
anchor_review_hosts_dir() {
  printf '%s' "$anchor_review_hosts_path"
}

# Select the host that would run a $1-mode review of an editor $2, leaving its
# name in `anchor_resolved_host` — empty where none can.
#
# Sourcing is the same act as asking: a host answers for itself, so the winner is
# the last file sourced and its `review_host_run` is the one left in scope. That
# is why the answer is *set* rather than printed — a `$(...)` call would run this
# in a subshell and drop the source along with it, leaving `anchor_host_run`
# with a host name and no runner to go with it.
anchor_resolved_host=""
anchor_review_host_select() {
  local mode="${1:-diff}" editor="${2:-}" host file
  anchor_resolved_host=""
  [[ -z "${ANCHOR_HOST_RUNNER:-}" ]] || { anchor_resolved_host=launcher; return; }
  while IFS= read -r host; do
    file="$(anchor_review_hosts_dir)/${host}.sh"
    [[ -r "$file" ]] || continue
    # shellcheck source=/dev/null
    source "$file"
    if review_host_available "$mode" "$editor"; then anchor_resolved_host="$host"; return; fi
  done < <(anchor_review_hosts)
}

# The same question for a caller that wants only the name — the probe, and
# `edit`'s own host report. Safe in a subshell precisely because the runner it
# leaves behind is not what the caller is after.
anchor_review_host() {
  anchor_review_host_select "${1:-diff}" "${2:-}"
  printf '%s' "$anchor_resolved_host"
}

# Is there anywhere to open a $1-mode review of an editor $2 at all?
anchor_host_available() {
  [[ -n "$(anchor_review_host "${1:-diff}" "${2:-}")" ]]
}

# How often the host itself is asked whether it is still on screen, in seconds.
# The sentinel is read every second; the host costs a round trip, so it is asked
# every fifteenth. The tests drive the cadence down to keep a wait short.
anchor_host_probe_seconds=15

# Block until the command reports its status, then return it. For a host that
# does not block on the command itself and can be asked whether it is still on
# screen: $2 is a predicate taking $3.
#
# There is no time cap. The person on the other end is reading and typing, and a
# cap generous enough never to interrupt them is also too long to be a useful
# guard — what it reliably does instead is discard a draft mid-edit. The signal
# that actually means "no result is coming" is the host going away without
# writing, which is what ends the wait early.
#
# A host gone is not yet a result missing. Quitting the tool is what takes the
# host down, so the ordinary end of a review trips the probe: the command exits,
# the launch script writes the status, the script exits, and only then does the
# host tear the pane down. The status is therefore already on disk — written
# whole, through the `.tmp` swap — by the time the probe can observe the pane
# gone. Reading the sentinel once more after that is what separates a finished
# review from an abandoned one; without it, a review quit during the second the
# probe happens to land on comes back as `pane-closed` with its verdict sitting
# unread in the file.
anchor_host_await() {
  local sentinel="$1" alive="$2" arg="$3" ticks=0
  while [[ ! -s "$sentinel" ]]; do
    sleep 1
    ticks=$((ticks + 1))
    if [[ $((ticks % anchor_host_probe_seconds)) -eq 0 ]] && ! "$alive" "$arg"; then
      if [[ ! -s "$sentinel" ]]; then
        echo "review-diff.sh: the review closed without reporting a result" >&2
        return "$anchor_host_rc_no_result"
      fi
      break
    fi
  done
  cat "$sentinel"
}

# Read the status a launch script left behind, for a host that has already
# blocked on the command. The write lands a moment after the command exits, so a
# short grace covers the gap; still empty past it, the host went away and no
# result is coming. This is not a cap on the review — the host blocked for as
# long as that took — only on the write that follows it.
anchor_host_read_rc() {
  local sentinel="$1" waited=0
  while [[ ! -s "$sentinel" ]]; do
    [[ "$waited" -lt 5 ]] || {
      echo "review-diff.sh: the review closed without reporting a result" >&2
      return "$anchor_host_rc_no_result"
    }
    sleep 1
    waited=$((waited + 1))
  done
  cat "$sentinel"
}

# Write the `/bin/sh` script a host runs: the caller's context, then the command
# string $1, then the command's status to the sentinel path the script takes as
# its own argument.
#
# A host that puts up a new terminal does not run its command through a login
# shell, and starts it in the terminal application's own environment and
# whatever directory that inherits. Everything in the command was resolved
# against the caller's, so the new terminal has to run in the caller's:
#   * the working directory, because a review is asked for as git refs, which
#     name commits only in the repo the dispatcher resolved them against — a
#     terminal standing anywhere else renders that other repo's diff, or an
#     empty one.
#   * PATH, to find the binary at all: iTerm2's own is `/usr/bin:/bin:…` and
#     nothing a profile added, so a lookup over there reports "not found" for a
#     tool that is plainly installed and the terminal dies on 127 before drawing.
#   * the locale, because these artifacts are markdown a TUI has to render.
#   * EDITOR/VISUAL, because a viewer opens an editor of its own for a
#     multi-line annotation.
#
# With an after-command (`anchor_host_after`), the script runs it in the same
# pane once the command exits, passing the command's status as its last
# argument, and runs the command again while it exits 0. The pane is still up
# then, so whatever the after-command draws lands where the reviewer just was.
anchor_host_after=""
anchor_host_launch_script() {
  local cmd="$1" name value
  printf '#!/bin/sh\n'
  printf 'cd %s || exit 1\n' "$(anchor_host_sq "$PWD")"
  printf 'export PATH=%s\n' "$(anchor_host_sq "$PATH")"
  for name in LANG LC_ALL EDITOR VISUAL; do
    value="${!name:-}"
    [[ -z "$value" ]] || printf 'export %s=%s\n' "$name" "$(anchor_host_sq "$value")"
  done
  if [[ -z "$anchor_host_after" ]]; then
    printf '%s\n' "$cmd"
    printf 'rc=$?\n'
  else
    printf 'while :; do\n%s\nrc=$?\n%s "$rc" || break\ndone\n' "$cmd" "$anchor_host_after"
  fi
  printf 'printf %%s "$rc" > "$1.tmp" && mv -f "$1.tmp" "$1"\n'
}

# The escape hatch for a host anchor does not ship, and the seam the tests
# drive: `ANCHOR_HOST_RUNNER` names a program that takes one `sh` command string,
# runs it in a terminal the user can see, and waits for it.
#
# The string it gets is not the tool's command but the launch script the shipped
# hosts run, so everything a pane does around the command — the caller's
# context, the after-command (the verdict prompt, DIFF-49 and DIFF-51), the
# status written to a sentinel — happens whatever the runner does. A runner has
# one argument to handle and nothing it can leave out; the command's status
# comes back through the sentinel, not through the runner's own.
#
# A runner that exits nonzero having never run the script could not put the
# review on screen, and says so the way a host whose pane would not open does.
anchor_host_runner_run() {
  local cmd="$1" sentinel launch rc=0
  sentinel=$(mktemp "${TMPDIR:-/tmp}/anchor-host-rc.XXXXXX")
  launch=$(mktemp "${TMPDIR:-/tmp}/anchor-host-launch.XXXXXX")
  anchor_host_launch_script "$cmd" > "$launch"
  chmod +x "$launch"

  "$ANCHOR_HOST_RUNNER" "sh $(anchor_host_sq "$launch") $(anchor_host_sq "$sentinel")" || rc=$?

  if [[ ! -s "$sentinel" && "$rc" -ne 0 ]]; then
    echo "review-diff.sh: ANCHOR_HOST_RUNNER ($ANCHOR_HOST_RUNNER) exited $rc without running the review" >&2
    anchor_host_classify_open_failure "exit $rc"
    rc="$anchor_host_rc_no_pane"
  else
    rc=$(anchor_host_read_rc "$sentinel") || rc=$?
  fi
  rm -f "$sentinel" "$launch"
  return "$rc"
}

# Run the `sh` command string $1 in the best host for a $2-mode review of an
# editor $3, and return the command's own status. $4 is an after-command for
# the launch script to run in the same pane (see `anchor_host_launch_script`).
anchor_host_run() {
  local cmd="$1" mode="${2:-diff}" editor="${3:-}" rc=0
  anchor_host_open_failure=""
  anchor_host_after="${4:-}"

  if [[ -n "${ANCHOR_HOST_RUNNER:-}" ]]; then
    anchor_host_runner_run "$cmd" || rc=$?
    return "$rc"
  fi

  anchor_review_host_select "$mode" "$editor"
  if [[ -z "$anchor_resolved_host" ]]; then
    echo "review-diff.sh: nowhere to open a review from this session. Where a review can open, and how to name a terminal of your own: $anchor_review_hosts_doc" >&2
    anchor_host_open_failure=no-pane
    return "$anchor_host_rc_no_pane"
  fi
  # Selection sourced the winner, so its review_host_run is in scope.
  review_host_run "$cmd" || rc=$?
  return "$rc"
}
