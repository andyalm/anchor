#!/usr/bin/env bash
# Functional test for scripts/lib/review-host.sh (anchor_host_launch_script).
#
# The pane iTerm2 opens runs this generated script and nothing else, so what the
# script carries is the whole of the pane's context. The launch is AppleScript
# and unreachable from CI, but the script it hands over is plain text: the suite
# generates one and runs it, which is what the pane does.
#
# The directory is the part with teeth. A review arrives as git refs resolved
# against the repo review-diff.sh --repo picked, and the pane inherits iTerm2's
# directory rather than the caller's, so a script that does not cd renders the
# wrong repo's diff — or, where that repo is clean, nothing at all.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../scripts/lib/review-host.sh
source "$here/../scripts/lib/review-host.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
ok()   { echo "ok - $*"; }

work="$(mktemp -d "${TMPDIR:-/tmp}/anchor-review-host-test.XXXXXX")"
cleanup() { rm -rf "$work"; }
trap cleanup EXIT

# AppleScript reports the application lookup and a missing session separately.
CODEX_SANDBOX=seatbelt anchor_host_classify_open_failure "Can’t get application id \"com.googlecode.iterm2\". (-1728)"
[ "$anchor_host_open_failure" = sandboxed ] || fail "the sandbox blocked the iTerm2 lookup"
CODEX_SANDBOX=seatbelt anchor_host_classify_open_failure 'session not found: old-session-id'
[ "$anchor_host_open_failure" = no-pane ] || fail "a missing iTerm2 session is an ordinary launch failure"
ok "iTerm2: a denied application lookup and a stale session get distinct causes"

# A space and a quote in the directory: both survive only through the quoting
# anchor_host_sq does, and a pane that loses either lands somewhere else.
target="$work/re po's repo"
mkdir -p "$target"

run_launch() {
  local script="$1" sentinel="$2"
  ( cd / && sh "$script" "$sentinel" )
}

# --- the pane runs in the directory the command was resolved against
launch="$work/launch-cwd.sh"
sentinel="$work/rc-cwd"
( cd "$target" && anchor_host_launch_script 'pwd -P > ../seen-cwd' > "$launch" )
run_launch "$launch" "$sentinel"
[ "$(cat "$work/seen-cwd")" = "$(cd "$target" && pwd -P)" ] || fail "pane ran in $(cat "$work/seen-cwd")"
ok "the pane runs in the caller's directory, quoting and all"

# --- the command's status reaches the sentinel, written whole via the .tmp swap.
# revdiff reports captured annotations as exit 10, which the adapter reads as a
# verdict, so a status the pane drops is a review that came back blank.
launch="$work/launch-rc.sh"
sentinel="$work/rc-status"
( cd "$target" && anchor_host_launch_script '( exit 10 )' > "$launch" )
run_launch "$launch" "$sentinel"
[ "$(cat "$sentinel")" = 10 ] || fail "sentinel holds $(cat "$sentinel"), want 10"
ok "the command's own status reaches the sentinel"

# --- an after-command runs in the same pane once the command exits, given its
# status, and the command runs again while it exits 0: the pane's Go back
# (DIFF-49) reopens the review where the reviewer already is.
launch="$work/launch-after.sh"
sentinel="$work/rc-after"
cat > "$work/after.sh" <<'EOF'
printf '%s\n' "$1" >> "$(dirname "$0")/after.log"
[ "$(wc -l < "$(dirname "$0")/after.log")" -lt 2 ]
EOF
(
  cd "$target"
  anchor_host_after="sh $(anchor_host_sq "$work/after.sh")"
  anchor_host_launch_script "echo run >> $(anchor_host_sq "$work/runs.log"); ( exit 10 )" > "$launch"
)
run_launch "$launch" "$sentinel"
[ "$(wc -l < "$work/runs.log" | tr -d ' ')" = 2 ] || fail "the command should run twice: $(cat "$work/runs.log")"
[ "$(tr '\n' ' ' < "$work/after.log")" = "10 10 " ] || fail "the after-command should get each status: $(cat "$work/after.log")"
[ "$(cat "$sentinel")" = 10 ] || fail "sentinel holds $(cat "$sentinel"), want 10"
ok "an after-command gets the status in the pane, and exiting 0 runs the command again"

