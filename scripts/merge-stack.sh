#!/usr/bin/env bash
# Decide whether a stack of change requests can land as one /anchor:merge, and
# land it: `plan` reads, `land` merges.
#
# Why a script (not skill prose): whether a stack lands clean is a set of facts
# (each CR's gates, whether each branch sits on the head of the one below,
# whether the forge's merge method keeps the branches above valid once the one
# below has landed, whether each merge applies without a conflict) and getting
# one wrong strands a CR mid-stack. The skill keeps asking and choosing.
#
# A stack lands one of two ways:
#
#   atomic      GitHub, through the gh-stack extension's `gh stack merge`: every
#               PR of a linked stack lands in one all-or-nothing operation,
#               with whichever method the repo allows. A stack that isn't
#               linked yet is linked first.
#   sequential  either forge, one CR at a time from the bottom, each next CR
#               retargeted onto the default branch before the one below it
#               lands, so deleting that branch never strands it.
#
# Sequential is only offered where no branch has to be rewritten between two
# merges: a merge commit on either forge, or GitLab's fast-forward. A squash, a
# GitHub rebase merge, or GitLab's semi-linear method puts new commits on the
# default branch, so each branch above would need a rebase and a force-push
# before it could land; GitHub's atomic merge handles those, and nothing else is
# offered for them. Neither path rebases, resolves a conflict, or changes the
# method the repo is configured for.
#
# Output lines (KEY=value, stdout). plan:
#   RESOLVED_VIA, MERGE_FORGE, DEFAULT_BRANCH
#   STACK_SIZE=<n>              CRs in the stack holding the current branch; under
#                               2, nothing else follows and the merge is a single CR
#   STACK_CURRENT=<ref>         the checked-out branch's CR
#   STACK_MEMBER=<i> <ref> <head sha> <blocking gate|-> <author> <title>
#                               bottom to top; blocking is merge-gates.sh's
#                               GATE_BLOCKING for that CR
#   STACK_GATES=<ref> <draft> <mergeable> <pipeline> <approvals> <reviews> <threads>
#                               each gate's state, `-` where the read stopped first
#   STACK_UNREVIEWED=<ref> <json>   a CR whose own commits nobody has reviewed
#   STACK_THREADS=<ref> <json>      a CR with unresolved threads
#   STACK_MERGE=<offer|bottom-only|blocked|decline>
#       offer        two or more CRs can land now (STACK_MERGE_REFS)
#       bottom-only  only the bottom CR can; STACK_STOP says what holds the next
#       blocked      the bottom CR's own gate blocks (STACK_STOP)
#       decline      the stack can't land as one; STACK_MERGE_REASON says why
#   STACK_STOP=<ref> <gate>     the lowest CR that can't land yet
#   STACK_MERGE_REASON=<shape|fetch|untight|method|strict|no-gh-stack|local|unverifiable|conflicts>
#   STACK_MERGE_DETAIL=<text>   the reason, for the user
#   STACK_MERGE_PATH=<atomic|sequential>
#   STACK_MERGE_REFS=<ref,...>  the CRs that would land, bottom to top
#   STACK_REMAINING=<ref,...>   the CRs above them, left open
#   STACK_RETARGET=<ref>        sequential: the CR left open above the last one to
#                               land, which ends up targeting the default branch
#   STACK_NEEDS_LINK=<0|1>      atomic: the stack is linked on GitHub first
#   STACK_OTHERS=<ref:author,...>   CRs the land touches that someone else opened
#   MERGE_METHOD, MERGE_SQUASH, MERGE_METHOD_SETTING   the bottom CR's, as
#                               merge-gates.sh reads them; present whenever the
#                               bottom CR can land
#   STACK_BOTTOM_ARGS=<args>    what to pass `land` to merge the bottom CR alone,
#                               word for word; present whenever it can land
#   STACK_MERGE_SQUASH=<0|1>    offer: whether any CR that would land squashes
#   MERGE_METHOD_LABEL=<phrase> offer: what the confirmation calls the method
#   STACK_LAND_ARGS=<args>      offer: what to pass `land`, word for word
#
# land:
#   STACK_LANDED_CR=<ref> <merge sha> <url>   one per CR, in the order they landed
#   STACK_LANDED=<ref,...>
#   STACK_STOPPED=<ref> <gate|head-moved|target|cleanup>
#                               sequential: that CR and the ones above stay open.
#                               A gate re-read before its merge blocked; or its
#                               head moved since the plan, or it doesn't target the
#                               default branch (re-run plan); or the CR below landed
#                               but its local cleanup stopped (CLEANUP_DETAIL)
#   STACK_QUEUED=1              atomic: the stack went into the merge queue
#   STACK_COMPLETE=<0|1>        every CR asked for landed
#   TARGET_BRANCH, MERGE_SHA    the default branch, and the last commit landed
#   CLEANUP=<ok|incomplete>, CLEANUP_DETAIL=<why>
#   CONFIRM_OTHERS=<ref:author,...>   (exit 66) linking needs the user's yes
#
# Errors: MERGE_STACK_ERROR=<message>, plus MERGE_STACK_AUTH=1 when the forge
# refused the credentials. A sequential land that fails mid-stack has still
# landed the CRs it reports, and has put the next CR's target back.
#
# Exit codes:
#   0   done (a stop or a queue is still 0; the keys say which)
#   1   MERGE_STACK_ERROR before anything landed
#   64  usage error
#   66  needs the user's yes (CONFIRM_OTHERS); re-run with --allow-others
#   70  a merge the forge refused, after STACK_LANDED_CR for what did land
#
# Usage:
#   merge-stack.sh plan [--repo <path>]
#   merge-stack.sh land --path <atomic|sequential> --crs <n:sha,...> --method <m> --squash <0|1>
#                       [--next <n>] [--stack-number <n>] [--link] [--allow-others] [--repo <path>]

