#!/usr/bin/env bash
# The deterministic half of one round of /anchor:review: where the review's
# edits are made, what each finding changed, the notes revdiff shows, and what
# the reviewer's notes said when the review closed. The skill decides what each
# finding is and how to fix it; this script keeps the record of it.
#
# A round is a directory of state (ROUND_DIR) and a tree the edits land in
# (ROUND_ROOT). On the user's own CR the tree is their checkout, which has to be
# on the CR head with nothing uncommitted, so a round's edits are the only
# changes in it. On someone else's CR it is a worktree at the CR head in a temp
# directory, so the user's checkout is never touched.
#
# Each finding the skill applies is recorded as its own patch, taken as the
# difference between two snapshots of the tree. A snapshot is a tree object
# written through a private index, so recording never stages anything. The
# patches are what let one finding be reverted after the others have landed, and
# what turns a single-hunk fix on someone else's CR into a suggestion.
#
# A round is reviewed in up to two passes, each seeded on its own. The read
# pass diffs from the merge base before anything is drafted, so the reviewer
# reads the change as written and leaves notes of their own while the quality
# agents examine it. The items pass diffs from the CR head, so the reviewer sees
# only the round's drafts and decides each item without the CR's own change
# around it. Each pass gets its own table and notes; `finish` reads every pass's
# answers. The change as it will land, with the kept fixes in it, is shown once,
# by the commit review after the last round (REVIEW-24), never by a round: from
# the second round on it is mostly fixes an earlier round's commit approved.
#
# On someone else's CR (a worktree round) nothing the round drafts will ship:
# a kept fix posts as a suggestion the author may or may not take. Its items
# pass is the same diff from the CR head, so the reviewer sees the suggested
# fixes and nothing else, each with its 💡 note saying why, and never the CR's
# own change again.
#
# Rounds are counted. The first `start` writes a ledger (ROUND_LEDGER) holding
# the size of the CR's own diff; each later `start` given that ledger is the next
# round, and each `finish` appends what its round did: the items by status, what
# the reviewer's notes said and how much they wrote, and how many lines the round
# changed, as a percent of the CR's diff. Re-review loops that keep finding things
# to polish show up as a percent that stops falling, and `sizes` draws the same
# numbers as bars, each round's over the CR's. `finish` also adds each item
# the reviewer dropped to the ledger's `rejected` list, which later rounds treat
# as settled (ROUND_REJECTED counts it). The ledger lives in the temp dir for as
# long as the session carries its path; nothing else reads it.
#
# A round offered after one is committed looks only at that round's commit:
# `start --next-round` takes its base from the head the ledger's last round
# reviewed, so the range is the commit(s) made on top of it (ROUND_BASE..ROUND_HEAD).
#
# A first round's `start` also says whether its head has been put up for review
# in this repo before (ROUND_FIRST_REQUEST), from a list of heads kept in the git
# common directory. The first time, the skill runs the quality agents without
# asking; after that, the agents are a question again.
#
# Usage:
#   review-round.sh start   --base <sha> --head <sha> (--worktree | --in-place) [--ledger <file>] [--repo <path>]
#   review-round.sh start   --next-round --ledger <file> --head <sha> (--worktree | --in-place) [--repo <path>]
#   review-round.sh record  --dir <round> --id <n>
#   review-round.sh revert  --dir <round> --id <n>
#   review-round.sh seed    --dir <round> --pass <read|items> --items <items.json> [--title <heading, e.g. Review of <CR ref>: <CR title>>] [--cr-url <url>]
#                           [--answers <answers.json>]
#                           (--pass read takes no --items, and lists the CR's open review threads given --threads <OPEN_FEEDBACK_PATH>)
#   review-round.sh read    --dir <round> --returned <notes.returned.json>
#   review-round.sh tally   --dir <round> --returned <notes.returned.json>
#   review-round.sh suggest --dir <round> --id <n> --forge <github|gitlab>
#   review-round.sh files   --dir <round>
#   review-round.sh finish  --dir <round>
#   review-round.sh trend   --ledger <file>
#   review-round.sh sizes   --ledger <file>
#   review-round.sh progress --ledger <file> [--dir <round>]
#
# The items file `seed` reads, written by the skill:
#   {"items": [{"id": 1, "slug": "<kebab-case>", "severity": "critical|suggestion",
#               "status": "applied|proposed|issue|leave", "from": "you" (an item from a read-pass note),
#               "finding": "<one line for the table>",
#               "reason": "<the note: why, and for a proposal what it would touch>",
#               "sites": [{"file": "<path>", "line": <n>, "side": "new|old"},
#                         {"file": "<path>"}]}]}
# A site's line is the first line of the edit (applied) or the line the change
# would go on (proposed), numbered in the tree as it now stands; an old-side line
# is numbered in the pass's base (the CR head, or the merge base). A site with no
# line is a note on the whole file. A line in a file the pass doesn't change goes
# in the table instead.
#
# The answers file `seed --answers` reads, written by the skill, answers the
# questions the last pass's notes asked (REVIEW-40), in the order `read` listed
# them:
#   {"answers": [{"question": "<the note, verbatim>", "answer": "<the answer, and
#                 what it changed>", "file": "<path>", "line": <n>}]}
# `file` and `line` say where the question was asked, and are left out for one
# asked in the table. The answers go in the table under the item rows, each
# quoted, so a reviewer reads them before anything else in the pass.
#
# Output is KEY=value lines on stdout. A failure prints ROUND_ERROR=<message>
# and exits non-zero rather than leaving a half-written round.

set -euo pipefail

# shellcheck source=lib/resolve-context.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/resolve-context.sh"
# shellcheck source=lib/tmpfile.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/tmpfile.sh"
# shellcheck source=lib/item-review.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/item-review.sh"
# shellcheck source=lib/forge-url.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/forge-url.sh"
# shellcheck source=lib/size-stack.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/size-stack.sh"
# shellcheck source=lib/callout.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/callout.sh"
# shellcheck source=lib/hints.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/hints.sh"
# shellcheck source=lib/verdict.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/verdict.sh"