# --- the caller's PATH and editor reach the pane, which starts on neither
launch="$work/launch-env.sh"
sentinel="$work/rc-env"
(
  cd "$target"
  # $PATH and $EDITOR belong to the pane's shell, not to this one.
  # shellcheck disable=SC2016
  PATH="$work/bin:$PATH" EDITOR='my editor --wait' anchor_host_launch_script \
    'printf "%s\n%s\n" "$PATH" "$EDITOR" > ../seen-env' > "$launch"
)
run_launch "$launch" "$sentinel"
grep -q "^$work/bin:" "$work/seen-env"          || fail "PATH did not reach the pane"
grep -qx 'my editor --wait' "$work/seen-env"    || fail "EDITOR did not reach the pane"
ok "the caller's PATH and EDITOR reach the pane"

# --- an unset variable is left unset rather than exported empty, so the pane
# falls back the way the caller would rather than to an empty editor
launch="$work/launch-unset.sh"
( cd "$target" && env -u VISUAL bash -c "source '$here/../scripts/lib/review-host.sh'; anchor_host_launch_script ':'" > "$launch" )
if grep -q 'VISUAL' "$launch"; then fail "an unset VISUAL was exported anyway"; fi
ok "an unset variable is not exported"

# --- the dispatcher reaches the selected host's own runner. Driven through
# `gui`, the one host that needs no terminal to put up: it is what a blocking
# editor selects, and its runner evaluates the command string directly, so a
# marker the command leaves behind is proof the dispatch landed.
marker="$work/dispatched"
rc=0
( TMUX='' ANCHOR_HOST_RUNNER='' ITERM_SESSION_ID='' AGTERM_SESSION_ID='' \
  anchor_host_run "touch '$marker'" edit 'fake-editor --wait' ) || rc=$?
[ "$rc" -eq 0 ]     || fail "the gui host should return the command's own status, got $rc"
[ -f "$marker" ]    || fail "the dispatcher never reached the host's runner"
ok "the dispatcher runs the command in the host it selected"

# --- and reports its own status where no host can be reached, rather than
# running the command somewhere it did not choose.
rc=0
( TMUX='' ANCHOR_HOST_RUNNER='' ITERM_SESSION_ID='' AGTERM_SESSION_ID='' \
  anchor_host_run "touch '$work/never'" diff ) </dev/null || rc=$?
[ "$rc" -eq "$anchor_host_rc_no_pane" ] || fail "no host should report no-pane, got $rc"
[ ! -f "$work/never" ]                   || fail "the command ran with no host to run it in"
ok "with nowhere to open, the dispatcher runs nothing and says so"

# --- a result written as the host goes down is read, not discarded. Quitting the
# tool is what closes the pane, so every ordinary review ends with the status
# landing and the pane dying in the same breath; a liveness probe that happens to
# fall in that second answers for a moment already past. Before the sentinel was
# re-read, roughly one review in fifteen came back `pane-closed` with its verdict
# sitting unread on disk.
sentinel="$work/rc-quit"
: > "$sentinel"
( sleep 1.5
  printf %s 10 > "$sentinel.tmp" && mv -f "$sentinel.tmp" "$sentinel"
  touch "$sentinel.dead" ) &
probe_alive() { [ ! -e "$sentinel.dead" ]; }
rc=0
seen=$(anchor_host_probe_seconds=1 anchor_host_await "$sentinel" probe_alive x) || rc=$?
wait
[ "$rc" -eq 0 ]   || fail "a written status should be returned, not $rc"
[ "$seen" = 10 ]  || fail "the wait returned '$seen', want the 10 on disk"
ok "a status written as the pane closes is read rather than discarded"

