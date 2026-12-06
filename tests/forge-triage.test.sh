#!/usr/bin/env bash
# Functional test for scripts/forge-triage.sh.
#
# Drives the real script against stub `gh` / `glab` that serve a project's
# permission, so what is asserted is the threshold each forge's answer is read
# against and the invocation that fetched it.
#
# The load-bearing case is the contributor: READ on GitHub, no membership on
# GitLab. Both can file an issue and open a CR from a fork, and neither can set
# an assignee, a label, or a milestone, which `gh` reports by failing a create
# whose issue already exists. A read that fails is the other one: it has to
# come back as `unknown` with the block intact, never as a no the forge didn't
# give.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
triage_sh="$here/../scripts/forge-triage.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
ok()   { echo "ok - $*"; }

if ! command -v jq >/dev/null 2>&1; then
  echo "# jq is not on PATH; skipping"
  echo "PASS"
  exit 0
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/anchor-forge-triage-test.XXXXXX")"
cleanup() { rm -rf "$work"; }
trap cleanup EXIT

bin="$work/bin"
mkdir -p "$bin"

# Both stubs print $ANSWER, append every call to $CALL_LOG, and fail when
# $FAIL_READ is 1.
cat > "$bin/gh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
echo "gh $*" >> "$CALL_LOG"
[[ "${FAIL_READ:-0}" != 1 ]] || { echo "HTTP 401: Bad credentials" >&2; exit 1; }
case "${1:-} ${2:-}" in
  "repo view") printf '%s\n' "$ANSWER" ;;
  *) echo "stub gh: unhandled command: $*" >&2; exit 1 ;;
esac
STUB

cat > "$bin/glab" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
echo "glab $*" >> "$CALL_LOG"
[[ "${FAIL_READ:-0}" != 1 ]] || { echo "401 Unauthorized" >&2; exit 1; }
case "${1:-} ${2:-}" in
  "api projects/"*) printf '%s\n' "$ANSWER" ;;
  *) echo "stub glab: unhandled command: $*" >&2; exit 1 ;;
esac
STUB

chmod +x "$bin/gh" "$bin/glab"
PATH="$bin:$PATH"
export PATH

CALL_LOG="$work/calls.log"
ANSWER=""
FAIL_READ=0
export CALL_LOG ANSWER FAIL_READ

for name in github:github.com/o/r gitlab:gitlab.example.com/g/r; do
  git init --quiet -b main "$work/${name%%:*}"
  git -C "$work/${name%%:*}" remote add origin "https://${name#*:}.git"
done

key() { sed -n "s/^$2=//p" <<<"$1"; }

# run <forge> <answer> [args...] — in that forge's checkout, on a fresh call log.
run() {
  local forge=$1
  ANSWER=$2
  shift 2
  : > "$CALL_LOG"
  out=$(cd "$work/$forge" && bash "$triage_sh" "$@")
}

# --- GitHub: the permission names decide it ---------------------------------
for perm in TRIAGE WRITE MAINTAIN ADMIN; do
  run github "{\"viewerPermission\":\"$perm\"}"
  [[ "$(key "$out" CAN_TRIAGE)" == 1 && "$(key "$out" TRIAGE_ACCESS)" == "$perm" ]] \
    || fail "$perm should be able to triage; got: $out"
done
run github '{"viewerPermission":"READ"}'
[[ "$(key "$out" FORGE)" == github && "$(key "$out" CAN_TRIAGE)" == 0 ]] \
  || fail "READ should not be able to triage; got: $out"
grep -qx 'gh repo view --json viewerPermission' "$CALL_LOG" \
  || fail "origin's project should be read with no name: $(cat "$CALL_LOG")"
ok "GitHub: TRIAGE and above can set metadata, READ cannot"

run github '{"viewerPermission":"READ"}' --forge github --project other/repo
grep -qx 'gh repo view other/repo --json viewerPermission' "$CALL_LOG" \
  || fail "a named project should be the one read: $(cat "$CALL_LOG")"
ok "GitHub: --project names the repo that is read"

# --- GitLab: Planner (15) and above, on the project or from its group -------
run gitlab '{"permissions":{"project_access":{"access_level":30},"group_access":null}}'
[[ "$(key "$out" CAN_TRIAGE)" == 1 && "$(key "$out" TRIAGE_ACCESS)" == 30 ]] \
  || fail "a Developer should be able to triage; got: $out"
run gitlab '{"permissions":{"project_access":{"access_level":10},"group_access":{"access_level":15}}}'
[[ "$(key "$out" CAN_TRIAGE)" == 1 && "$(key "$out" TRIAGE_ACCESS)" == 15 ]] \
  || fail "the higher of the two levels should count; got: $out"