TABLE="(context).md"

die() { echo "ROUND_ERROR=$*"; exit 65; }

cmd="${1:-}"
[[ -n "$cmd" ]] || { echo "usage: review-round.sh <start|record|revert|seed|read|tally|suggest|files|finish|trend|sizes> ..." >&2; exit 64; }
shift

CTX_REPO=""
dir="" base="" head="" place="" next="" id="" items="" returned="" forge="" title="" ledger="" cr_url="" pass="" threads="" answers="" dry=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo)      CTX_REPO="${2:?--repo needs a path}"; shift 2 ;;
    --dir)       dir="${2:?--dir needs a path}"; shift 2 ;;
    --base)      base="${2:?--base needs a sha}"; shift 2 ;;
    --head)      head="${2:?--head needs a sha}"; shift 2 ;;
    --worktree)  place=worktree; shift ;;
    --in-place)  place=in-place; shift ;;
    --next-round) next=1; shift ;;
    --id)        id="${2:?--id needs a number}"; shift 2 ;;
    --items)     items="${2:?--items needs a file}"; shift 2 ;;
    --returned)  returned="${2:?--returned needs a file}"; shift 2 ;;
    --forge)     forge="${2:?--forge needs github or gitlab}"; shift 2 ;;
    --title)     title="${2:?--title needs text}"; shift 2 ;;
    --cr-url)    cr_url="${2:?--cr-url needs a URL}"; shift 2 ;;
    --ledger)    ledger="${2:?--ledger needs a file}"; shift 2 ;;
    --pass)      pass="${2:?--pass needs read or items}"; shift 2 ;;
    --threads)   threads="${2:?--threads needs a file}"; shift 2 ;;
    --answers)   answers="${2:?--answers needs a file}"; shift 2 ;;
    --dry)       dry=1; shift ;;
    *) echo "review-round.sh: unknown argument: $1" >&2; exit 64 ;;
  esac
done

state() { jq -r --arg k "$1" '.[$k]' "$dir/round.json"; }
set_state() {
  jq --arg k "$1" --arg v "$2" '.[$k] = $v' "$dir/round.json" > "$dir/round.json.tmp"
  mv "$dir/round.json.tmp" "$dir/round.json"
}

snapshot() { anchor_items_snapshot "$root" "$TABLE"; }

# Each pass's answers are their own record: `finish` reads the read pass for the
# notes the reviewer wrote unprompted, and the items pass for the round's
# decisions. Seeding the next pass, or
# finishing, files the last pass's items and answers under its name.
stash_pass() {
  local last
  last=$(jq -r '.pass // empty' "$dir/round.json")
  [[ -n "$last" && -f "$dir/read.json" ]] || return 0
  mv "$dir/read.json" "$dir/read.$last.json"
  mv "$dir/items.json" "$dir/items.$last.json"
}

need_dir() {
  [[ -n "$dir" && -f "$dir/round.json" ]] || { echo "review-round.sh: --dir must name a round that start created" >&2; exit 64; }
  root=$(state root)
}

# Where a line of the round's tree sits in the CR head, or `null` for a line a
# round edit wrote.
map_line() { anchor_items_follow_line "$root" "$(state lastTree)" "$(state head)" "$1" "$2" null; }

# Item <id>'s recorded change alone on top of the CR head, as a diff with
# <context> lines of context, so its lines are numbered as the CR's reader sees
# them rather than after the round's other edits. Returns 1 where it doesn't
# apply to the head on its own (it depends on another item's edit).
item_on_head() {
  local idx head_sha rc=0
  idx=$(anchor_tmpfile anchor-round-item idx)
  head_sha=$(state head)
  GIT_INDEX_FILE="$idx" git -C "$root" read-tree "$head_sha"
  if GIT_INDEX_FILE="$idx" git -C "$root" apply --cached "$dir/items/$1.patch" 2>/dev/null; then
    GIT_INDEX_FILE="$idx" git -C "$root" -c core.quotePath=false diff --cached -U"$2" --no-color --no-renames "$head_sha"
  else
    rc=1
  fi
  rm -f "$idx"
  return "$rc"
}

# The ledger's rounds as a markdown table, one row per round.
trend_table() {
  jq -r '
    "| Round | Items | Your notes | Lines changed | % of the CR |",
    "|---|---|---|---|---|",
    (.rounds[] | "| \(.n) | \(.items.applied) applied, \(.items.proposed) proposed | "
      + (if .notes == null then "not read" else
          "\(.notes.kept) kept, \(.notes.changed) changed, \(.notes.dropped) dropped, \(.notes.added) new (\(.notes.lines) lines)" end)
      + " | +\(.edits.added) −\(.edits.removed) in \(.edits.files) files | \(.percent)% |")' "$1"
}

# Where the review stands, drawn as a clipboard (REVIEW-18, 24): a checked row
# per finished round, then either the round in progress (given its --dir), a row
# for the rounds that may follow, and the sign-off still to come, or, with no
# round in progress, the sign-off; a > in the left margin points at the step at
# hand. It is drawn here, not by
# the skill, because its edges line up only when every row is padded to the
# longest one. Every character in it is one column wide, so jq's codepoint
# length is the width.
progress_clipboard() {
  jq -r --arg current "$2" '
    def fill(c; n): reduce range(0; ([n, 0] | max)) as $_ (""; . + c);
    def plural(n; w): "\(n) \(w)\(if n == 1 then "" else "es" end)";
    ([.rounds[] | "  [x]  Round \(.n) · \(plural(.items.applied; "fix")) · +\(.edits.added) −\(.edits.removed)"]
      + (if $current == "" then ["> [ ]  Sign-off"]
         else ["> [ ]  Round \($current)", "       …", "  [ ]  Sign-off"] end)) as $rows
    | ([$rows[] | length + 4] + [28] | max) as $w
    | (($w - 12) / 2 | floor) as $k | ($w - 12 - $k) as $k2
    | fill(" "; $k + 1) + "╭──────────╮",
      "┌" + fill("─"; $k) + "┤ ▄▄▄▄▄▄▄▄ ├" + fill("─"; $k2) + "┐",
      "│" + fill(" "; $k) + "╰──────────╯" + fill(" "; $k2) + "│",
      ($rows[] | "│" + fill(" "; $w) + "│", "│ " + . + fill(" "; $w - 1 - length) + "│"),
      "│" + fill(" "; $w) + "│",
      "└" + fill("─"; $w) + "┘"' "$1"
}

