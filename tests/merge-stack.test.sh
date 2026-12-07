#!/usr/bin/env bash
# Functional test for scripts/merge-stack.sh.
#
# Drives the real script from a copy of scripts/ in which the helpers it calls
# (stack.sh, merge-gates.sh, merge.sh, announce.sh) are stubs serving fixtures,
# so what is asserted is merge-stack.sh's own decisions. The branches are real:
# a bare origin holds main <- a (#1) <- b (#2) <- c (#3), because whether each
# branch sits on the one below and whether each merge applies cleanly are read
# from git, not from a fixture.
#
# The cases worth pinning: the path each forge and method gets (atomic, or
# sequential, or declined because a branch would have to be rewritten between
# merges); a branch not on the head below it, and a mid-stack conflict, both
# declined before anything lands; the lowest blocked CR capping what lands; and
# a sequential land that retargets each next CR before the merge deletes its
# base, puts the target back when a merge is refused, and stops when a re-read
# gate blocks.
set -euo pipefail

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

fail() { echo "FAIL: $*" >&2; exit 1; }
ok()   { echo "ok - $*"; }
val()  { sed -n "s/^$1=//p" <<<"$out" | head -1; }
expect() { [[ "$(val "$1")" == "$2" ]] || fail "$3: $1 was '$(val "$1")', expected '$2'"$'\n'"$out"; }

command -v jq >/dev/null || { echo "SKIP: jq not installed"; exit 0; }

work="$(mktemp -d "${TMPDIR:-/tmp}/anchor-merge-stack-test.XXXXXX")"
cleanup() { rm -rf "$work"; }
trap cleanup EXIT

scripts="$work/scripts"
bin="$work/bin"
fx="$work/fx"
state="$work/state"
mkdir -p "$scripts" "$bin" "$fx" "$state"
cp "$here/../scripts/merge-stack.sh" "$scripts/"
cp -R "$here/../scripts/lib" "$scripts/lib"
export FX="$fx" STATE="$state" CALL_LOG="$work/calls.log"

# --- stub helpers -------------------------------------------------------------

cat > "$scripts/stack.sh" <<'EOF'
#!/usr/bin/env bash
echo "stack.sh $*" >> "$CALL_LOG"
if [[ "$1" == link ]]; then
  [[ -f "$FX/link-confirm" && " $* " != *" --allow-others "* ]] && { cat "$FX/link-confirm"; exit 66; }
  printf 'LINK=done\nNATIVE_STACK_NUMBER=9\n'
  exit 0
fi
cat "$FX/show"
EOF

# A CR's gates come from its fixture; its target from the state a retarget wrote.
cat > "$scripts/merge-gates.sh" <<'EOF'
#!/usr/bin/env bash
n=$2
# A read that fails once the CR has been retargeted, which is after the one below landed.
[[ -f "$FX/fail-gates-$n" && -f "$STATE/target-$n" ]] && { echo "MERGE_GATES_ERROR=$(cat "$FX/fail-gates-$n")"; exit 1; }
# A gate that changes once the CR is retargeted reads first, so it wins.
[[ -f "$FX/gates-$n-after" && -f "$STATE/target-$n" ]] && cat "$FX/gates-$n-after"
if [[ -f "$STATE/target-$n" ]]; then
  grep -v '^CR_TARGET_BRANCH=' "$FX/gates-$n"
  echo "CR_TARGET_BRANCH=$(cat "$STATE/target-$n")"
else
  cat "$FX/gates-$n"
fi
exit 0
EOF

cat > "$scripts/merge.sh" <<'EOF'
#!/usr/bin/env bash
echo "merge.sh $*" >> "$CALL_LOG"
n=$2
if [[ -f "$FX/fail-merge-$n" ]]; then
  echo "MERGE_ERROR=$(cat "$FX/fail-merge-$n")" >&2
  exit 70
fi
printf 'MERGED=ok\nCR_URL=https://forge.example/cr/%s\nMERGE_SHA=landed-%s\nTARGET_BRANCH=main\nCLEANUP=ok\n' "$n" "$n"
EOF

cat > "$scripts/announce.sh" <<'EOF'
#!/usr/bin/env bash
echo "announce.sh $1 $2" >> "$CALL_LOG"
EOF

# --- stub forge CLIs ----------------------------------------------------------

