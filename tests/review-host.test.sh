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

# --- ANCHOR_HOST_RUNNER gets one argument, and it is the launch script, not the
# bare command: a runner written to the documented contract runs the
# after-command (the pane's verdict prompt, DIFF-49) without knowing it exists.
# The command's status comes back through the sentinel, so a runner that
# reports its own status instead doesn't change it.
cat > "$work/one-arg-runner.sh" <<'EOF'
#!/bin/sh
[ "$#" -eq 1 ] || { echo "runner got $# arguments" > "$(dirname "$0")/runner-argc"; exit 1; }
sh -c "$1"
exit 0
EOF
chmod +x "$work/one-arg-runner.sh"
cat > "$work/runner-after.sh" <<'EOF'
printf '%s\n' "$1" >> "$(dirname "$0")/runner-after.log"
exit 1
EOF
rc=0
(
  cd "$target"
  ANCHOR_HOST_RUNNER="$work/one-arg-runner.sh" \
    anchor_host_run '( exit 10 )' diff '' "sh $(anchor_host_sq "$work/runner-after.sh")"
) || rc=$?
[ ! -e "$work/runner-argc" ] || fail "$(cat "$work/runner-argc")"
[ "$(cat "$work/runner-after.log" 2>/dev/null)" = 10 ] || fail "a one-argument runner should reach the after-command, given the status"
[ "$rc" = 10 ] || fail "the command's status should come back through the sentinel, got $rc"
ok "ANCHOR_HOST_RUNNER: a one-argument runner runs the after-command, and the command's status comes back"

# --- a runner that exits nonzero without running the script never put the
# review on screen, and says so the way a host whose pane would not open does,
# rather than passing its own status off as the tool's.
printf '#!/bin/sh\nexit 3\n' > "$work/failing-runner.sh"
chmod +x "$work/failing-runner.sh"
out=$(
  rc=0; ANCHOR_HOST_RUNNER="$work/failing-runner.sh" anchor_host_run 'true' diff 2>/dev/null || rc=$?
  printf '%s %s' "$rc" "$anchor_host_open_failure"
)
[ "$out" = "$anchor_host_rc_no_pane no-pane" ] || fail "a runner that never ran the review should read as no-pane, got: $out"
ok "ANCHOR_HOST_RUNNER: a runner that fails before running the review reports no-pane"

# --- the dispatcher reaches the selected host's own runner. Driven through
# `gui`, the one host that needs no terminal to put up: it is what a blocking
# editor selects, and its runner evaluates the command string directly, so a
# marker the command leaves behind is proof the dispatch landed.
marker="$work/dispatched"
rc=0
( TMUX='' ANCHOR_HOST_RUNNER='' ITERM_SESSION_ID='' AGTERM_SESSION_ID='' ZELLIJ='' \
  anchor_host_run "touch '$marker'" edit 'fake-editor --wait' ) || rc=$?
[ "$rc" -eq 0 ]     || fail "the gui host should return the command's own status, got $rc"
[ -f "$marker" ]    || fail "the dispatcher never reached the host's runner"
ok "the dispatcher runs the command in the host it selected"

# --- and reports its own status where no host can be reached, rather than
# running the command somewhere it did not choose.
rc=0
( TMUX='' ANCHOR_HOST_RUNNER='' ITERM_SESSION_ID='' AGTERM_SESSION_ID='' ZELLIJ='' \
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
  ( PATH="$stubbin:$PATH" TMUX='' ANCHOR_HOST_RUNNER='' ITERM_SESSION_ID='' ZELLIJ='' \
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

# ============================ the zellij host ==============================
# The pane is opened through the zellij CLI, so a stub stands in for it: `run`
# records the argv it was handed, names the pane it opened, and runs what
# follows `--` from another directory, the way the server does. ZELLIJ_STUB_FAIL
# refuses the open, ZELLIJ_STUB_ABANDON opens a pane that never runs its
# command and is gone when asked after, and ZELLIJ_STUB_OLD is a zellij from
# before the actions the host needs.
zjbin="$work/zjbin"; mkdir -p "$zjbin"
cat > "$zjbin/zellij" <<'EOF'
#!/usr/bin/env bash
case "$1 ${2:-}" in
  "action show-floating-panes")
    if [ "${3:-}" = --help ]; then [ -z "${ZELLIJ_STUB_OLD:-}" ]; exit; fi
    echo "$*" >> "$ZELLIJ_STUB_SHOWN"
    exit 0 ;;
  "action list-panes")
    case " $* " in
      *" --json "*)
        # A title written to the pane's terminal shows in the session the pane
        # is in (ZELLIJ_STUB_HOME) and in no other.
        title=shell
        if [ -n "${ZELLIJ_STUB_TTY:-}" ] && [ "${ZELLIJ_SESSION_NAME:-}" = "${ZELLIJ_STUB_HOME:-}" ]; then
          written=$(sed -n 's/.*]2;\(anchor-review-[0-9-]*\).*/\1/p' "$ZELLIJ_STUB_TTY" 2>/dev/null)
          title="${written:-shell}"
        fi
        printf '[{"id":7,"is_plugin":true,"tab_id":0},{"id":7,"is_plugin":false,"tab_id":3,"title":"%s"}]\n' "$title" ;;
      *) printf 'PANE_ID  TYPE  TITLE\n'
         [ -n "${ZELLIJ_STUB_ABANDON:-}" ] || printf 'terminal_7  terminal  anchor review\n' ;;
    esac
    exit 0 ;;
  "list-sessions "*)
    [ -z "${ZELLIJ_STUB_SESSIONS:-}" ] || printf '%s\n' "$ZELLIJ_STUB_SESSIONS"
    exit 0 ;;