# Each finished round, newest first, then the CR as the first round found it, as
# size-stack rows.
size_rows() {
  jq -r '(.rounds | reverse[] | "round \(.n)\t\(.edits.files)\t\(.edits.added)\t\(.edits.removed)"),
    "original change\t\(.cr.files)\t\(.cr.added)\t\(.cr.removed)"' "$1"
}

case "$cmd" in

sizes)
  [[ -n "$ledger" && -f "$ledger" ]] || { echo "review-round.sh sizes needs the --ledger start printed" >&2; exit 64; }
  size_rows "$ledger" | anchor_size_stack
  ;;

trend)
  [[ -n "$ledger" && -f "$ledger" ]] || { echo "review-round.sh trend needs the --ledger start printed" >&2; exit 64; }
  trend_table "$ledger"
  ;;

progress)
  [[ -n "$ledger" && -f "$ledger" ]] || { echo "review-round.sh progress needs the --ledger start printed" >&2; exit 64; }
  current=""
  if [[ -n "$dir" ]]; then need_dir; current=$(state n); fi
  progress_clipboard "$ledger" "$current"
  ;;

start)
  [[ -z "$next" || ( -z "$base" && -n "$ledger" ) ]] \
    || { echo "review-round.sh start --next-round takes the --ledger of the rounds before it, in place of --base" >&2; exit 64; }
  [[ ( -n "$base" || -n "$next" ) && -n "$head" && -n "$place" ]] \
    || { echo "review-round.sh start needs --base (or --next-round), --head, and --worktree or --in-place" >&2; exit 64; }
  ctx_resolve_repo
  repo=$(git rev-parse --show-toplevel)
  git rev-parse --verify --quiet "$head^{commit}" >/dev/null || die "the CR head $head is not in this checkout; run review-cr.sh first"
  if [[ -n "$next" ]]; then
    [[ -f "$ledger" ]] || die "no ledger at $ledger; a next round continues the ledger its first round's start printed"
    read -r last_n base < <(jq -r '.rounds[-1] // {} | "\(.n // "") \(.head // "")"' "$ledger")
    [[ -n "${base:-}" ]] || die "the ledger at $ledger has no finished round with a head; finish a round before starting the next"
    [[ "$base" != "$(git rev-parse "$head")" ]] \
      || die "nothing is committed on top of round $last_n's head ${base:0:7}; commit the round before starting the next"
    git merge-base --is-ancestor "$base" "$head" 2>/dev/null \
      || die "round $last_n's head ${base:0:7} is not an ancestor of $head; the branch was rewritten, so start over from review-cr.sh"
  fi
  diff_base=$(git merge-base "$base" "$head") || die "no merge base between $base and $head"
  if [[ "$place" == worktree ]]; then
    root="$(anchor_edit_tmpdir anchor-review-tree)/tree"
    git worktree add --quiet --detach "$root" "$head" >/dev/null 2>&1 \
      || die "could not add a worktree at $head"
  else
    root="$repo"
    [[ "$(git rev-parse HEAD)" == "$(git rev-parse "$head")" ]] \
      || die "this checkout is at $(git rev-parse --short HEAD), not the CR head $(git rev-parse --short "$head"); switch to the CR's branch and pull first"
    git diff --quiet HEAD -- || die "this checkout has uncommitted changes; commit or stash them first, so a round's edits are the only changes in it"
    [[ ! -e "$root/$TABLE" ]] || die "$TABLE already exists in $root; a previous round didn't finish (review-round.sh finish)"
    # Ask what git status asks. ls-files --directory reports a directory whose
    # every file is ignored as untracked; status doesn't, and still collapses a
    # wholly untracked directory into one entry. -z keeps paths unquoted.
    untracked=$(git -C "$root" status --porcelain -z --untracked-files=normal \
      | tr '\0' '\n' | sed -n 's/^?? //p' | paste -sd, - | sed 's/,/, /g')
    [[ -z "$untracked" ]] || die "this checkout has untracked files ($untracked); commit, stash, or remove them first, so a round's edits are the only changes in it"
  fi
  if [[ -z "$ledger" ]]; then
    ledger=$(anchor_tmpfile anchor-review-ledger json)
    IFS=$'\t' read -r _ cr_files cr_added cr_removed \
      < <(git diff --numstat --no-renames "$diff_base" "$head" | anchor_size_row cr)
    jq -n --argjson f "$cr_files" --argjson a "$cr_added" --argjson d "$cr_removed" \
      '{cr:{files:$f, added:$a, removed:$d}, rounds:[]}' > "$ledger"
  fi
  [[ -f "$ledger" ]] || die "no ledger at $ledger; start the first round without --ledger"
  round_n=$(( $(jq '.rounds | length' "$ledger") + 1 ))
  dir=$(anchor_tmpdir anchor-review-round)
  t0=$(snapshot)
  jq -n --arg repo "$repo" --arg root "$root" --arg place "$place" \
    --arg base "$diff_base" --arg head "$(git rev-parse "$head")" --arg t "$t0" \
    --arg ledger "$ledger" --arg n "$round_n" \
    '{repo:$repo, root:$root, place:$place, diffBase:$base, head:$head, startTree:$t, lastTree:$t,
      ledger:$ledger, n:$n}' \
    > "$dir/round.json"
  mkdir -p "$dir/items"
  echo "ROUND_DIR=$dir"
  echo "ROUND_ROOT=$root"
  echo "ROUND_BASE=$diff_base"
  echo "ROUND_HEAD=$(git rev-parse "$head")"
  echo "ROUND_N=$round_n"
  echo "ROUND_LEDGER=$ledger"
  echo "ROUND_REJECTED=$(jq '.rejected // [] | length' "$ledger")"
  if [[ "$round_n" -gt 1 ]]; then
    echo "ROUND_PREVIOUS=$(jq -r '[.rounds[] | "\(.percent)%"] | join(", ")' "$ledger")"
  fi
  # A first round asks whether this head has been put up for review here before.
  # The first time, the quality agents run without the question (REVIEW-38a).
  # The record is local and holds every head a review started on, whatever the
  # review went on to record, so a review the user stopped still counts.
  if [[ -z "$next" ]]; then
    requests="$(cd "$(git rev-parse --git-common-dir)" && pwd)/anchor/review-requests"
    head_sha=$(git rev-parse "$head")
    if [[ -f "$requests" ]] && grep -qxF "$head_sha" "$requests"; then
      echo "ROUND_FIRST_REQUEST=0"
    else
      mkdir -p "${requests%/*}"
      echo "$head_sha" >> "$requests"
      echo "ROUND_FIRST_REQUEST=1"
    fi
  fi
  ;;