set -euo pipefail

here="$(dirname "${BASH_SOURCE[0]}")"
# shellcheck source=lib/resolve-context.sh
source "$here/lib/resolve-context.sh"
# shellcheck source=lib/forge-url.sh
source "$here/lib/forge-url.sh"

usage() {
  echo "usage: merge-stack.sh plan [--repo <path>] | land --path <atomic|sequential> --crs <n:sha,...> --method <m> --squash <0|1> [--next <n>] [--stack-number <n>] [--link] [--allow-others] [--repo <path>]" >&2
  exit 64
}

cmd="${1:-}"
[[ "$cmd" == plan || "$cmd" == land ]] || usage
shift

CTX_REPO=""
path="" crs_arg="" method="" squash="" next="" stack_number="" link=0 allow_others=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo)         CTX_REPO="${2:-}"; [[ -n "$CTX_REPO" ]] || usage; shift 2 ;;
    --path)         path="${2:-}"; shift 2 ;;
    --crs)          crs_arg="${2:-}"; shift 2 ;;
    --method)       method="${2:-}"; shift 2 ;;
    --squash)       squash="${2:-}"; shift 2 ;;
    --next)         next="${2:-}"; shift 2 ;;
    --stack-number) stack_number="${2:-}"; shift 2 ;;
    --link)         link=1; shift ;;
    --allow-others) allow_others=1; shift ;;
    *) usage ;;
  esac
done
if [[ "$cmd" == land ]]; then
  [[ "$path" == atomic || "$path" == sequential ]] || usage
  [[ -n "$crs_arg" && -n "$method" && ( "$squash" == 0 || "$squash" == 1 ) ]] || usage
  [[ "$path" == sequential || -n "$stack_number" || $link -eq 1 ]] || usage
fi

ctx_resolve_repo
echo "RESOLVED_VIA=$RESOLVED_VIA"

forge=$(anchor_forge_of_origin)
case "$forge" in
  github) mark='#' ;;
  gitlab) mark='!' ;;
  *) echo "MERGE_STACK_ERROR=origin is neither GitHub nor GitLab"; exit 1 ;;