# --- and a pane that closes having written nothing is still the abandoned review
# it always was.
sentinel="$work/rc-abandoned"
: > "$sentinel"
( sleep 1.5; touch "$sentinel.dead" ) &
rc=0
anchor_host_probe_seconds=1 anchor_host_await "$sentinel" probe_alive x >/dev/null 2>&1 || rc=$?
wait
[ "$rc" -eq "$anchor_host_rc_no_result" ] || fail "an empty sentinel should report no-result, got $rc"
ok "a pane closed without writing reports no-result"

# ============================ the agterm host ==============================
# The overlay is opened through agtermctl, so a stub stands in for it: `overlay
# open` runs the command string the way agterm's `sh -c` does and records the
# argv it was handed, and AGTERM_STUB_FAIL makes it refuse the open instead.
# Every `session status` call is logged one per line, and AGTERM_STUB_STATUS_FAIL
# refuses them the way agterm refuses a write from a pane that doesn't own the
# status.
stubbin="$work/stubbin"; mkdir -p "$stubbin"
cat > "$stubbin/agtermctl" <<'EOF'
#!/usr/bin/env bash
if [ "$1 $2" = "session status" ]; then
  echo "$*" >> "$AGTERM_STUB_STATUS"
  [ -z "${AGTERM_STUB_STATUS_FAIL:-}" ] || { echo "error: blocked status owned by pane split" >&2; exit 1; }
  exit 0
fi
[ "$1 $2 $3" = "session overlay open" ] || exit 0
printf '%s\n' "$@" > "$AGTERM_STUB_ARGV"
[ -z "${AGTERM_STUB_FAIL:-}" ] || { echo "error: pane overlay already open" >&2; exit 1; }
cd / && sh -c "$4"
EOF
chmod +x "$stubbin/agtermctl"

agterm_run() {
  rm -f "$work/agterm-status"
  ( cd "$target" && PATH="$stubbin:$PATH" AGTERM_SESSION_ID=SESSION-1 \
      AGTERM_PANE=left AGTERM_PANE_ID=PANE-1 \
      AGTERM_SOCKET="$work/agterm.sock" AGTERM_STUB_ARGV="$work/agterm-argv" \
      AGTERM_STUB_STATUS="$work/agterm-status" \
      bash -c "source '$here/../scripts/lib/review-host.sh'
               source '$here/../scripts/review/hosts/agterm.sh'
               review_host_run \"\$1\"" _ "$1" )
}

# --- the overlay opens on the calling session, not whichever one is selected,
# and the command's own status comes back through the sentinel
rc=0
agterm_run 'pwd -P > ../seen-agterm-cwd; ( exit 10 )' || rc=$?
[ "$rc" -eq 10 ] || fail "the agterm host should return the command's status, got $rc"
[ "$(cat "$work/seen-agterm-cwd")" = "$(cd "$target" && pwd -P)" ] || fail "the overlay ran in $(cat "$work/seen-agterm-cwd")"
grep -A1 -x -- '--target' "$work/agterm-argv" | grep -qx SESSION-1 \
  || fail "the overlay was not addressed to the calling session"
grep -qx "$work/agterm.sock" "$work/agterm-argv" || fail "agtermctl was not pointed at the session's socket"
ok "agterm: the overlay runs on the calling session, in the caller's directory, and returns the status"

# --- the overlay opens in place: selecting the session would switch the tab
# under a user who has moved on, so its sidebar row is marked instead, from the
# caller's pane, and the mark is cleared once the review closes
! grep -qx -- '--follow' "$work/agterm-argv" || fail "the overlay switched to the calling session's tab"
status_set="session status blocked --auto-reset --pane left --pane-id PANE-1 --target SESSION-1 --socket $work/agterm.sock"
status_clear="session status idle --pane left --pane-id PANE-1 --target SESSION-1 --socket $work/agterm.sock"
[ "$(cat "$work/agterm-status")" = "$(printf '%s\n%s' "$status_set" "$status_clear")" ] \
  || fail "the waiting session was not marked and then cleared from the caller's pane: $(cat "$work/agterm-status")"