record)
  need_dir
  [[ -n "$id" ]] || { echo "review-round.sh record needs --id" >&2; exit 64; }
  [[ ! -s "$dir/items/$id.patch" ]] || die "item $id is already recorded; revert it before recording it again"
  prev=$(state lastTree)
  now=$(snapshot)
  [[ "$prev" != "$now" ]] || die "item $id changed nothing since the last record"
  git -C "$root" diff --binary --no-renames "$prev" "$now" > "$dir/items/$id.patch"
  set_state lastTree "$now"
  echo "ITEM=$id"
  git -C "$root" -c core.quotePath=false diff --name-only --no-renames "$prev" "$now" | sed 's/^/ITEM_FILE=/'
  ;;

revert)
  need_dir
  [[ -n "$id" ]] || { echo "review-round.sh revert needs --id" >&2; exit 64; }
  [[ -s "$dir/items/$id.patch" ]] || die "item $id has no recorded change to revert"
  git -C "$root" apply -R "$dir/items/$id.patch" 2>"$dir/revert.err" \
    || die "item $id no longer reverts cleanly: $(head -1 "$dir/revert.err"); a later item edited the same lines"
  rm -f "$dir/items/$id.patch"
  set_state lastTree "$(snapshot)"
  echo "REVERTED=$id"
  ;;