esac
[ "$1" = run ] || exit 0
printf '%s\n' "$@" > "$ZELLIJ_STUB_ARGV"
basename "$0" > "$ZELLIJ_STUB_ARGV.bin"
printf '%s\n' "${ZELLIJ_SESSION_NAME:-}" > "$ZELLIJ_STUB_ARGV.session"
[ -z "${ZELLIJ_STUB_FAIL:-}" ] || { echo "error: no active session" >&2; exit 1; }
while [ "$1" != -- ]; do shift; done; shift
echo terminal_7
[ -n "${ZELLIJ_STUB_ABANDON:-}" ] || ( cd / && "$@" >/dev/null )
exit 0
EOF
chmod +x "$zjbin/zellij"

# wsl.exe as a zellij on Windows would start it: `-d <distro> -e <command>`.
wslbin="$work/wslbin"; mkdir -p "$wslbin"
cat > "$wslbin/wsl.exe" <<'EOF'
#!/usr/bin/env bash
shift 3
exec "$@"
EOF
chmod +x "$wslbin/wsl.exe"
# The zellij on Windows, which WSL reaches only by its full name.
cp "$zjbin/zellij" "$wslbin/zellij.exe"

# $1 is the command. The WSL pair is the caller's to name and empty otherwise,
# so the suite reads the same from a WSL shell as from any other.
zellij_run() {
  : > "$work/zellij-shown"
  ( cd "$target" && PATH="${ZJ_PATH:-$zjbin:$PATH}" ZELLIJ=0 \
      WSL_DISTRO_NAME="${ZJ_DISTRO:-}" WSLENV="${ZJ_WSLENV:-}" \
      ZELLIJ_STUB_ARGV="$work/zellij-argv" ZELLIJ_STUB_SHOWN="$work/zellij-shown" \
      bash -c "source '$here/../scripts/lib/review-host.sh'
               source '$here/../scripts/review/hosts/zellij.sh'
               anchor_host_probe_seconds=1
               review_host_run \"\$1\"" _ "$1" )
}