ok "agterm: the overlay opens without switching tabs, and marks the waiting session until it closes"

# --- the mark is an extra on top of the overlay, so a refused write leaves the
# review to run and report its own status
rc=0
AGTERM_STUB_STATUS_FAIL=1 agterm_run '( exit 10 )' 2>/dev/null || rc=$?
[ "$rc" -eq 10 ] || fail "a refused status write should not change the review's status, got $rc"
ok "agterm: a refused status write does not fail the review"

# --- an overlay that never opened ran nothing, and says so
rc=0
AGTERM_STUB_FAIL=1 agterm_run "touch '$work/agterm-never'" 2>/dev/null || rc=$?
[ "$rc" -eq "$anchor_host_rc_no_pane" ] || fail "a refused overlay should report no-pane, got $rc"
[ ! -f "$work/agterm-never" ]            || fail "the command ran with no overlay to run it in"
[ ! -f "$work/agterm-status" ]           || fail "a session was marked waiting on an overlay that never opened"
ok "agterm: an overlay that could not open reports no-pane"

# --- selection: the session has to be named and its socket live. An agterm that
# lost the socket to another instance advertises a path nothing listens on.
agterm_selected() {
  ( PATH="$stubbin:$PATH" TMUX='' ANCHOR_HOST_RUNNER='' ITERM_SESSION_ID='' \
      AGTERM_SESSION_ID="$1" AGTERM_SOCKET="$2" \
      bash -c "source '$here/../scripts/lib/review-host.sh'; anchor_review_host diff" </dev/null )
}
: > "$work/not-a-socket"
[ -z "$(agterm_selected '' "$work/not-a-socket")" ]        || fail "agterm selected with no session id"
[ -z "$(agterm_selected SESSION-1 "$work/not-a-socket")" ] || fail "agterm selected with no live socket"
ok "agterm: not selected without a named session and a live socket"

if command -v python3 >/dev/null 2>&1; then
  sock="$work/live.sock"
  python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' "$sock"
  [ "$(agterm_selected SESSION-1 "$sock")" = agterm ] || fail "a named agterm session should select the agterm host"
  ok "agterm: a named session with a live socket selects the agterm host"
fi

# --- iTerm2 keeps a split's command on its profile, so Cmd+D in the review pane
# runs it again. The command runs the review once; any replay is a plain shell,
# never a second review writing the first one's result.
# shellcheck disable=SC2016  # the stub's own $1, expanded when it runs
printf '#!/bin/sh\necho "review $1" >> "%s/iterm2-runs"\n' "$work" > "$work/iterm2-launch"
printf '#!/bin/sh\necho shell >> "%s/iterm2-runs"\n' "$work" > "$work/iterm2-shell"
chmod +x "$work/iterm2-launch" "$work/iterm2-shell"
pane_cmd=$(bash -c "source '$here/../scripts/lib/review-host.sh'
                    source '$here/../scripts/review/hosts/iterm2.sh'
                    iterm2_pane_command \"\$1\" \"\$2\"" _ "$work/iterm2-launch" "$work/iterm2-sentinel")
eval "SHELL='$work/iterm2-shell' $pane_cmd"
eval "SHELL='$work/iterm2-shell' $pane_cmd"
[ "$(cat "$work/iterm2-runs")" = "$(printf 'review %s\nshell' "$work/iterm2-sentinel")" ] \
  || fail "a replayed review pane should open a shell, not a second review: $(cat "$work/iterm2-runs")"
ok "iterm2: the pane runs the review once, and a split of it (Cmd+D) opens a plain shell"

echo "PASS: review-host"