seed)
  need_dir
  case "$pass" in
    read)  from=$(state diffBase) ;;
    items) from=$(state head) ;;
    *) echo "review-round.sh seed needs --pass read or items" >&2; exit 64 ;;
  esac
  if [[ "$pass" == read && -z "$items" ]]; then
    items="$dir/read-items.json"
    echo '{"items":[]}' > "$items"
  fi
  [[ -n "$items" && -r "$items" ]] || { echo "review-round.sh seed needs a readable --items file" >&2; exit 64; }
  [[ -z "$threads" || -r "$threads" ]] || { echo "review-round.sh seed: --threads file not readable: $threads" >&2; exit 64; }
  [[ -z "$answers" || -r "$answers" ]] || { echo "review-round.sh seed: --answers file not readable: $answers" >&2; exit 64; }
  if [[ -n "$answers" ]] && ! jq -e '.answers | type == "array" and all(.[]; (.question | type == "string") and (.answer | type == "string"))' "$answers" >/dev/null 2>&1; then
    die "--answers needs {\"answers\": [{\"question\", \"answer\"}]}: $answers"
  fi
  now=$(snapshot)
  [[ "$now" == "$(state lastTree)" ]] || die "the tree changed since the last record; record or revert that change before seeding the notes"
  [[ "$pass" != read || "$now" == "$(state startTree)" ]] \
    || die "the read pass shows the change as written; seed it before any item is recorded"
  stash_pass
  set_state pass "$pass"
  set_state from "$from"
  lines="$dir/changed.tsv"
  anchor_items_changed_lines "$root" "$from" "$now" > "$lines"
  rows=$(jq -r '.items[] | .id as $id | .sites | to_entries[]
    | [$id, .key, .value.file, (.value.line // ""), (.value.side // "new")] | map(tostring) | join("\u001f")' "$items")
  anchors="$dir/anchors.tsv"; : > "$anchors"
  errors=()
  # Each note's place in the diff, as `<file>\t<marker>\t<line>\t<id>` lines.
  # revdiff keeps one note per place, and a second preloaded there replaces the
  # first, which the read would then take as an item the reviewer dropped.
  placed=""
  # A unit separator, not a tab: tabs are IFS whitespace, so an empty line field
  # would collapse into the next one.
  while IFS=$'\x1f' read -r iid k file line side; do
    [[ -n "$iid" ]] || continue
    # Only an item's first site gets a note; the rest are named in it.
    if [[ -z "$line" && "$k" == 0 ]] && ! anchor_items_file_changed "$lines" "$file"; then
      errors+=("#$iid $file: not changed in this review, so a note on the whole file has nowhere to show; give it a line")
      continue
    fi
    if [[ -z "$line" ]]; then
      at=$'file\t'
    elif ! at=$(anchor_items_anchor "$lines" "$root" "$now" "$file" "$line" "$side"); then
      errors+=("#$iid $file:$line: $at"); continue
    fi
    # A note on an unchanged line of an unchanged file goes to the table, not the diff.
    if [[ "$k" == 0 ]] && { [[ "$at" != " "$'\t'* ]] || anchor_items_file_changed "$lines" "$file"; }; then
      other=$(awk -F'\t' -v p="$file"$'\t'"$at" '$1 "\t" $2 "\t" $3 == p { print $4; exit }' <<<"$placed")
      if [[ -n "$other" ]]; then
        errors+=("#$iid $file${line:+:$line}: shares its note's place with #$other, and revdiff keeps one note per place; move one")
        continue
      fi
      placed+="$file"$'\t'"$at"$'\t'"$iid"$'\n'
    fi
    printf '%s\t%s\t%s\t%s\n' "$iid" "$k" "$file" "$at" >> "$anchors"
  done <<<"$rows"
  if [[ ${#errors[@]} -gt 0 ]]; then
    for e in "${errors[@]}"; do echo "ROUND_ERROR=$e"; done
    exit 65
  fi

  # The notes, in revdiff's markdown and as JSON to compare the returned set
  # against. One note per item, on its first site; the rest are named in it, since
  # a note at every site multiplies what the reviewer has to read.
  jq -n --slurpfile it "$items" --rawfile a "$anchors" '
    def status_tag: {applied:"", proposed:" · proposed", issue:" · proposed: file an issue", leave:" · proposed: leave it"}[.status];
    ($a | split("\n") | map(select(length > 0) | split("\t")
      | {id:(.[0]|tonumber), k:(.[1]|tonumber), file:.[2], marker:.[3], line:(if .[4] == "" then null else (.[4]|tonumber) end)})) as $anchors
    | [$it[0].items[] as $i
       | ($anchors | map(select(.id == $i.id)) | sort_by(.k) | first) as $s
       | select($s != null)
       | ((if $i.from == "you" then "" else "💡 " end) + "#\($i.id) \($i.slug) · \($i.severity)" + ($i | status_tag)
          + (if $i.from == "you" then " · your note" else "" end)) as $head
       | ($i.sites[1:] | map("\(.file)\(if .line then ":\(.line)" else "" end)")) as $also
       | {id:$i.id, file:$s.file, line:$s.line,
          side:(if $s.marker == "-" then "old" else "new" end), marker:$s.marker,
          body:($head + "\n" + $i.reason
                + (if ($also | length) > 0 then "\n\nAlso: " + ($also | join(", ")) + "." else "" end))}]
  ' > "$dir/notes.json"
  # A note in a file the pass doesn't change leaves the diff for the table, since
  # revdiff would open that file in full to show it (UX-10). It still posts on its
  # own line, numbered now while the tree is the one the notes number.
  jq --rawfile l "$lines" '
    ($l | split("\n") | map(select(length > 0) | split("\t")[0]) | unique) as $changed
    | map(.file as $f | if .marker == " " and ($changed | index($f)) == null then . + {far:true} else . end)
  ' "$dir/notes.json" > "$dir/notes.json.tmp"
  mv "$dir/notes.json.tmp" "$dir/notes.json"
  : > "$dir/far.jsonl"
  while IFS=$'\t' read -r iid f l; do
    [[ -n "$iid" ]] || continue
    jq -c --argjson cr "$(map_line "$f" "$l")" --arg x "$(anchor_items_excerpt "$root" "$now" "$f" "$((l + 1))" "$((l + 1))")" \
      --argjson id "$iid" --argjson l "$l" \
      '.[] | select(.far and .id == $id and .line == $l) | . + {crLine:$cr, excerpt:$x}' "$dir/notes.json" >> "$dir/far.jsonl"
  done < <(jq -r '.[] | select(.far) | "\(.id)\t\(.file)\t\(.line)"' "$dir/notes.json")
  jq '[.[] | select(.far | not)]' "$dir/notes.json" > "$dir/notes.json.tmp"
  mv "$dir/notes.json.tmp" "$dir/notes.json"
  anchor_items_notes_md "$dir/notes.json" > "$dir/notes.md"
  cp "$items" "$dir/items.json"

  # The table is often read cold, from a tab the reviewer left, so it opens by
  # saying what this review is, what quitting does, and where the change lives.
  n_items=$(jq '.items | length' "$items")
  n_applied=$(jq '[.items[] | select(.status == "applied")] | length' "$items")
  n_yours=$(jq '[.items[] | select(.from == "you")] | length' "$items")
  plural=$([[ "$n_items" == 1 ]] || echo s)
  if [[ "$pass" == read ]]; then
    about="**This diff is the change request as written.**
This is the change request as written, before \`/anchor:review\` has drafted anything. Read it and
leave a note on anything you'd change: each note becomes an item, and the agent drafts the fix.
While you read, the quality agents examine the same diff; what they find joins your notes in
the items pass, which shows only the drafted fixes."
  elif [[ "$pass" == items && "$(state place)" == worktree ]]; then
    yours=""
    [[ "$n_yours" == 0 ]] || yours=" ($n_yours from your notes)"
    about="**This diff is only the fixes \`/anchor:review\` suggests, not the change request itself.**
It starts from the change request's head, so the author's change isn't shown again: every line
here is a suggestion. Each has a 💡 note saying why.
$n_items item$plural for you$yours: $n_applied with a suggested fix, $(( n_items - n_applied )) without code.
What you keep posts on the change request as a suggestion or a comment for its author to
take or leave, and only once you approve the exact text."
  elif [[ "$pass" == items ]]; then
    yours=""
    [[ "$n_yours" == 0 ]] || yours=" ($n_yours from your notes)"
    about="**This diff is only what the agent drafted, not the change itself.**
\`/anchor:review\` read this change request and has $n_items item$plural for you$yours: $n_applied drafted in the
tree, $(( n_items - n_applied )) without code. This diff holds only those drafts, from the change request's head,
so each item is decided on its own; the commit review comes next, with what you kept.
Each item is a note in the diff and a row in the table below."
  fi
  n=$(state n)
  [[ "$n" == 1 ]] || about+="
This is round $n: it looks only at what round $(( n - 1 ))'s commit changed."
  repo_url=$(cd "$root" && anchor_repo_web_url)
  where="\`$(basename "$(state repo)")\`"
  [[ -z "$repo_url" ]] || where="[$(basename "$(state repo)")]($repo_url)"
  if [[ "$(state place)" == in-place ]]; then
    branch=$(git -C "$root" branch --show-current)
    [[ -z "$branch" ]] || where+=" on \`$branch\`"
  fi
  [[ -z "$cr_url" ]] || where+=" · [change request]($cr_url)"
  sizes=$({ [[ "$pass" == read ]] || git -C "$root" diff --numstat --no-renames "$(state startTree)" "$now" | anchor_size_row "this round"
    size_rows "$(state ledger)"
  } | anchor_size_stack current)
  where+="
$sizes"
  if [[ "$pass" == read ]]; then
    anchor_items_intro "${title:-Review of a change request}" "$about
This file, \`(context).md\`, is the guide to the review; it leaves the tree when
the review closes.
$where

$(anchor_review_box \
  --about "Note anything you'd change; you don't need to write the fix.
Ask a question in a note." \
  review-read revdiff "done, nothing to add" "done, stop the review")
" > "$root/$TABLE"
    if [[ -n "$threads" ]] && [[ "$(jq length "$threads")" -gt 0 ]]; then
      jq -r '"## Open threads",
        "Review threads on the change request nobody has resolved.",
        "",
        (.[] | "- `\(.file // "the change request")\(if .line then ":\(.line)" else "" end)` · \(.author): "
               + (.body | split("\n")[0]) + (if .replies > 0 then " (\(.replies) repl\(if .replies == 1 then "y" else "ies" end))" else "" end))' \
        "$threads" >> "$root/$TABLE"
    fi
  else
    jq -r '.items[] | "| \(.id) | \(.slug) | \(.severity) | \({applied:"in the diff", proposed:"proposed", issue:"file an issue", leave:"leave it"}[.status]) | \(.finding | gsub("\\|"; "\\|") | gsub("\n"; " ")) |"' "$items" \
      | anchor_items_table "${title:-Review of a change request}" "$about
This file, \`(context).md\`, is the guide to the review; it leaves the tree when
the review closes.
$where

$(anchor_items_box revdiff)
" \
        "| # | slug | severity | proposal | finding |" > "$root/$TABLE"
  fi
  # Each answer is quoted, so no line of it starts a table row the read would
  # take for an item's.
  if [[ -n "$answers" ]] && [[ "$(jq '.answers | length' "$answers")" -gt 0 ]]; then
    jq -r '"## Answers to your questions",
      "The agent'"'"'s answer to each question your notes asked in the last pass. Leave a note on one that leaves something open.",
      (.answers[] | "",
        "### ❓ " + (.question | gsub("\n"; " ")) + (if .file then " (`\(.file)\(if .line then ":\(.line)" else "" end)`)" else "" end),
        "",
        (.answer | rtrimstr("\n") | split("\n") | map(if . == "" then ">" else "> " + . end) | join("\n")))' \
      "$answers" >> "$root/$TABLE"
  fi
  if [[ -s "$dir/far.jsonl" ]]; then
    jq -rs '"## Notes on unchanged files",
      "These concern files this pass doesn'"'"'t change, so they are here rather than in the diff, which would show each file in full. Answer each on its row above.",
      (.[] | "### \(.body | split("\n")[0]) at `\(.file):\(.line + 1)`", (.excerpt | rtrimstr("\n")),
             (.body | split("\n")[1:] | join("\n")))' "$dir/far.jsonl" >> "$root/$TABLE"
  fi
  cp "$root/$TABLE" "$dir/table.seeded"
  # The table sits in the user's checkout for the round, so git leaves it out of
  # `git status` and `git add -A`; finish removes it.
  exclude=$(git -C "$root" rev-parse --path-format=absolute --git-path info/exclude)
  mkdir -p "$(dirname "$exclude")"
  grep -qxF -- "/$TABLE" "$exclude" 2>/dev/null || printf '/%s\n' "$TABLE" >> "$exclude"
  # How the items pass's confirm dialog counts the answers (DIFF-51).
  printf 'bash %q tally --dir %q\n' "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")" "$dir" > "$dir/notes.tally"
  echo "NOTES=$dir/notes.md"
  echo "TABLE=$root/$TABLE"
  echo "NOTE_COUNT=$(jq length "$dir/notes.json")"
  echo "ANSWER_COUNT=$(if [[ -n "$answers" ]]; then jq '.answers | length' "$answers"; else echo 0; fi)"
  echo "ROUND_FROM=$from"
  ;;

read)
  need_dir
  [[ -n "$returned" && -r "$returned" ]] || { echo "review-round.sh read needs the --returned file the review wrote" >&2; exit 64; }
  [[ -f "$dir/notes.json" ]] || die "nothing was seeded for this round"
  # A file the reviewer edited from inside revdiff is their own fix, read as
  # one rather than mistaken for a finding's change.
  now=$(snapshot)
  : > "$dir/user-edits.patch"
  if [[ "$now" != "$(state lastTree)" ]]; then
    git -C "$root" diff --binary --no-renames "$(state lastTree)" "$now" > "$dir/user-edits.patch"
  fi
  table_lines=""
  [[ -f "$root/$TABLE" ]] && table_lines=$(cat "$root/$TABLE")

  # Each returned line note's anchor on the CR's diff (crLine on crSide). A
  # new-side line maps to the CR head's numbering. An old-side line is numbered in
  # the pass's base: in the items pass that is the CR head, so it anchors on the
  # CR diff's new side; in the read pass it is the merge base, the CR diff's old
  # side.
  base_side=old
  [[ "$(jq -r '.from // ""' "$dir/round.json")" != "$(state head)" ]] || base_side=new
  mapped=$(jq -c '.[]' "$returned" | while IFS= read -r c; do
    f=$(jq -r '.file // ""' <<<"$c"); l=$(jq -r '.startLine // ""' <<<"$c"); sd=$(jq -r '.side // "new"' <<<"$c")
    cr="null" crs="null"
    if [[ -n "$f" && -n "$l" && "$f" != "$TABLE" ]]; then
      if [[ "$sd" == old ]]; then cr="$l" crs="\"$base_side\""; else cr=$(map_line "$f" "$l") crs='"new"'; fi
      [[ "$cr" != null ]] || crs="null"
    fi
    jq -c --argjson cr "$cr" --argjson crs "$crs" '. + {crLine:$cr, crSide:$crs}' <<<"$c"
  done | jq -s '.')

  # The table's ids are the item numbers, written with or without a leading #.
  jq -n \
    --slurpfile items "$dir/items.json" --slurpfile seeded "$dir/notes.json" --slurpfile far "$dir/far.jsonl" \
    --argjson ret "$mapped" --rawfile table0 "$dir/table.seeded" \
    --arg table "$table_lines" --arg tname "$TABLE" --arg edits "$dir/user-edits.patch" \
    --arg hasedits "$([[ -s "$dir/user-edits.patch" ]] && echo 1 || echo 0)" "$ANCHOR_ITEMS_JQ"'
    def num: if . == null then null else (ltrimstr("#") | tonumber? // null) end;
    def numrows: rowmap | map(.id |= num) | map(select(.id != null));
    def tag: (.body | split("\n")[0] | capture("^(💡 )?#(?<n>[0-9]+) ") | .n | tonumber)? // null;
    ($table0 | numrows) as $r0 | ($table | numrows) as $r1
    | ($table | split("\n")) as $tl
    | ($ret | map(select(.file != $tname))) as $codenotes
    | ($ret | map(select(.file == $tname) | . + {rowId: (rowof($tl) | num)})) as $tnotes
    | ($seeded[0]) as $s
    | {items: [$items[0].items[] as $i
        | ($r0 | map(select(.id == $i.id)) | first | .row) as $was
        | ($r1 | map(select(.id == $i.id)) | first | .row) as $now
        | ($s | map(select(.id == $i.id))) as $mine
        | [$mine[] as $m
           # The answer sits where the note was seeded: a note replaced by "drop"
           # has lost its #N, and still answers for this item.
           | ($codenotes | map(select(.file == $m.file and (.startLine // null) == $m.line
                                      and (tag == $i.id or tag == null))) | first) as $b
           | {file:$m.file, line:$m.line, side:$m.side, seeded:$m.body,
              returned:($b.body // null),
              crLine:($b.crLine // null), crSide:($b.crSide // null),
              verdict:(if $b == null then "drop" else ($b.body | answer($m.body)) end)}
           | .changed = (.verdict == "change")
           | .asked = (if .verdict == "question" then (.returned | said($m.body)) else null end)] as $notes
        | ($far | map(select(.id == $i.id))
           | map({file, line, side, seeded:.body, returned:null, crLine,
                  crSide:(if .crLine == null then null else "new" end), verdict:"same", changed:false, far:true})) as $farnotes
        | ($tnotes | map(select(.rowId == $i.id)) | map(.body)) as $rownotes
        | ($rownotes | map(answer(""))) as $rowsaid
        | {id:$i.id, slug:$i.slug, severity:$i.severity, status:$i.status,
           row:$now, rowNotes:[$rownotes[] | select(answer("") == "change")], notes:($notes + $farnotes),
           asked:([$notes[] | select(.asked != null) | {body:.asked, file, line:.line, side, crLine, crSide}]
                  + [$rownotes[] | select(answer("") == "question") | {body:., file:null, line:null, side:null, crLine:null, crSide:null}]),
           decision:(if ($notes | any(.verdict == "drop")) or ($rowsaid | any(. == "drop")) then "drop"
                     else decision($now;
                                   ($notes | any(.changed)) or rowedited($was; $now) or ($rowsaid | any(. == "change"));
                                   "keep") end)}],
       added: [$codenotes[] | . as $c
               | select(($s | any(.file == $c.file and .line == ($c.startLine // null))) | not)
               | select(tag as $t | $t == null or ([$items[0].items[].id] | index($t)) == null)
               | {body, file, startLine, endLine, side, target, crLine, crSide}],
       tableNotes: [$tnotes[] | select(.rowId == null) | .body],
       userEdits: (if $hasedits == "1" then $edits else null end)}
    # A question is for the agent to answer, not a finding (REVIEW-40): it
    # leaves `added` and `tableNotes` for `questions`, each with the item it was
    # asked on, if any.
    | .questions = ([.added[] | select(.body | asks) | {item:null} + .]
                    + [.tableNotes[] | select(asks) | {item:null, body:., file:$tname}]
                    + [.items[] | .id as $id | .asked[] | {item:$id} + .])
    | .added |= map(select(.body | asks | not))
    | .tableNotes |= map(select(asks | not))
    | .items |= map(del(.asked))
  ' > "$dir/read.json"
  echo "ROUND_READ=$dir/read.json"
  anchor_items_decisions "$dir/read.json" keep change drop
  jq -r '"ADDED=\(.added|length)",
         "QUESTIONS=\(.questions|length)",
         "USER_EDITS=\(if .userEdits then 1 else 0 end)"' "$dir/read.json"
  # The reviewer's edit stays in the tree as theirs, so the next record holds
  # only the agent's change and the next pass seeds over it. A dry read (the
  # tally's) leaves it for the read that follows.
  [[ -n "$dry" ]] || set_state lastTree "$now"
  ;;

# What `read` would decide, counted for the items pass's confirm dialog
# (DIFF-51): a kept item is accepted, a changed one edited, a dropped one
# skipped, and a note of the reviewer's own off every item is something new.
tally)
  need_dir
  bash "${BASH_SOURCE[0]}" read --dir "$dir" --returned "$returned" --dry >/dev/null
  jq -r '"TALLY_ACCEPT=\([.items[] | select(.decision == "keep")] | length)",
         "TALLY_EDIT=\([.items[] | select(.decision == "change")] | length)",
         "TALLY_SKIP=\([.items[] | select(.decision == "drop")] | length)",
         "TALLY_NEW=\((.added | length) + (.tableNotes | length))"' "$dir/read.json"
  ;;

suggest)
  need_dir
  [[ -n "$id" && -n "$forge" ]] || { echo "review-round.sh suggest needs --id and --forge" >&2; exit 64; }
  [[ -s "$dir/items/$id.patch" ]] || die "item $id has no recorded change"
  not_one() { echo "SUGGESTIBLE=0"; echo "SUGGEST_REASON=$1"; exit 0; }
  head_sha=$(state head)
  hunks=$(item_on_head "$id" 0) || not_one "it depends on another item's edit to the same lines"
  files=$(grep -c '^+++ ' <<<"$hunks" || true)
  count=$(grep -c '^@@ ' <<<"$hunks" || true)
  [[ "$files" -eq 1 && "$count" -eq 1 ]] || not_one "it changes $count hunks across $files files; a suggestion replaces one run of lines"
  grep -q '^+++ /dev/null' <<<"$hunks" && not_one "it deletes a file"
  grep -q '^--- /dev/null' <<<"$hunks" && not_one "it adds a file"
  file=$(sed -n 's/^+++ b\///p' <<<"$hunks")
  read -r a b < <(sed -n 's/^@@ -\([0-9]*\)\(,\([0-9]*\)\)\{0,1\} .*/\1 \3/p' <<<"$hunks")
  b=${b:-1}
  new_text=$(awk '/^@@ /{h=1; next} h && /^\+/{print substr($0, 2)}' <<<"$hunks")
  if [[ "$b" -eq 0 ]]; then
    # Nothing replaced: anchor on the line the new ones follow, and carry it.
    [[ "$a" -gt 0 ]] || not_one "it inserts above the first line, which has no line to anchor to"
    start=$a; end=$a
    kept=$(git -C "$root" cat-file -p "$head_sha:$file" | sed -n "${a}p")
    new_text=$(printf '%s\n%s' "$kept" "$new_text")
  else
    start=$a; end=$((a + b - 1))
  fi
  case "$forge" in
    github) fence='```suggestion' ;;
    gitlab) fence="\`\`\`suggestion:-$((end - start))+0" ;;
    *) echo "review-round.sh: unknown forge: $forge" >&2; exit 64 ;;
  esac
  jq -cn --arg f "$file" --argjson s "$start" --argjson e "$end" --arg t "$new_text" --arg fence "$fence" \
    '{file:$f, startLine:$s, endLine:$e, side:"new", block:($fence + "\n" + $t + "\n```")}' \
    | sed 's/^/SUGGESTION=/'
  echo "SUGGESTIBLE=1"
  ;;

files)
  need_dir
  now=$(snapshot)
  git -C "$root" -c core.quotePath=false diff --name-only --no-renames "$(state startTree)" "$now" | sed 's/^/ROUND_FILE=/'
  ;;

finish)
  need_dir
  # What this round did, appended to the ledger before its state goes.
  now=$(snapshot)
  IFS=$'\t' read -r _ files added removed < <(git -C "$root" diff --numstat --no-renames "$(state startTree)" "$now" \
    | anchor_size_row round)
  led=$(state ledger)
  stash_pass
  # The items pass decides each item. A read pass contributes the notes the
  # reviewer wrote unprompted.
  pass_file() { if [[ -f "$dir/$1.$2.json" ]]; then echo "$dir/$1.$2.json"; else echo /dev/null; fi; }
  jq --argjson n "$(state n)" --arg head "$(state head)" --argjson f "$files" --argjson a "$added" --argjson d "$removed" \
    --slurpfile items "$(pass_file items items)" --slurpfile read "$(pass_file read items)" \
    --slurpfile rread "$(pass_file read read)" '
    def count(s): [.[] | select(.status == s)] | length;
    def lines: if . == null then 0 else split("\n") | length end;
    def notelines: ([.items[].notes[] | select(.changed) | .returned | lines] | add // 0)
                   + ([.items[].rowNotes[] | lines] | add // 0)
                   + ([.added[].body | lines] | add // 0);
    ($items[0].items // []) as $it | ($rread[0] // null) as $rp
    | ($read[0] // (if $rp == null then null else {items: [], added: []} end)) as $r
    | (if $r == null then null else $r.items end) as $final
    | .rounds += [{
        n:$n, head:$head,
        items:{applied:($it|count("applied")), proposed:($it|count("proposed")),
               issue:($it|count("issue")), leave:($it|count("leave"))},
        notes:(if $r == null then null else
          {kept:([$final[]|select(.decision=="keep")]|length),
           changed:([$final[]|select(.decision=="change")]|length),
           dropped:([$final[]|select(.decision=="drop")]|length),
           added:(($rp.added // [] | length) + ($r.added|length)),
           lines:(($r | notelines) + (if $rp == null then 0 else ($rp | notelines) end))} end),
        edits:{files:$f, added:$a, removed:$d},
        percent:((.cr.added + .cr.removed) as $crl
                 | if $crl > 0 then ((($a + $d) * 1000 / $crl) | round) / 10 else 0 end)}]
    | .rejected = ((.rejected // []) + (if $r == null then [] else
        [$final[] | select(.decision == "drop") | .id] | unique
        | map(. as $id | $it[] | select(.id == $id) | {slug, severity, finding, round:$n}) end))
  ' "$led" > "$led.tmp"
  mv "$led.tmp" "$led"
  rm -f "$root/$TABLE"
  if [[ "$(state place)" == worktree ]]; then
    git -C "$(state repo)" worktree remove --force "$root" >/dev/null 2>&1 \
      || die "could not remove the review worktree at $root"
    rmdir "$(dirname "$root")" 2>/dev/null || true
  fi
  rm -rf "$dir"
  echo "FINISHED=1"
  jq -r '.rounds[-1] | "ROUND_N=\(.n)", "ROUND_PERCENT=\(.percent)", "ROUND_LINES=+\(.edits.added) -\(.edits.removed)"' "$led"
  echo "ROUND_LEDGER=$led"
  ;;

*) echo "review-round.sh: unknown command: $cmd" >&2; exit 64 ;;
esac