run gitlab '{"permissions":{"project_access":{"access_level":10},"group_access":null}}'
[[ "$(key "$out" CAN_TRIAGE)" == 0 ]] || fail "a Guest should not be able to triage; got: $out"
run gitlab '{"permissions":{"project_access":null,"group_access":null}}'
[[ "$(key "$out" CAN_TRIAGE)" == 0 && "$(key "$out" TRIAGE_ACCESS)" == 0 ]] \
  || fail "a project the user isn't a member of should read as no; got: $out"
grep -qx 'glab api projects/:fullpath' "$CALL_LOG" \
  || fail "origin's project should be read as :fullpath: $(cat "$CALL_LOG")"
ok "GitLab: Planner and above can set metadata, a Guest or a non-member cannot"

# --- GitLab: an MR's metadata needs Developer (30) --------------------------
for level in 15 20 25; do
  run gitlab "{\"permissions\":{\"project_access\":{\"access_level\":$level},\"group_access\":null}}" --kind cr
  [[ "$(key "$out" CAN_TRIAGE)" == 0 && "$(key "$out" TRIAGE_ACCESS)" == "$level" ]] \
    || fail "level $level should not be able to set an MR's metadata; got: $out"
  run gitlab "{\"permissions\":{\"project_access\":{\"access_level\":$level},\"group_access\":null}}" --kind issue
  [[ "$(key "$out" CAN_TRIAGE)" == 1 ]] \
    || fail "level $level should be able to set an issue's metadata; got: $out"
done
run gitlab '{"permissions":{"project_access":{"access_level":20},"group_access":{"access_level":30}}}' --kind cr
[[ "$(key "$out" CAN_TRIAGE)" == 1 ]] || fail "a Developer through the group should set an MR's metadata; got: $out"
run gitlab '{"permissions":{"project_access":null,"group_access":null}}' --kind cr
[[ "$(key "$out" CAN_TRIAGE)" == 0 ]] || fail "a non-member should not set an MR's metadata; got: $out"
ok "GitLab: an MR's metadata needs Developer, where an issue's needs Planner"

run gitlab '{"permissions":null}'
[[ "$(key "$out" CAN_TRIAGE)" == 0 && "$(key "$out" TRIAGE_ACCESS)" == 0 ]] \
  || fail "a null permissions object should read as no; got: $out"
ok "GitLab: a null permissions object reads as no"

run github '{"viewerPermission":"TRIAGE"}' --kind cr
[[ "$(key "$out" CAN_TRIAGE)" == 1 ]] || fail "TRIAGE should set a PR's metadata; got: $out"
run github '{"viewerPermission":"READ"}' --kind cr
[[ "$(key "$out" CAN_TRIAGE)" == 0 ]] || fail "READ should not set a PR's metadata; got: $out"
ok "GitHub: the threshold is the same for a PR as for an issue"

run gitlab '{"permissions":{"project_access":null,"group_access":null}}' \
  --forge gitlab --project group/sub/project --host gitlab.example.com
grep -qx 'glab api projects/group%2Fsub%2Fproject --hostname gitlab.example.com' "$CALL_LOG" \
  || fail "a named project should be encoded and its host passed: $(cat "$CALL_LOG")"
ok "GitLab: --project is URL-encoded and --host is passed through"

# --- a read that fails, or answers with nothing, is unknown ------------------
FAIL_READ=1 run github ''
[[ "$(key "$out" CAN_TRIAGE)" == unknown ]] || fail "a failed read should be unknown; got: $out"
[[ "$(key "$out" TRIAGE_NOTE)" == *"Bad credentials"* ]] || fail "the CLI's words should be carried: $out"
FAIL_READ=1 run gitlab ''
[[ "$(key "$out" CAN_TRIAGE)" == unknown ]] || fail "a failed read should be unknown; got: $out"
run github '{}'
[[ "$(key "$out" CAN_TRIAGE)" == unknown ]] || fail "no permission in the answer should be unknown; got: $out"
run gitlab 'not json'
[[ "$(key "$out" CAN_TRIAGE)" == unknown ]] || fail "an unreadable answer should be unknown; got: $out"
ok "a read that fails or answers with nothing reports unknown, with the block intact"

# --- usage -------------------------------------------------------------------
status=0
( cd "$work/github" && bash "$triage_sh" --forge bitbucket >/dev/null 2>&1 ) || status=$?
[[ "$status" -eq 64 ]] || fail "an unknown forge should exit 64, got $status"
ok "an unknown --forge is a usage error"
status=0
( cd "$work/github" && bash "$triage_sh" --kind epic >/dev/null 2>&1 ) || status=$?
[[ "$status" -eq 64 ]] || fail "an unknown kind should exit 64, got $status"
ok "an unknown --kind is a usage error"

echo "PASS"