esac
repo_args=()
[[ -z "$CTX_REPO" ]] || repo_args=(--repo "$CTX_REPO")

is_auth() { grep -qiE '401|403|unauthori[sz]ed|forbidden|authentication|not logged in|auth login' <<<"$1"; }

die() {
  echo "MERGE_STACK_ERROR=$1"
  if [[ "${2:-}" == auth ]] || is_auth "$1"; then echo "MERGE_STACK_AUTH=1"; fi
  exit "${3:-1}"
}

kv() { sed -n "s/^$1=//p" <<<"$2" | head -1; }

# gates <number> — merge-gates.sh on one CR of the stack, its output in `g`.
# A read that fails after a CR has landed reports what landed, under exit 70.
gates() {
  local code=1
  if ! g=$(bash "$here/merge-gates.sh" --cr "$1" --stack-member ${repo_args[@]+"${repo_args[@]}"} 2>&1); then
    [[ ${#landed[@]} -eq 0 ]] || { emit_landed; code=70; }
    die "$(kv MERGE_GATES_ERROR "$g")" "$([[ "$(kv MERGE_GATES_AUTH "$g")" == 1 ]] && echo auth)" "$code"
  fi
}

# A gate the user answers rather than one that holds the merge.
landable() { [[ -z "$1" || "$1" == reviews || "$1" == threads ]]; }

retarget() {
  local num=$1 to=$2 out
  case "$forge" in
    github) out=$(gh pr edit "$num" --base "$to" 2>&1) ;;
    gitlab) out=$(glab mr update "$num" --target-branch "$to" 2>&1) ;;
  esac || { printf '%s\n' "$out"; return 1; }
}

# --- plan ---------------------------------------------------------------------------

# Whether the default branch only takes a PR that is up to date with it. A
# sequential land leaves each next PR behind the merge just made, so the forge
# would refuse it. Read from the branch's rules and, where the token may read
# it, its classic protection; neither readable reads as not required, and the
# re-read before each merge still stops on BEHIND.
github_strict() {
  local out
  if out=$(gh api "repos/{owner}/{repo}/rules/branches/$1" 2>/dev/null) \
      && jq -e 'any(.[]?; .type == "required_status_checks"
                 and (.parameters.strict_required_status_checks_policy // false))' <<<"$out" >/dev/null; then
    return 0
  fi
  out=$(gh api "repos/{owner}/{repo}/branches/$1/protection/required_status_checks" 2>/dev/null) \
    && jq -e '.strict == true' <<<"$out" >/dev/null
}

# simulate <base> <head>... — merge each head onto the result of the one before,
# as a merge commit would, without touching a ref. Prints the first head that
# conflicts; returns 2 when this git can't merge without a worktree.
simulate() {
  local tip=$1 head tree rc
  shift
  for head in "$@"; do
    rc=0
    tree=$(git merge-tree --write-tree "$tip" "$head" 2>/dev/null | head -1) || rc=$?
    case "$rc" in
      0) ;;
      1) printf '%s\n' "$head"; return 1 ;;
      *) return 2 ;;
    esac
    tip=$(GIT_AUTHOR_NAME=anchor GIT_AUTHOR_EMAIL=anchor@localhost \
          GIT_COMMITTER_NAME=anchor GIT_COMMITTER_EMAIL=anchor@localhost \
          git commit-tree "$tree" -p "$tip" -p "$head" -m "simulated merge") || return 2
  done
}

decline() {
  echo "STACK_MERGE=decline"
  echo "STACK_MERGE_REASON=$1"
  echo "STACK_MERGE_DETAIL=$2"
  exit 0
}

