#!/usr/bin/env bash
# Guards the prose that decides whether a user has seen a draft before the
# question that publishes it (CONFIRM-18, ISSUES-15).
#
# A chat approval question can open as a dialog that covers everything the turn
# printed before it, and an agent that sends the question in the same batch of
# tool calls as the Write that saves the draft has asked before the draft was
# shown at all. An issue was filed that way, off a "Yes (write)" its author
# answered without ever seeing the body. Nothing reads this prose at run time,
# so this suite is what keeps each site that asks such a question pointing at
# the one guide that says how, and keeps /anchor:issue's draft going to a review
# before any question about writing it.
#
# The patterns below are literal text to find, never expanded here.
# shellcheck disable=SC2016
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$here/.."
guide=guides/asking-for-approval.md

fail() { echo "FAIL: $*" >&2; exit 1; }
ok()   { echo "ok - $*"; }

# --- the guide states each rule ---------------------------------------------
[[ -f "$root/$guide" ]] || fail "$guide is missing"
grep -q 'preview' "$root/$guide" \
  || fail "$guide does not put the draft in the publishing option's preview"
grep -qi 'alone' "$root/$guide" \
  || fail "$guide does not say the question is sent alone"
grep -q 'same batch' "$root/$guide" \
  || fail "$guide does not forbid batching the question with the draft's Write"
grep -qi 'review tool' "$root/$guide" \
  || fail "$guide does not put the review tool ahead of a chat question"
ok "$guide states the preview, the question alone, and review first"

# --- every site that asks to publish a draft in chat cites the guide --------
# The sites known to ask: the fallback ladder's rung 2 (which commit,
# prepare-review, release, and issue all take), resolve-feedback's single
# reply, and commit's message-only amend.
sites=(
  guides/review-fallback.md
  skills/issue/SKILL.md
  skills/prepare-review/SKILL.md
  skills/commit/SKILL.md
  skills/resolve-feedback/SKILL.md
)
for rel in "${sites[@]}"; do
  grep -q "${guide##*/}" "$root/$rel" || fail "$rel asks to publish a draft but doesn't cite $guide"
done

# And any file that asks the ladder's `Unreviewed` question, which publishes a
# draft nothing graded, cites it too: a new site joins without editing the list.
while IFS= read -r rel; do
  grep -q "${guide##*/}" "$root/$rel" || fail "$rel asks the Unreviewed question but doesn't cite $guide"
done < <(cd "$root" && grep -rl 'header `Unreviewed`' skills guides)
ok "every site that asks to publish a draft in chat cites the guide"

# --- /anchor:issue reviews the draft before asking about writing it ---------
issue="$root/skills/issue/SKILL.md"
step6=$(awk '/^## Step 6/{on=1} on' "$issue")
[[ -n "$step6" ]] || fail "skills/issue/SKILL.md has no Step 6"
if grep -n 'Yes (write)\|header `Disposition`' <<<"$step6"; then
  fail "issue's Step 6 still asks a chat disposition ahead of the review"
fi
first_launch=$(grep -n 'review-diff.sh' <<<"$step6" | head -1 | cut -d: -f1 || true)
first_ask=$(grep -n 'AskUserQuestion' <<<"$step6" | head -1 | cut -d: -f1 || true)
[[ -n "$first_launch" ]] || fail "issue's Step 6 never launches the review"
[[ -z "$first_ask" || "$first_launch" -lt "$first_ask" ]] \
  || fail "issue's Step 6 asks (line $first_ask) before it launches the review (line $first_launch)"
ok "issue's Step 6 opens the review before any question"

# --- /anchor:issue never invents acceptance criteria ------------------------
grep -q '^- \*\*Acceptance\*\*.*never' "$issue" \
  || fail "issue's Step 2 doesn't say acceptance criteria are never drafted unasked"
ok "issue's Step 2 asks for acceptance criteria rather than writing them"

echo "PASS"