cat > "$bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "gh $*" >> "$CALL_LOG"
case "${1:-} ${2:-}" in
  "stack --version") [[ -f "$FX/has-gh-stack" ]] || exit 1; echo "gh-stack 0.4.0" ;;
  "stack merge")
    # Land every PR's head onto main as one squash commit, and drop the branches.
    tip=$(git --git-dir="$BARE" rev-parse refs/heads/c)
    tree=$(git --git-dir="$BARE" rev-parse "$tip^{tree}")
    # The bare origin has no identity of its own, and a runner has no global one.
    landed=$(git --git-dir="$BARE" -c user.name=forge -c user.email=forge@example.com \
      commit-tree "$tree" -p refs/heads/main -m squashed)
    git --git-dir="$BARE" update-ref refs/heads/main "$landed"
    touch "$STATE/merged" ;;
  "pr edit") echo "$5" > "$STATE/target-$3" ;;
  "pr view")
    n=$3
    st=OPEN
    [[ -f "$STATE/merged" && ! -f "$FX/queued" ]] && st=MERGED
    jq -n --arg n "$n" --arg st "$st" --arg sha "$(cat "$FX/head-$n")" --arg br "$(cat "$FX/branch-$n")" \
      '{url: ("https://github.com/acme/widget/pull/" + $n), title: ("PR " + $n), state: $st,
        mergedAt: "2026-12-03T10:00:00Z", mergeCommit: {oid: ("merged-" + $n)},
        headRefOid: $sha, headRefName: $br}' ;;
  "api -X")
    ref=${4##*/git/refs/heads/}
    git --git-dir="$BARE" update-ref -d "refs/heads/$ref" ;;
  api\ repos/*)
    case "$2" in
      */rules/branches/*) cat "$FX/rules" 2>/dev/null || echo '[]' ;;
      *) echo '{"message":"Not Found"}' >&2; exit 1 ;;
    esac ;;
  *) echo "stub gh: unhandled: $*" >&2; exit 1 ;;
esac
EOF

cat > "$bin/glab" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "glab $*" >> "$CALL_LOG"
case "${1:-} ${2:-}" in
  "mr update") echo "$5" > "$STATE/target-$3" ;;
  *) echo "stub glab: unhandled: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$scripts"/*.sh "$bin/gh" "$bin/glab"
export PATH="$bin:$PATH"

# --- the stack ----------------------------------------------------------------

# setup <forge host> — a bare origin with main <- a <- b <- c, cloned, c checked out.
setup() {
  local host=$1
  rm -rf "$work/origin" "$work/repo" "${state:?}"/*
  export BARE="$work/origin/$host/acme/widget.git"
  mkdir -p "$(dirname "$BARE")"
  git init --quiet --bare -b main "$BARE"
  repo="$work/repo"
  git init --quiet -b main "$repo"
  git -C "$repo" config user.email t@example.com
  git -C "$repo" config user.name T
  git -C "$repo" config commit.gpgsign false
  printf 'seed\n' > "$repo/README.md"
  printf 'one\ntwo\nthree\n' > "$repo/shared.txt"
  git -C "$repo" add -A
  git -C "$repo" commit --quiet -m seed
  git -C "$repo" remote add origin "$BARE"
  git -C "$repo" push --quiet -u origin main
  git -C "$repo" remote set-head origin main
  local b prev=main
  for b in a b c; do
    git -C "$repo" checkout --quiet -b "$b" "$prev"
    printf '%s\n' "$b" > "$repo/$b.txt"
    git -C "$repo" add -A
    git -C "$repo" commit --quiet -m "$b"
    git -C "$repo" push --quiet origin "$b"
    prev=$b
  done
  sha1=$(git -C "$repo" rev-parse a); sha2=$(git -C "$repo" rev-parse b); sha3=$(git -C "$repo" rev-parse c)
  printf '%s' "$sha1" > "$fx/head-1"; printf '%s' "$sha2" > "$fx/head-2"; printf '%s' "$sha3" > "$fx/head-3"
  printf a > "$fx/branch-1"; printf b > "$fx/branch-2"; printf c > "$fx/branch-3"
}

# show <forge> [extra lines] — what stack.sh show prints for the three CRs.
show() {
  local m='#'
  [[ "$1" == gitlab ]] && m='!'
  {
    printf 'FORGE=%s\nBRANCH=c\nDEFAULT_BRANCH=main\nVIEWER=me\n' "$1"
    printf 'STACK_CR=0 %s1 a main ready passed approved now me - Add a\n' "$m"
    printf 'STACK_CR=1 %s2 b a ready passed approved waits me - Add b\n' "$m"
    printf 'STACK_CR=2 %s3 c b ready passed approved waits me - Add c\n' "$m"
    printf 'STACK_ORDER=%s1,%s2,%s3\n' "$m" "$m" "$m"
    [[ $# -lt 2 ]] || printf '%s\n' "${@:2}"
  } > "$fx/show"
}

# gates <n> <sha> <blocking> [method] [squash] [target] — merge-gates.sh's block.
gates() {
  local blocking=$3
  {
    printf 'CR_NUMBER=%s\nCR_HEAD_SHA=%s\nCR_SOURCE_BRANCH=%s\n' "$1" "$2" "$(cat "$fx/branch-$1")"
    printf 'CR_TARGET_BRANCH=%s\n' "${6:-main}"
    printf 'GATE_DRAFT=clear\nGATE_MERGEABLE=ok\n'
    if [[ "$blocking" == pipeline ]]; then
      printf 'GATE_PIPELINE=running\nGATE_BLOCKING=pipeline\n'
      return
    fi
    printf 'GATE_PIPELINE=success\nGATE_APPROVALS=met\nGATE_REVIEWS=reviewed\n'
    if [[ "$blocking" == threads ]]; then
      printf 'GATE_THREADS=open\nTHREADS=[{"path":"a.txt","line":1,"author":"ana","body":"nit"}]\n'
    else
      printf 'GATE_THREADS=resolved\nTHREADS=[]\n'
    fi
    printf 'MERGE_METHOD=%s\nMERGE_SQUASH=%s\nMERGE_METHOD_SETTING=\n' "${4:-merge}" "${5:-0}"
    printf 'GATE_BLOCKING=%s\n' "$blocking"
  } > "$fx/gates-$1"
}

all_green() {
  gates 1 "$sha1" "" "$@"
  gates 2 "$sha2" "" "${1:-merge}" "${2:-0}" a
  gates 3 "$sha3" "" "${1:-merge}" "${2:-0}" b
}

plan() { out=""; status=0; out="$(bash "$scripts/merge-stack.sh" plan --repo "$repo" 2>&1)" || status=$?; }
land() { : > "$CALL_LOG"; out=""; status=0; out="$(bash "$scripts/merge-stack.sh" land "$@" --repo "$repo" 2>&1)" || status=$?; }
reset_fx() { rm -f "$fx"/fail-gates-* "$fx"/has-gh-stack "$fx"/rules "$fx"/queued "$fx"/fail-merge-* "$fx"/gates-*-after "$fx"/link-confirm; }

# --- plan: GitHub ---------------------------------------------------------------

setup github.com
reset_fx; show github; all_green
plan
[[ "$status" == 0 ]] || fail "plan exited $status: $out"
expect STACK_SIZE 3 "three CRs"
expect STACK_CURRENT '#3' "c is checked out"
expect STACK_MERGE offer "all green"
expect STACK_MERGE_PATH sequential "merge commits, no gh-stack"
expect STACK_MERGE_REFS '#1,#2,#3' "the whole stack"
expect STACK_REMAINING "" "nothing left"
expect MERGE_METHOD_LABEL "a merge commit for each CR" "stack label"
expect STACK_LAND_ARGS "--path sequential --crs 1:$sha1,2:$sha2,3:$sha3 --method merge --squash 0" "land args"
grep -q "^STACK_GATES=#2 clear ok success met reviewed resolved$" <<<"$out" || fail "gate row for #2"$'\n'"$out"
ok "github: a green stack of merge-commit PRs lands one at a time"

# Each merge checks out main, so a CR above the bottom needs its own local
# branch for its gate to match once the one below has landed.
git -C "$repo" branch --quiet -D b
plan
expect STACK_MERGE decline "a CR above the bottom has no local branch"
expect STACK_MERGE_REASON local "names the missing branch"
[[ "$(val STACK_BOTTOM_ARGS)" == "--path sequential --crs 1:$sha1"* ]] || fail "the bottom CR can still land alone"$'\n'"$out"
git -C "$repo" branch --quiet b "$sha2"
ok "github: a one-at-a-time land isn't offered past a CR with no local branch"

printf '[{"type":"required_status_checks","parameters":{"strict_required_status_checks_policy":true}}]' > "$fx/rules"
plan
expect STACK_MERGE decline "strict, no gh-stack"
expect STACK_MERGE_REASON no-gh-stack "names the extension"
touch "$fx/has-gh-stack"
show github NATIVE_STACK=unlinked
plan
expect STACK_MERGE offer "strict with gh-stack"
expect STACK_MERGE_PATH atomic "atomic avoids the rebase"
expect STACK_NEEDS_LINK 1 "unlinked stack is linked first"
expect STACK_LAND_ARGS "--path atomic --crs 1:$sha1,2:$sha2,3:$sha3 --method merge --squash 0 --link" "link arg"
ok "github: a base that requires up-to-date PRs takes the atomic merge, or declines without gh-stack"

reset_fx; touch "$fx/has-gh-stack"; show github NATIVE_STACK=linked NATIVE_STACK_NUMBER=7; all_green squash 1
plan
expect STACK_MERGE_PATH atomic "squash on a linked stack"
expect STACK_NEEDS_LINK 0 "already linked"
expect MERGE_METHOD_LABEL "squash each CR into one commit" "squash label"
expect STACK_LAND_ARGS "--path atomic --crs 1:$sha1,2:$sha2,3:$sha3 --method squash --squash 1 --stack-number 7" "stack number"
rm "$fx/has-gh-stack"
show github NATIVE_STACK=no-gh-stack
plan
expect STACK_MERGE decline "squash without gh-stack"
expect STACK_MERGE_REASON no-gh-stack "squash needs atomic"
ok "github: a squash stack lands atomically, and only with gh-stack"

reset_fx; show github; all_green
gates 2 "$sha2" pipeline merge 0 a
plan
expect STACK_MERGE bottom-only "#2 still running"
expect STACK_STOP '#2 pipeline' "names what holds it"
expect STACK_BOTTOM_ARGS "--path sequential --crs 1:$sha1 --next 2 --method merge --squash 0" "the bottom alone"
gates 2 "$sha2" threads merge 0 a
gates 3 "$sha3" pipeline merge 0 b
plan
expect STACK_MERGE offer "threads are the author's call"
expect STACK_MERGE_REFS '#1,#2' "lands up to the blocked CR"
expect STACK_REMAINING '#3' "#3 stays open"
expect STACK_RETARGET '#3' "#3 moves onto main"
expect STACK_STOP '#3 pipeline' "names what holds #3"
grep -q '^STACK_THREADS=#2 \[' <<<"$out" || fail "threads listed for #2"$'\n'"$out"
[[ "$(val STACK_LAND_ARGS)" == *" --next 3" ]] || fail "next CR in land args"$'\n'"$out"
gates 1 "$sha1" pipeline
plan
expect STACK_MERGE blocked "bottom blocks"
expect STACK_STOP '#1 pipeline' "bottom named"
ok "github: the lowest blocked CR caps what lands"

reset_fx; show github; all_green
printf 'FORGE=github\nBRANCH=c\nDEFAULT_BRANCH=main\nVIEWER=me\nSTACK_ORDER=#1\n' > "$fx/show"
plan
expect STACK_SIZE 1 "one CR"
[[ -z "$(val STACK_MERGE)" ]] || fail "no stack verdict for a single CR"$'\n'"$out"
show github
sed -i.bak 's/^STACK_CR=2 #3 c b/STACK_CR=1 #3 c a/' "$fx/show"
plan
expect STACK_MERGE_REASON shape "a branching stack"
ok "github: a single CR is not a stack, and a branching one is declined"

# --- plan: what git says ---------------------------------------------------------

# b rebuilt on an amended a: #2 no longer sits on #1's head.
reset_fx; show github
git -C "$repo" checkout --quiet a
git -C "$repo" commit --quiet --amend -m "a, amended"
sha1=$(git -C "$repo" rev-parse a)
all_green
plan
expect STACK_MERGE decline "untight"
expect STACK_MERGE_REASON untight "names the rebase"
[[ "$(val STACK_MERGE_DETAIL)" == "#2 isn't built on #1's current head"* ]] || fail "detail names the pair"$'\n'"$out"
ok "github: a branch off the head below it is declined"

# main moves on with a change c's edit collides with.
setup github.com
reset_fx; show github
git -C "$repo" checkout --quiet c
printf 'one\nTWO from c\nthree\n' > "$repo/shared.txt"
git -C "$repo" commit --quiet -am "c edits shared"
git -C "$repo" push --quiet origin c
sha3=$(git -C "$repo" rev-parse c)
git -C "$repo" checkout --quiet -b hotfix main
printf 'one\nTWO from main\nthree\n' > "$repo/shared.txt"
git -C "$repo" commit --quiet -am "main edits shared"
git -C "$repo" push --quiet origin hotfix:main
git -C "$repo" fetch --quiet origin
git -C "$repo" checkout --quiet c
all_green
plan
expect STACK_MERGE decline "mid-stack conflict"
expect STACK_MERGE_REASON conflicts "conflict reason"
[[ "$(val STACK_MERGE_DETAIL)" == "#3 conflicts with main"* ]] || fail "detail names #3"$'\n'"$out"
ok "github: a CR that would conflict once the ones below land is declined"

# --- plan: GitLab ------------------------------------------------------------------

setup gitlab.com
reset_fx; show gitlab; all_green ff 0
plan
expect STACK_MERGE offer "fast-forward"
expect STACK_MERGE_PATH sequential "gitlab is always sequential"
expect MERGE_METHOD_LABEL "fast-forward, no merge commits" "ff label"
all_green merge 0
plan
expect STACK_MERGE_PATH sequential "merge commit"
all_green merge 1
plan
expect STACK_MERGE decline "squash"
expect STACK_MERGE_REASON method "squash rewrites"
expect STACK_BOTTOM_ARGS "--path sequential --crs 1:$sha1 --next 2 --method merge --squash 1" "a declined stack still lands its bottom"
all_green rebase_merge 0
plan
expect STACK_MERGE_REASON method "semi-linear rewrites"
[[ "$(val STACK_MERGE_DETAIL)" == *semi-linear* ]] || fail "detail names semi-linear"$'\n'"$out"
ok "gitlab: merge commits and fast-forward land in sequence; squash and semi-linear are declined"

# --- land: sequential --------------------------------------------------------------

setup github.com
reset_fx; show github; all_green
land --path sequential --crs "1:$sha1,2:$sha2,3:$sha3" --method merge --squash 0
[[ "$status" == 0 ]] || fail "land exited $status: $out"
expect STACK_LANDED '#1,#2,#3' "all three"
expect STACK_COMPLETE 1 "complete"
expect MERGE_SHA landed-3 "the last merge"
expect CLEANUP ok "cleanup"
order=$(grep -E '^(gh pr edit|merge.sh)' "$CALL_LOG" | awk '{print $1" "$2" "$3" "$4}')
expected=$'gh pr edit 2\nmerge.sh --cr 1 --sha\ngh pr edit 3\nmerge.sh --cr 2 --sha\nmerge.sh --cr 3 --sha'
[[ "$order" == "$expected" ]] || fail "each next PR is retargeted before the merge below it"$'\n'"$order"
[[ "$(cat "$state/target-2")" == main && "$(cat "$state/target-3")" == main ]] || fail "targets moved to main"
ok "github: a sequential land retargets each next PR onto main before merging the one below"

rm -f "$state"/target-*; all_green
land --path sequential --crs "1:$sha1,2:$sha2" --next 3 --method merge --squash 0
expect STACK_LANDED '#1,#2' "two of three"
expect STACK_COMPLETE 1 "every CR asked for"
[[ "$(cat "$state/target-3")" == main ]] || fail "the CR left open is moved onto main"
ok "github: the CR left open above the last merge is moved onto main"

rm -f "$state"/target-*; all_green
printf 'Pull request is not mergeable' > "$fx/fail-merge-2"
land --path sequential --crs "1:$sha1,2:$sha2,3:$sha3" --method merge --squash 0
[[ "$status" == 70 ]] || fail "a refused merge exits 70, got $status"$'\n'"$out"
expect STACK_LANDED '#1' "#1 landed"
[[ "$(val MERGE_STACK_ERROR)" == "#2: Pull request is not mergeable" ]] || fail "error names #2"$'\n'"$out"
[[ "$(cat "$state/target-3")" == b ]] || fail "#3's target is put back on b"
ok "github: a refused merge reports what landed and puts the next PR's target back"

rm -f "$state"/target-* "$fx"/fail-merge-*; all_green
printf 'GATE_PIPELINE=running\nGATE_BLOCKING=pipeline\n' > "$fx/gates-2-after"
land --path sequential --crs "1:$sha1,2:$sha2,3:$sha3" --method merge --squash 0
[[ "$status" == 0 ]] || fail "a stop exits 0, got $status"$'\n'"$out"
expect STACK_LANDED '#1' "#1 landed"
expect STACK_STOPPED '#2 pipeline' "re-read gate stops #2"
expect STACK_COMPLETE 0 "incomplete"
grep -q 'merge.sh --cr 2' "$CALL_LOG" && fail "#2 must not be merged"
rm -f "$fx"/gates-*-after "$state"/target-*; all_green
gates 2 "0000000000000000000000000000000000000000" "" merge 0 a
land --path sequential --crs "1:$sha1,2:$sha2,3:$sha3" --method merge --squash 0
expect STACK_STOPPED '#2 head-moved' "a new head stops it"
rm -f "$state"/target-*; all_green
printf 'could not reach the forge' > "$fx/fail-gates-2"
land --path sequential --crs "1:$sha1,2:$sha2,3:$sha3" --method merge --squash 0
[[ "$status" == 70 ]] || fail "a failed gate read after a merge exits 70, got $status"$'\n'"$out"
expect STACK_LANDED '#1' "what landed before the failed read"
[[ "$(val MERGE_STACK_ERROR)" == "could not reach the forge" ]] || fail "the read's error"$'\n'"$out"
rm -f "$fx"/fail-gates-*
ok "github: a gate re-read before each merge stops the land, landing nothing past it"

setup gitlab.com
reset_fx; show gitlab; all_green ff 0
land --path sequential --crs "1:$sha1,2:$sha2,3:$sha3" --method ff --squash 0
expect STACK_LANDED '!1,!2,!3' "gitlab refs"
grep -q '^glab mr update 2 --target-branch main$' "$CALL_LOG" || fail "glab retarget"$'\n'"$(cat "$CALL_LOG")"
ok "gitlab: a sequential land retargets through glab"

# --- land: atomic ------------------------------------------------------------------

setup github.com
reset_fx; touch "$fx/has-gh-stack"; show github; all_green squash 1
land --path atomic --crs "1:$sha1,2:$sha2,3:$sha3" --method squash --squash 1 --stack-number 7
[[ "$status" == 0 ]] || fail "atomic land exited $status: $out"
grep -q '^gh stack merge 7 --yes --squash$' "$CALL_LOG" || fail "the stack merge call"$'\n'"$(cat "$CALL_LOG")"
expect STACK_LANDED '#1,#2,#3' "all three"
expect MERGE_SHA merged-3 "the top PR's merge"
expect CLEANUP ok "cleanup"
[[ "$(grep -c '^announce.sh cr.merged' "$CALL_LOG")" == 3 ]] || fail "one cr.merged per PR"$'\n'"$(cat "$CALL_LOG")"
git --git-dir="$BARE" show-ref --verify --quiet refs/heads/b && fail "remote branches deleted"
[[ "$(git -C "$repo" rev-parse --abbrev-ref HEAD)" == main ]] || fail "checkout on main"
git -C "$repo" show-ref --verify --quiet refs/heads/c && fail "local branches deleted"
ok "github: an atomic land merges the stack once, announces each PR, and cleans up"

setup github.com
reset_fx; touch "$fx/has-gh-stack"; all_green squash 1
land --path atomic --crs "1:$sha1,2:0000000000000000000000000000000000000000,3:$sha3" --method squash --squash 1 --stack-number 7
[[ "$status" == 1 ]] || fail "a moved head exits 1, got $status"$'\n'"$out"
grep -q 'gh stack merge' "$CALL_LOG" && fail "nothing merges past a moved head"
touch "$fx/queued"
land --path atomic --crs "1:$sha1,2:$sha2,3:$sha3" --method squash --squash 1 --stack-number 7
expect STACK_QUEUED 1 "merge queue"
expect STACK_COMPLETE 0 "not landed yet"
ok "github: an atomic land checks every head first, and reports a queued stack"

setup github.com
reset_fx; touch "$fx/has-gh-stack"; all_green
printf 'CONFIRM_OTHERS=#2:ana\n' > "$fx/link-confirm"
land --path atomic --crs "1:$sha1,2:$sha2,3:$sha3" --method merge --squash 0 --link
[[ "$status" == 66 ]] || fail "linking someone else's PR asks, got $status"$'\n'"$out"
expect CONFIRM_OTHERS '#2:ana' "names the PR"
land --path atomic --crs "1:$sha1,2:$sha2,3:$sha3" --method merge --squash 0 --link --allow-others
[[ "$status" == 0 ]] || fail "linked land exited $status"$'\n'"$out"
grep -q '^gh stack merge 9 --yes --merge$' "$CALL_LOG" || fail "merges the newly linked stack"$'\n'"$(cat "$CALL_LOG")"
ok "github: an unlinked stack is linked first, asking over someone else's PR"

out=""; status=0; out="$(bash "$scripts/merge-stack.sh" land --path atomic --crs "1:$sha1" --method merge --squash 0 2>&1)" || status=$?
[[ "$status" == 64 ]] || fail "atomic without a stack number is a usage error"
ok "usage errors exit 64"