cmd_plan() {
  local show rc=0 default order refs=() line depth ref br _t _d _c _r _m author flag title
  local -a m_ref=() m_num=() m_branch=() m_depth=() m_flag=() m_author=() m_title=() m_sha=() m_block=() m_squash=()
  show=$(bash "$here/stack.sh" show ${repo_args[@]+"${repo_args[@]}"}) || rc=$?
  if [[ $rc -ne 0 ]]; then
    die "$(kv STACK_ERROR "$show")" "$([[ "$(kv STACK_AUTH "$show")" == 1 ]] && echo auth)"
  fi
  default=$(kv DEFAULT_BRANCH "$show")
  order=$(kv STACK_ORDER "$show")
  echo "MERGE_FORGE=$forge"
  echo "DEFAULT_BRANCH=$default"
  [[ -z "$order" ]] || IFS=, read -ra refs <<<"$order"
  echo "STACK_SIZE=${#refs[@]}"
  [[ ${#refs[@]} -ge 2 ]] || exit 0

  while IFS= read -r line; do
    read -r depth ref br _t _d _c _r _m author flag title <<<"$line"
    [[ ",$order," == *",$ref,"* ]] || continue
    m_ref+=("$ref"); m_num+=("${ref#?}"); m_branch+=("$br"); m_depth+=("$depth")
    m_flag+=("$flag"); m_author+=("$author"); m_title+=("$title")
  done < <(sed -n 's/^STACK_CR=//p' <<<"$show")

  local n=${#m_ref[@]} i branch_now viewer
  branch_now=$(kv BRANCH "$show")
  viewer=$(kv VIEWER "$show")
  for ((i = 0; i < n; i++)); do
    [[ "${m_branch[i]}" != "$branch_now" ]] || echo "STACK_CURRENT=${m_ref[i]}"
  done
  for ((i = 0; i < n; i++)); do
    if [[ "${m_depth[i]}" != "$i" || "${m_flag[i]}" != "-" ]]; then
      decline shape "the stack under ${m_ref[0]} branches or has a CR whose target disagrees with where it sits; /anchor:stack shows it"
    fi
  done
  [[ -z "$(kv FETCH_ERROR "$show")" ]] \
    || decline fetch "could not fetch origin, so the branches can't be checked: $(kv FETCH_ERROR "$show")"

  # Every CR's gates, so the table is whole even where a lower CR blocks.
  local through=-1 stop=-1 g gate state bottom_gates=""
  for ((i = 0; i < n; i++)); do
    gates "${m_num[i]}"
    m_sha+=("$(kv CR_HEAD_SHA "$g")")
    m_block+=("$(kv GATE_BLOCKING "$g")")
    m_squash+=("$(kv MERGE_SQUASH "$g")")
    printf 'STACK_MEMBER=%s %s %s %s %s %s\n' "$i" "${m_ref[i]}" "${m_sha[i]}" "${m_block[i]:--}" "${m_author[i]}" "${m_title[i]}"
    printf 'STACK_GATES=%s' "${m_ref[i]}"
    for gate in DRAFT MERGEABLE PIPELINE APPROVALS REVIEWS THREADS; do
      state=$(kv "GATE_$gate" "$g")
      printf ' %s' "${state:--}"
    done
    printf '\n'
    [[ "$(kv GATE_REVIEWS "$g")" != unreviewed ]] || printf 'STACK_UNREVIEWED=%s %s\n' "${m_ref[i]}" "$(kv UNREVIEWED "$g")"
    [[ "$(kv GATE_THREADS "$g")" != open ]] || printf 'STACK_THREADS=%s %s\n' "${m_ref[i]}" "$(kv THREADS "$g")"
    if [[ $i -eq 0 ]]; then
      bottom_gates=$g
    fi
    if [[ $stop -lt 0 ]]; then
      if landable "${m_block[i]}"; then through=$i; else stop=$i; fi
    fi
  done
  [[ $stop -lt 0 ]] || echo "STACK_STOP=${m_ref[stop]} ${m_block[stop]}"
  if [[ $through -lt 0 ]]; then
    echo "STACK_MERGE=blocked"
    exit 0
  fi

  # The bottom CR alone, whatever the verdict on the rest: landed through
  # `land`, the CR above it moves onto the default branch before its base goes.
  echo "MERGE_METHOD=$(kv MERGE_METHOD "$bottom_gates")"
  echo "MERGE_SQUASH=${m_squash[0]}"
  echo "MERGE_METHOD_SETTING=$(kv MERGE_METHOD_SETTING "$bottom_gates")"
  echo "STACK_BOTTOM_ARGS=--path sequential --crs ${m_num[0]}:${m_sha[0]} --next ${m_num[1]} --method $(kv MERGE_METHOD "$bottom_gates") --squash ${m_squash[0]}"
  if [[ $through -eq 0 ]]; then
    echo "STACK_MERGE=bottom-only"
    exit 0
  fi

  # Each branch has to sit on the head of the one below, or the CR above would
  # carry stale copies of commits the one below has since changed.
  for ((i = 1; i <= through; i++)); do
    if ! git cat-file -e "${m_sha[i]}^{commit}" 2>/dev/null || ! git cat-file -e "${m_sha[i-1]}^{commit}" 2>/dev/null; then
      decline fetch "${m_ref[i]}'s head isn't in this checkout; fetch origin and re-run"
    fi
    git merge-base --is-ancestor "${m_sha[i-1]}" "${m_sha[i]}" \
      || decline untight "${m_ref[i]} isn't built on ${m_ref[i-1]}'s current head; rebase the stack (/anchor:rebase) first"
  done

  method=$(kv MERGE_METHOD "$bottom_gates")
  squash=0
  for ((i = 0; i <= through; i++)); do [[ "${m_squash[i]}" != 1 ]] || squash=1; done

  local native native_number has_ext=0 strict=0 needs_link=0 top=$((n - 1)) reach
  native=$(kv NATIVE_STACK "$show")
  native_number=$(kv NATIVE_STACK_NUMBER "$show")
  path=""
  if [[ "$forge" == github ]]; then
    ! gh stack --version >/dev/null 2>&1 || has_ext=1
    if [[ "$method:$squash" == merge:0 ]] && github_strict "$default"; then strict=1; fi
    if [[ "$native" == linked && $has_ext -eq 1 && $through -eq $top ]]; then
      path=atomic
    elif [[ "$method:$squash" == merge:0 && $strict -eq 0 ]]; then
      path=sequential
    elif [[ "$native" == unlinked && $has_ext -eq 1 && $through -eq $top ]]; then
      path=atomic; needs_link=1
    elif [[ $has_ext -eq 0 ]]; then
      if [[ $strict -eq 1 ]]; then
        decline no-gh-stack "$default only takes a PR that is up to date with it, so each PR would need a rebase after the one below lands; GitHub's atomic stack merge avoids that, and needs the gh-stack extension (gh extension install github/gh-stack)"
      fi
      decline no-gh-stack "the repo merges by $( [[ $squash == 1 ]] && echo squash || echo rebase ), which rewrites each PR's commits as it lands, so the PRs above would need a rebase; GitHub's atomic stack merge avoids that, and needs the gh-stack extension (gh extension install github/gh-stack)"
    elif [[ "$native" == linked || "$native" == unlinked ]]; then
      # Only the atomic merge fits, and it lands the whole stack, which
      # STACK_STOP holds back; the bottom CR can still land on its own.
      echo "STACK_MERGE=bottom-only"
      exit 0
    else
      decline "$([[ $strict -eq 1 ]] && echo strict || echo method)" \
        "the PRs above would need a rebase after each merge, and this GitHub host has no stacks to merge them in one operation"
    fi
  else
    if [[ $squash -eq 1 || ( "$method" != merge && "$method" != ff ) ]]; then
      case "$method:$squash" in
        rebase_merge:0) reach="the project's merge method is semi-linear, which needs each MR rebased onto the merge before it" ;;
        *)              reach="the MRs are squashed as they land, so the MRs above would still carry the commits the squash replaced" ;;
      esac
      decline method "$reach; each MR above would need a rebase and a force-push between merges, so they land one at a time"
    fi
    path=sequential
  fi

  # Each merge checks out the default branch, so a CR above the bottom matches
  # this checkout's gate only through its own local branch.
  if [[ "$path" == sequential ]]; then
    for ((i = 1; i <= through; i++)); do
      git rev-parse --verify --quiet "refs/heads/${m_branch[i]}" >/dev/null \
        || decline local "${m_ref[i]} has no local branch (${m_branch[i]}), so its gate would stop the land once the CR below merges; check it out and re-run"
    done
  fi

  if [[ "$path" == sequential && "$method" == merge ]]; then
    local conflicted heads=()
    for ((i = 0; i <= through; i++)); do heads+=("${m_sha[i]}"); done
    rc=0
    conflicted=$(simulate "origin/$default" "${heads[@]}") || rc=$?
    case "$rc" in
      0) ;;
      1) for ((i = 0; i <= through; i++)); do
           [[ "${m_sha[i]}" != "$conflicted" ]] || decline conflicts "${m_ref[i]} conflicts with $default once the CRs below it have landed; rebase the stack (/anchor:rebase) and resolve it there"
         done ;;
      *) decline unverifiable "this git can't test a merge without a worktree (git merge-tree --write-tree needs git 2.38), so a conflict mid-stack can't be ruled out" ;;
    esac
  fi

  local refs_out="" remaining="" crs="" others=""
  for ((i = 0; i < n; i++)); do
    if [[ $i -le $through ]]; then
      refs_out+="${refs_out:+,}${m_ref[i]}"
      crs+="${crs:+,}${m_num[i]}:${m_sha[i]}"
    else
      remaining+="${remaining:+,}${m_ref[i]}"
    fi
    if [[ "${m_author[i]}" != "$viewer" ]] && { [[ $i -le $through ]] || [[ "$path" == sequential && $i -eq $((through + 1)) ]]; }; then
      others+="${others:+,}${m_ref[i]}:${m_author[i]}"
    fi
  done

  local label
  case "$method:$squash" in
    merge:0) label="a merge commit for each CR" ;;
    ff:0)    label="fast-forward, no merge commits" ;;
    rebase:0) label="rebase, no merge commits" ;;
    *)       label="squash each CR into one commit" ;;
  esac

  local args="--path $path --crs $crs --method $method --squash $squash"
  if [[ "$path" == sequential && $through -lt $top ]]; then
    args+=" --next ${m_num[through + 1]}"
    echo "STACK_RETARGET=${m_ref[through + 1]}"
  fi
  if [[ "$path" == atomic ]]; then
    if [[ $needs_link -eq 1 ]]; then args+=" --link"; else args+=" --stack-number $native_number"; fi
  fi

  echo "STACK_MERGE=offer"
  echo "STACK_MERGE_PATH=$path"
  echo "STACK_MERGE_REFS=$refs_out"
  echo "STACK_REMAINING=$remaining"
  echo "STACK_NEEDS_LINK=$needs_link"
  echo "STACK_OTHERS=$others"
  echo "STACK_MERGE_SQUASH=$squash"
  echo "MERGE_METHOD_LABEL=$label"
  echo "STACK_LAND_ARGS=$args"
}