# The same, in a pane with an id and a terminal, which a file stands in for.
# ZJ_SESSION is the name the pane was started with, ZJ_HOME the session it is
# in now, and ZJ_SESSIONS what `zellij list-sessions` prints. The ZJ_ names are
# the caller's to set, which shellcheck can't see from here.
# shellcheck disable=SC2153
zellij_run_in_session() {
  : > "$work/zellij-tty"
  rm -f "$work/zellij-argv.session"
  ( cd "$target" && PATH="$zjbin:$PATH" ZELLIJ=0 ZELLIJ_PANE_ID=7 WSL_DISTRO_NAME='' WSLENV='' \
      ZELLIJ_SESSION_NAME="$ZJ_SESSION" ZELLIJ_STUB_HOME="$ZJ_HOME" ZELLIJ_STUB_SESSIONS="$ZJ_SESSIONS" \
      ZELLIJ_STUB_TTY="${ZJ_TTY-$work/zellij-tty}" \
      ZELLIJ_STUB_ARGV="$work/zellij-argv" ZELLIJ_STUB_SHOWN="$work/zellij-shown" \
      bash -c "source '$here/../scripts/lib/review-host.sh'
               source '$here/../scripts/review/hosts/zellij.sh'
               anchor_host_probe_seconds=1
               zellij_own_tty() { [ -n \"\$ZELLIJ_STUB_TTY\" ] && printf %s \"\$ZELLIJ_STUB_TTY\"; }
               review_host_run \"\$1\"" _ "$1" )
}

# --- the pane floats beside the calling pane, closes itself, and the command's
# own status comes back through the sentinel
rc=0
zellij_run 'pwd -P > ../seen-zellij-cwd; ( exit 10 )' || rc=$?
[ "$rc" -eq 10 ] || fail "the zellij host should return the command's status, got $rc"
[ "$(cat "$work/seen-zellij-cwd")" = "$(cd "$target" && pwd -P)" ] || fail "the pane ran in $(cat "$work/seen-zellij-cwd")"
for flag in --floating --near-current-pane --close-on-exit; do
  grep -qx -- "$flag" "$work/zellij-argv" || fail "the pane was opened without $flag"
done
! grep -qx 'wsl.exe' "$work/zellij-argv" || fail "a zellij on this side was handed wsl.exe"
ok "zellij: a floating pane beside the caller runs in the caller's directory and returns the status"

# --- a pane opened beside the caller does not raise a tab's hidden floating
# panes, so the host raises them — on the review's tab, not the one in view
[ "$(cat "$work/zellij-shown")" = "action show-floating-panes --tab-id 3" ] \
  || fail "the review's tab was not asked to show its floating panes: $(cat "$work/zellij-shown")"
ok "zellij: the review's own tab shows its floating panes"

# --- a zellij on Windows starts Windows programs, so from WSL the pane runs
# wsl.exe in the session's distribution and that runs the script
rc=0
ZJ_PATH="$wslbin:$zjbin:$PATH" ZJ_DISTRO=Ubuntu ZJ_WSLENV='USERPROFILE/p:ZELLIJ/u:ZELLIJ_PANE_ID' \
  zellij_run '( exit 10 )' || rc=$?
[ "$rc" -eq 10 ] || fail "a review bridged through wsl.exe should return the command's status, got $rc"
[ "$(sed -n '/^--$/,$p' "$work/zellij-argv" | sed -n '2,5p' | tr '\n' ' ')" = "wsl.exe -d Ubuntu -e " ] \
  || fail "the pane was not bridged into the session's distribution: $(tr '\n' ' ' < "$work/zellij-argv")"
[ "$(cat "$work/zellij-argv.bin")" = zellij.exe ] || fail "from WSL, a zellij on Windows should be called as zellij.exe"
ok "zellij: from WSL, a zellij on Windows runs the review through wsl.exe"

# --- ZELLIJ set by a zellij inside WSL is not named in WSLENV, and needs no bridge
ZJ_DISTRO=Ubuntu ZJ_WSLENV='USERPROFILE/p:ZELLIJ_PANE_ID' zellij_run 'true' \
  || fail "a zellij inside WSL should run the review"
! grep -qx 'wsl.exe' "$work/zellij-argv" || fail "a zellij inside WSL was handed wsl.exe"
[ "$(cat "$work/zellij-argv.bin")" = zellij ] || fail "a zellij inside WSL should be called as zellij"
ok "zellij: a zellij running inside WSL is not bridged"

# --- a pane that never opened ran nothing, and says so
rc=0
ZELLIJ_STUB_FAIL=1 zellij_run "touch '$work/zellij-never'" 2>/dev/null || rc=$?
[ "$rc" -eq "$anchor_host_rc_no_pane" ] || fail "a refused pane should report no-pane, got $rc"
[ ! -f "$work/zellij-never" ]            || fail "the command ran with no pane to run it in"
ok "zellij: a pane that could not open reports no-pane"

# --- a pane closed before its command reported is no result, not a status
rc=0
ZELLIJ_STUB_ABANDON=1 zellij_run 'true' 2>/dev/null || rc=$?
[ "$rc" -eq "$anchor_host_rc_no_result" ] || fail "a closed pane should report no-result, got $rc"
ok "zellij: a pane closed without writing reports no-result"

# --- a pane keeps the session name it started with. Renamed since, the session
# is found through the pane's terminal: the stale name hangs, or belongs to a
# newer session whose pane of the same id is someone else's
zj_sessions='gone [Created 3days ago] (EXITED - attach to resurrect)
first [Created 2h 1m ago]
renamed [Created 1h 5m ago] '
ZJ_SESSION=first ZJ_HOME=first ZJ_SESSIONS="$zj_sessions" zellij_run_in_session 'true' \
  || fail "a session that kept its name should run the review"
[ "$(cat "$work/zellij-argv.session")" = first ] \
  || fail "the pane opened in '$(cat "$work/zellij-argv.session")', not the session it is in"
ok "zellij: a session that kept its name is used as named"

ZJ_SESSION=old-name ZJ_HOME=renamed ZJ_SESSIONS="$zj_sessions" zellij_run_in_session 'true' \
  || fail "a renamed session should still run the review"
[ "$(cat "$work/zellij-argv.session")" = renamed ] \
  || fail "the pane opened in '$(cat "$work/zellij-argv.session")', not the renamed session"
ok "zellij: a renamed session is found by the pane's terminal"

ZJ_SESSION=first ZJ_HOME=renamed ZJ_SESSIONS="$zj_sessions" zellij_run_in_session 'true' \
  || fail "a session whose old name was taken should still run the review"
[ "$(cat "$work/zellij-argv.session")" = renamed ] \
  || fail "the pane opened in '$(cat "$work/zellij-argv.session")', the session that took the old name"
ok "zellij: a newer session that took the old name is passed over"

[ "$(cat "$work/zellij-tty")" = "$(printf '\033[23;0t')" ] \
  || fail "the pane's own title was not put back"
ok "zellij: the pane's title is put back"

# --- with no terminal to ask through, the name stands while a session has it,
# and a name no running session has stops the review instead of hanging it
ZJ_TTY='' ZJ_SESSION=first ZJ_HOME=renamed ZJ_SESSIONS="$zj_sessions" zellij_run_in_session 'true' \
  || fail "the given name should stand where the session cannot be asked after"
[ "$(cat "$work/zellij-argv.session")" = first ] || fail "the given name was not kept"
rc=0
ZJ_TTY='' ZJ_SESSION=gone ZJ_HOME=renamed ZJ_SESSIONS="$zj_sessions" \
  zellij_run_in_session "touch '$work/zellij-never'" 2>/dev/null || rc=$?
[ "$rc" -eq "$anchor_host_rc_no_pane" ] || fail "a name no running session has should report no-pane, got $rc"
[ ! -f "$work/zellij-argv.session" ]     || fail "a pane was asked of a session that is not running"
ok "zellij: without a terminal the name stands, and a name no session has reports no-pane"

# --- selection: inside zellij, for both modes, behind tmux and ahead of the
# rest; passed over where zellij is too old to name the pane it opened, or
# sits on Windows with no wsl.exe to reach back through
zellij_selected() {
  ( PATH="${ZJ_PATH:-$zjbin:$PATH}" TMUX="${ZJ_TMUX:-}" ANCHOR_HOST_RUNNER='' ITERM_SESSION_ID='' \
      AGTERM_SESSION_ID='' ZELLIJ="$1" WSL_DISTRO_NAME="${ZJ_DISTRO:-}" WSLENV="${ZJ_WSLENV:-}" \
      bash -c "source '$here/../scripts/lib/review-host.sh'; anchor_review_host \"\$1\" \"\$2\"" _ "${2:-diff}" "${3:-}" </dev/null )
}
[ "$(zellij_selected 0)" = zellij ]         || fail "a zellij session should select the zellij host"
[ "$(zellij_selected 0 edit vi)" = zellij ] || fail "edit should reach the zellij host, as diff does"
[ "$(zellij_selected '')" != zellij ]       || fail "zellij selected outside a zellij session"
[ "$(ZELLIJ_STUB_OLD=1 zellij_selected 0)" != zellij ] || fail "zellij selected though it cannot name the pane it opens"
ok "zellij: selected inside a session, for both modes, where zellij is new enough"

mkdir -p "$work/zjtmuxbin"
printf '#!/usr/bin/env bash\nexit 0\n' > "$work/zjtmuxbin/tmux"; chmod +x "$work/zjtmuxbin/tmux"
[ "$(ZJ_PATH="$work/zjtmuxbin:$zjbin:$PATH" ZJ_TMUX=stub zellij_selected 0)" = tmux ] \
  || fail "tmux should outrank zellij where a session is inside both"
ok "zellij: tmux outranks it"

[ "$(ZJ_PATH="$zjbin:/usr/bin:/bin" ZJ_DISTRO=Ubuntu ZJ_WSLENV=ZELLIJ zellij_selected 0)" != zellij ] \
  || fail "zellij on Windows selected with no wsl.exe to run the review through"
[ "$(ZJ_PATH="$wslbin:$zjbin:/usr/bin:/bin" ZJ_DISTRO=Ubuntu ZJ_WSLENV=ZELLIJ zellij_selected 0)" = zellij ] \
  || fail "zellij on Windows should be selected where wsl.exe can run the review"
mkdir -p "$work/wslonly"; cp "$wslbin/wsl.exe" "$work/wslonly/"
[ "$(ZJ_PATH="$work/wslonly:$zjbin:/usr/bin:/bin" ZJ_DISTRO=Ubuntu ZJ_WSLENV=ZELLIJ zellij_selected 0)" != zellij ] \
  || fail "zellij on Windows selected with no zellij.exe to call"
ok "zellij: on Windows it is selected only where zellij.exe and wsl.exe are on PATH"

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