# --- land ---------------------------------------------------------------------------

landed=()

emit_landed() {
  local IFS=,
  echo "STACK_LANDED=${landed[*]+${landed[*]}}"
}

cmd_land() {
  local -a nums=() shas=()
  local pair default
  IFS=, read -ra pairs <<<"$crs_arg"
  for pair in "${pairs[@]}"; do
    [[ "$pair" =~ ^([0-9]+):([0-9a-f]{7,64})$ ]] || usage
    nums+=("${BASH_REMATCH[1]}"); shas+=("${BASH_REMATCH[2]}")
  done
  default=$(anchor_default_branch) || die "origin has no default branch here; fetch it first"
  echo "TARGET_BRANCH=$default"
  if [[ "$path" == sequential ]]; then
    land_sequential "$default"
  else
    land_atomic "$default"
  fi
}

land_sequential() {
  local default=$1 i n=${#nums[@]} g block upper source out rc merge_sha="" cleanup="" cleanup_detail=""
  for ((i = 0; i < n; i++)); do
    # Read fresh: an approval rule scoped to the default branch applies only
    # once the CR targets it, and the forge recomputes mergeability then.
    gates "${nums[i]}"
    block=$(kv GATE_BLOCKING "$g")
    if [[ "$(kv CR_HEAD_SHA "$g")" != "${shas[i]}" ]]; then
      block='head-moved'
    elif [[ "$(kv CR_TARGET_BRANCH "$g")" != "$default" ]]; then
      block=target
    fi
    if ! landable "$block"; then
      echo "STACK_STOPPED=$mark${nums[i]} $block"
      break
    fi
    source=$(kv CR_SOURCE_BRANCH "$g")

    # The next CR targets this one's branch, which the merge deletes; moved
    # first, it is never left on a branch that no longer exists.
    upper="${nums[i+1]:-$next}"
    if [[ -n "$upper" ]]; then
      out=$(retarget "$upper" "$default") || {
        emit_landed
        die "could not retarget $mark$upper onto $default before merging $mark${nums[i]}: $(head -1 <<<"$out")" "" 70
      }
    fi

    rc=0
    out=$(bash "$here/merge.sh" --cr "${nums[i]}" --sha "${shas[i]}" --method "$method" --squash "$squash" ${repo_args[@]+"${repo_args[@]}"} 2>&1) || rc=$?
    if [[ $rc -ne 0 ]]; then
      [[ -z "$upper" ]] || retarget "$upper" "$source" >/dev/null || true
      emit_landed
      die "$mark${nums[i]}: $(kv MERGE_ERROR "$out")" "$([[ "$(kv MERGE_AUTH "$out")" == 1 ]] && echo auth)" 70
    fi
    merge_sha=$(kv MERGE_SHA "$out")
    cleanup=$(kv CLEANUP "$out")
    cleanup_detail=$(kv CLEANUP_DETAIL "$out")
    landed+=("$mark${nums[i]}")
    echo "STACK_LANDED_CR=$mark${nums[i]} $merge_sha $(kv CR_URL "$out")"
    if [[ "$cleanup" != ok ]]; then
      # The checkout isn't where the next merge expects it.
      [[ $((i + 1)) -ge $n ]] || echo "STACK_STOPPED=$mark${nums[i+1]} cleanup"
      break
    fi
  done
  emit_landed
  echo "STACK_COMPLETE=$([[ ${#landed[@]} -eq $n ]] && echo 1 || echo 0)"
  echo "MERGE_SHA=$merge_sha"
  [[ ${#landed[@]} -gt 0 ]] || return 0
  echo "CLEANUP=${cleanup:-ok}"
  [[ -z "$cleanup_detail" ]] || echo "CLEANUP_DETAIL=$cleanup_detail"
}

land_atomic() {
  local default=$1 i n=${#nums[@]} out rc view flag state merge_sha="" url branch err
  local -a branches=() states=() views=()

  if [[ $link -eq 1 ]]; then
    local link_args=(link ${repo_args[@]+"${repo_args[@]}"})
    [[ $allow_others -eq 0 ]] || link_args+=(--allow-others)
    rc=0
    out=$(bash "$here/stack.sh" "${link_args[@]}") || rc=$?
    case "$rc" in
      0)  stack_number=$(kv NATIVE_STACK_NUMBER "$out") ;;
      66) echo "CONFIRM_OTHERS=$(kv CONFIRM_OTHERS "$out")"; exit 66 ;;
      *)  die "could not link the stack: $(kv STACK_ERROR "$out")" "$([[ "$(kv STACK_AUTH "$out")" == 1 ]] && echo auth)" ;;
    esac
    [[ -n "$stack_number" ]] || die "linked the stack, but GitHub reported no stack number"
  fi

  # `gh stack merge` has no head guard, so each head is checked right before it.
  for ((i = 0; i < n; i++)); do
    view=$(gh pr view "${nums[i]}" --json headRefOid,state,headRefName 2>&1) || die "could not read #${nums[i]}: $view"
    [[ "$(jq -r '.state' <<<"$view")" == OPEN ]] || die "#${nums[i]} is no longer open"
    [[ "$(jq -r '.headRefOid' <<<"$view")" == "${shas[i]}" ]] \
      || die "#${nums[i]} has a new head since the gates were read; re-run the plan"
    branches+=("$(jq -r '.headRefName' <<<"$view")")
  done

  case "$method:$squash" in
    merge:0)  flag=--merge ;;
    rebase:0) flag=--rebase ;;
    *:1)      flag=--squash ;;
    *) die "--method must be merge, rebase, or squash on GitHub, got: $method" "" 64 ;;
  esac
  out=$(gh stack merge "$stack_number" --yes "$flag" 2>&1) || die "gh stack merge refused: $(tail -1 <<<"$out")" "" 70

  for ((i = 0; i < n; i++)); do
    view=$(gh pr view "${nums[i]}" --json url,title,state,mergedAt,mergeCommit 2>&1) \
      || die "merged, but could not read #${nums[i]} back: $view" "" 70
    states+=("$(jq -r '.state' <<<"$view")")
    views+=("$view")
  done
  if [[ " ${states[*]} " != *" MERGED "* ]]; then
    echo "STACK_QUEUED=1"
    echo "STACK_COMPLETE=0"
    return 0
  fi
  for ((i = 0; i < n; i++)); do
    [[ "${states[i]}" == MERGED ]] || die "the stack merge reported success, but #${nums[i]} is ${states[i]}" "" 70
  done

  for ((i = 0; i < n; i++)); do
    view=${views[i]}
    url=$(jq -r '.url' <<<"$view")
    merge_sha=$(jq -r '.mergeCommit.oid // ""' <<<"$view")
    landed+=("#${nums[i]}")
    echo "STACK_LANDED_CR=#${nums[i]} $merge_sha $url"
    bash "$here/announce.sh" cr.merged "uri=$url" "title=$(jq -r '.title' <<<"$view")" \
      "merged_at=$(jq -r '.mergedAt' <<<"$view")" "sha=$merge_sha"
  done
  emit_landed
  echo "STACK_COMPLETE=1"
  echo "MERGE_SHA=$merge_sha"

  incomplete() { echo "CLEANUP=incomplete"; echo "CLEANUP_DETAIL=$1"; exit 0; }
  for branch in "${branches[@]}"; do
    if git ls-remote --exit-code --heads origin "$branch" >/dev/null 2>&1; then
      err=$(gh api -X DELETE "repos/{owner}/{repo}/git/refs/heads/$branch" 2>&1) \
        || incomplete "could not delete $branch on origin: $(head -1 <<<"$err")"
    fi
  done
  err=$(git checkout --quiet "$default" 2>&1) || incomplete "could not check out $default: $err"
  err=$(git pull --quiet --ff-only 2>&1)      || incomplete "could not fast-forward $default: $err"
  for branch in "${branches[@]}"; do
    git show-ref --verify --quiet "refs/heads/$branch" || continue
    if ! err=$(git branch -d "$branch" 2>&1); then
      # A squash or a rebase lands each PR under new SHAs; GitHub has just
      # confirmed the merge, which is the evidence -d asks for.
      [[ "$squash" == 1 || "$method" == rebase ]] || incomplete "git branch -d refused $branch: $err"
      err=$(git branch -D "$branch" 2>&1) || incomplete "could not delete $branch: $err"
    fi
  done
  echo "CLEANUP=ok"
}

case "$cmd" in
  plan) cmd_plan ;;
  land) cmd_land ;;
esac
