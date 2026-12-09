#!/usr/bin/env bash
# Gather the facts a release decision rests on, in one pass, so the skill spends
# its turn on judgment (which version, what the notes say) rather than on shell
# archaeology. Prints a KEY=value block on stdout.
#
# The load-bearing output is RELEASE_MODEL: who owns the version bump. Getting it
# wrong is the expensive mistake in a release — hand-editing a manifest whose CI
# workflow also bumps it lands two conflicting commits, and the collision only
# shows up after the release is already published.
#
# Why a script (not skill prose): every fact here is a deterministic read of the
# tree, the git history, and the CI config. Detecting the model by grep is also
# the part a prompt gets subtly wrong — `jobs:\n  release:` and
# `on:\n  release:` are the same two-space-indented `release:` line, so the
# distinction needs a real look at which block it sits in, not a pattern match.
#
# Output lines (KEY=value, read from stdout):
#   RELEASE_MODEL=<model>              who owns the bump — see the table below
#   RELEASE_FORGE=<github|gitlab|none>
#   RELEASE_WORKFLOW=<path>            the release/tag/dispatch-triggered CI file
#                                      (the model's evidence)
#   RELEASE_DISPATCH_INPUTS=<a,b>      inputs that workflow declares (dispatch only)
#   RELEASE_DISPATCH_BUMP_INPUT=<name> the one carrying the semver level, so the
#                                      dispatch passes it by the workflow's own name
#   RELEASE_PUBLISH_DOCS=<a,b>         repo docs that state how it publishes; the repo
#                                      is the authority, so read these before acting
#                                      on the inferred model
#   RELEASE_MANIFEST=<path>            the shipped version manifest (empty: none found)
#   RELEASE_MANIFEST_SOURCE=<path>     the canonical descriptor when the manifest is
#                                      generated from one — bump THIS, not the manifest
#   RELEASE_MANIFEST_REGEN=<cmd>       the command that regenerates the manifest
#   RELEASE_VERSION=<x.y.z>            the current version (empty: no manifest)
#   RELEASE_VERSION_BUMPS=<n>          commits that ever changed it — 0 means this repo
#                                      has never versioned, so bumping is a convention
#                                      decision for the author, not a mechanical step
#   RELEASE_BUMP_CONVENTION=<fold|standalone|mixed|none>
#                                      do prior bumps stand alone or ride the feature commit
#   RELEASE_LAST_REF=<ref>             what the last release shipped as
#   RELEASE_LAST_REF_KIND=<tag|bump-commit|root>
#   RELEASE_RANGE=<ref>..HEAD          the commit range that is shipping
#   RELEASE_COMMITS=<n>                commits in that range
#   RELEASE_CHANGELOG=<path>           (empty: none)
#   RELEASE_CHANGELOG_HAS_CURRENT=<0|1>  a section for RELEASE_VERSION already exists,
#                                      i.e. the current version looks already shipped
#   RELEASE_CHANGELOG_UNRELEASED=<0|1>   an Unreleased section is accruing notes
#   RELEASE_BRANCH=<branch>
#   RELEASE_DEFAULT_BRANCH=<branch>
#   RELEASE_ON_DEFAULT=<0|1>
#   RELEASE_UPSTREAM=<ref>             tracking branch (empty: none)
#   RELEASE_UNPUSHED=<n>               commits ahead of upstream
#   RELEASE_BEHIND=<n>                 commits upstream has that HEAD lacks, read after
#                                      fetching it — work that landed on the remote
#                                      (a merged CR) is shipping too, so >0 means pull
#                                      before reading the range
#   RELEASE_FETCH=<ok|failed|none>     whether that fetch reached the remote; on
#                                      `failed` RELEASE_BEHIND is as of the last fetch,
#                                      and `none` means there is no upstream to fetch
#   RELEASE_DIRTY=<0|1>                uncommitted changes present
#   RELEASE_NOTES_PATH=<path>          a unique path to write the drafted notes to
#                                      (not created — the caller writes it)
#   RELEASE_NOTES_BASELINE=<path>      an empty file, the left-hand side of the notes
#                                      review; only for the models that publish the
#                                      notes as a release body, empty otherwise
#   RESOLVED_VIA=<repo|cwd>
#
# Models, in detection precedence — the first that matches wins:
#   release-triggered    CI fires on a published release and owns the bump. Publish
#                        with `gh release create`; never hand-edit the manifest.
#   tag-triggered        CI fires on a tag push and owns the publish.
#   dispatch-triggered   a release workflow run by hand owns the bump. Publish by
#                        dispatching it with the level; never hand-edit the manifest.
#   bump-commit          no release CI; a version manifest exists, so the bump is a
#                        commit in this repo.
#   no-version-artifact  no manifest at all (IaC, docs, a content repo) — the merge
#                        already was the release.
#
# Modes:
#   release-recon.sh                    the cwd repo
#   release-recon.sh --repo <path>      a checkout other than the cwd repo

set -euo pipefail

# shellcheck source=lib/resolve-context.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/resolve-context.sh"
# shellcheck source=lib/tmpfile.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/tmpfile.sh"

CTX_REPO=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo)     CTX_REPO="${2:?--repo needs a path}"; shift 2 ;;
    *) echo "release-recon.sh: unknown argument: $1" >&2; exit 64 ;;
  esac
done

ctx_resolve_repo

detect_forge() {
  local url
  url=$(git remote get-url origin 2>/dev/null || true)
  case "$url" in
    *github.com*) echo "github" ;;
    *gitlab*)     echo "gitlab" ;;
    *)            echo "" ;;
  esac
}

# Read a version out of a manifest's *content* (stdin), dispatching on the path's
# shape. Emits nothing when the file carries no version it recognizes, so a
# caller distinguishes "no version here" from a value.
extract_version() {
  local path="$1" base
  base=$(basename "$path")
  case "$base" in
    *.json)
      jq -r '.version // empty' 2>/dev/null || true ;;
    *.yml|*.yaml)
      sed -n 's/^version:[[:space:]]*["'\'']\{0,1\}\([^"'\''[:space:]]\{1,\}\).*/\1/p' | head -1 ;;
    *.toml)
      sed -n 's/^version[[:space:]]*=[[:space:]]*["'\'']\([^"'\'']*\).*/\1/p' | head -1 ;;
    *.psd1)
      sed -n 's/.*ModuleVersion[[:space:]]*=[[:space:]]*["'\'']\([^"'\'']*\).*/\1/p' | head -1 ;;
    *.csproj)
      sed -n 's|.*<Version>\([^<]*\)</Version>.*|\1|p' | head -1 ;;
    setup.cfg)
      sed -n 's/^version[[:space:]]*=[[:space:]]*\(.*\)/\1/p' | head -1 | tr -d '[:space:]' ;;
    VERSION|version.txt)
      head -1 | tr -d '[:space:]' ;;
    *) true ;;
  esac
}

version_in_tree() {
  local path="$1" content
  [[ -f "$path" ]] || return 0
  content=$(<"$path")
  extract_version "$path" <<<"$content"
}

version_at_ref() {
  local ref="$1" path="$2" content
  content=$(git show "$ref:$path" 2>/dev/null) || return 0
  extract_version "$path" <<<"$content"
}

# --- The version manifest -----------------------------------------------------
# First match wins. A plugin manifest outranks an auxiliary package.json: the
# host keys plugin updates off its version, so it is the one that ships. A plugin
# built for Codex alone carries `.codex-plugin/plugin.json`; one that ships both
# keeps the two in step, and the Claude one is read first.
find_manifest() {
  local c
  for c in .claude-plugin/plugin.json .codex-plugin/plugin.json package.json pyproject.toml Cargo.toml \
           setup.cfg VERSION version.txt; do
    [[ -f "$c" ]] || continue
    if [[ "$c" == .codex-plugin/plugin.json && -z "$(version_in_tree "$c")" && -z "$(find_manifest_source "$c")" ]]; then
      continue
    fi
    echo "$c"
    return
  done
  for c in ./*.psd1 ./*.csproj; do
    [[ -f "$c" ]] && { echo "${c#./}"; return; }
  done
}

# A manifest can be *generated* from a canonical descriptor, in which case
# editing the manifest drifts it from its source and a sync check rejects the
# commit. Treat a root descriptor carrying its own `version:` as that source.
find_manifest_source() {
  local manifest="$1" c
  case "$manifest" in
    .claude-plugin/plugin.json|.codex-plugin/plugin.json) ;;
    *) return 0 ;;
  esac
  for c in plugin.yml plugin.yaml; do
    [[ -f "$c" ]] || continue
    [[ -n "$(version_in_tree "$c")" ]] && { echo "$c"; return; }
  done
}

# The regeneration command, when a justfile recipe runs one. Matching on the
# recipe body (not its name) is what makes this work across naming choices.
find_regen_cmd() {
  [[ -f justfile ]] || return 0
  awk '
    /^[a-zA-Z0-9_-]+:/ { recipe = $0; sub(/:.*/, "", recipe); next }
    /^[[:space:]]+/ && recipe != "" && /plugin-json/ { print "just " recipe; exit }
  ' justfile
}

manifest=$(find_manifest || true)
manifest_source=""
regen_cmd=""
version=""
if [[ -n "$manifest" ]]; then
  manifest_source=$(find_manifest_source "$manifest" || true)
  regen_cmd=$(find_regen_cmd || true)
  # The source is the version of record when one exists — it is what a bump edits.
  version=$(version_in_tree "${manifest_source:-$manifest}")
fi

# --- The release model --------------------------------------------------------
# Which block a `release:` line sits in decides the model, and `jobs:` blocks
# hold `release:` job names at the same indent as `on:` blocks hold the trigger.
# So walk the top-level keys and only look inside `on:`.
#
# Precedence within one file is release > tags > dispatch: a release workflow
# that also carries `workflow_dispatch:` as a manual escape hatch is still
# release-triggered, and reading it as dispatched would describe the hatch
# rather than how the repo actually publishes.
workflow_trigger() {
  awk '
    # A top-level key (column 0, not a comment) opens a new block.
    /^[^[:space:]#]/ {
      on_block = ($0 ~ /^("on"|'"'"'on'"'"'|on)[[:space:]]*:/)
      # `on: release` and `on: [push, release]` name the events on the key line
      # itself. A tag filter needs a block, so only the two events read here.
      if (on_block) {
        v = $0; sub(/^[^:]*:/, "", v); sub(/#.*/, "", v); gsub(/[][ \t"'"'"']/, "", v)
        n = split(v, ev, ",")
        for (i = 1; i <= n; i++) {
          if (ev[i] == "release") r = 1
          if (ev[i] == "workflow_dispatch") d = 1
        }
      }
      next
    }
    !on_block { next }
    /^[[:space:]]+release[[:space:]]*:/ { r = 1 }
    /^[[:space:]]+tags([[:space:]]*:|-ignore)/ { t = 1 }
    /^[[:space:]]+workflow_dispatch[[:space:]]*:/ { d = 1 }
    END { if (r) print "release"; else if (t) print "tags"; else if (d) print "dispatch" }
  ' "$1"
}

# The names of the inputs a `workflow_dispatch` trigger declares, one per line.
# Walks by indentation rather than matching key names, because an input may be
# called anything — which is the whole reason the caller has to be told.
dispatch_inputs() {
  awk '
    /^[^[:space:]#]/ { on_block = ($0 ~ /^("on"|'"'"'on'"'"'|on)[[:space:]]*:/); wd = 0; inp = 0; next }
    !on_block { next }
    /^[[:space:]]*$/ { next }
    /^[[:space:]]*#/ { next }
    {
      match($0, /^[ ]*/); ind = RLENGTH
      if ($0 ~ /^[[:space:]]+workflow_dispatch[[:space:]]*:/) { wd = 1; wdind = ind; inp = 0; next }
      if (!wd) next
      if (ind <= wdind) { wd = 0; inp = 0; next }
      if ($0 ~ /^[[:space:]]+inputs[[:space:]]*:/) { inp = 1; inpind = ind; next }
      if (!inp) next
      if (ind <= inpind) { inp = 0; next }
      if (!nameind || ind < nameind) nameind = ind
      if (ind == nameind && $0 ~ /^[[:space:]]*[A-Za-z_][A-Za-z0-9_-]*[[:space:]]*:/) {
        k = $0; sub(/^[[:space:]]*/, "", k); sub(/[[:space:]]*:.*/, "", k); print k
      }
    }
  ' "$1"
}

# A workflow's name and file name are matched case-insensitively below. `${1,,}`
# would do this in one expansion, but it is bash 4.0+ and macOS ships 3.2, where
# it is a parse error rather than a fallback.
lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# Whether a dispatched workflow is the repo's *release* workflow. `release:` and
# `tags:` are release triggers by construction; `workflow_dispatch:` is not —
# it is the ordinary manual-run hatch, and most workflows in a repo carry one.
# Matching it alone would name whichever workflow file sorted first, so a second
# signal is required: the workflow identifies itself as a release, or it takes
# the input a release-by-dispatch needs.
dispatch_publishes() {
  local f="$1" base name
  base=$(basename "$f"); base="${base%.*}"
  if [[ "$(lower "$base")" == *releas* || "$(lower "$base")" == *publish* ]]; then
    return 0
  fi
  name=$(sed -n 's/^name:[[:space:]]*//p' "$f" | head -1)
  if [[ "$(lower "$name")" == *releas* || "$(lower "$name")" == *publish* ]]; then
    return 0
  fi
  [[ -n "$(bump_input_of "$f")" ]]
}

# The declared input that carries the semver level, so the skill dispatches with
# the name the workflow actually uses instead of guessing `bump`.
bump_input_of() {
  local i
  while read -r i; do
    [[ -n "$i" ]] || continue
    case "$(lower "$i")" in
      bump|level|bump_level|bump-level|release_type|release-type) echo "$i"; return ;;
      # `version` as often takes the exact version (`1.2.3`) as a level, and
      # dispatching `version=minor` into one of those fails the release. It is
      # the level input only where its own options offer the levels.
      version|semver)
        if input_block "$1" "$i" | grep -qE '(^|[^[:alnum:]])(patch|minor|major)([^[:alnum:]]|$)'; then
          echo "$i"; return
        fi ;;
    esac
  done < <(dispatch_inputs "$1")
}

# The lines under one workflow_dispatch input's key, up to the next key at its
# indentation or shallower.
input_block() {
  awk -v want="$2" '
    /^[[:space:]]*$/ { next }
    {
      match($0, /^[ ]*/); ind = RLENGTH
      k = $0; sub(/^[[:space:]]*/, "", k); sub(/[[:space:]]*:.*/, "", k)
      if (inblk && ind <= blkind) exit
      if (inblk) { print; next }
      if (k == want && $0 ~ /:[[:space:]]*$/) { inblk = 1; blkind = ind }
    }
  ' "$1"
}

# Whether .gitlab-ci.yml gates a job on a tag. A rule is a list item carrying an
# `if:` key, wherever the list sits, so a rule list shared through an anchor
# counts; `only:` names `tags` as a ref or a `$CI_COMMIT_TAG` variable expression.
# Each `if:` is read for polarity term by term: `$CI_COMMIT_TAG == null` and a
# rule ending `when: never` keep tags out. `except:` only ever excludes. A
# comment, a script line, or a variable naming the tag is not a gate.
gitlab_tag_gated() {
  awk '
    function unquote(s) {
      if (s ~ /^".*"$/ || s ~ /^'"'"'.*'"'"'$/) s = substr(s, 2, length(s) - 2)
      return s
    }
    function tag_positive(expr,   n, terms, i, t, op, at, other, empty) {
      n = split(unquote(expr), terms, /&&|\|\|/)
      for (i = 1; i <= n; i++) {
        t = terms[i]; gsub(/[()[:space:]]/, "", t)
        if (t !~ /[$][{]?CI_COMMIT_TAG([^A-Za-z0-9_]|$)/) continue
        if (t ~ /!~/) continue
        if (t ~ /=~/) return 1
        if (t !~ /==|!=/) return 1
        op = (t ~ /==/) ? "==" : "!="
        at = index(t, op)
        other = substr(t, 1, at - 1)
        if (other ~ /CI_COMMIT_TAG/) other = substr(t, at + 2)
        empty = (other == "null" || other == "\"\"" || other == "'"'"''"'"'")
        if ((op == "==" && !empty) || (op == "!=" && empty)) return 1
      }
      return 0
    }
    function names_tags(v,   n, el, i) {
      gsub(/[][ \t"'"'"']/, "", v)
      n = split(v, el, ",")
      for (i = 1; i <= n; i++) if (el[i] == "tags") return 1
      return 0
    }
    function pop() {
      if (cond[sp] != "" && unquote(when[sp]) != "never" && tag_positive(cond[sp])) found = 1
      sp--
    }
    function rule_key(kv) {
      if (kv ~ /^if:/)   { sub(/^if:[[:space:]]*/, "", kv);   cond[sp] = kv }
      if (kv ~ /^when:/) { sub(/^when:[[:space:]]*/, "", kv); when[sp] = kv }
    }
    /^[[:space:]]*(#|$)/ { next }
    {
      line = $0; sub(/[[:space:]]+#.*$/, "", line)
      match(line, /^ */); ind = RLENGTH
      body = substr(line, ind + 1)
      dash = (body ~ /^-([[:space:]]|$)/)

      if (only && (ind < only_ind || (ind == only_ind && !dash))) only = 0
      if (only) {
        v = body; sub(/^-[[:space:]]*/, "", v); sub(/^(refs|variables):[[:space:]]*/, "", v)
        if (names_tags(v) || tag_positive(v)) found = 1
      }
      if (body ~ /^only:/) {
        v = body; sub(/^only:[[:space:]]*/, "", v)
        if (v == "") { only = 1; only_ind = ind } else if (names_tags(v)) found = 1
      }

      while (sp > 0 && ind <= dind[sp]) pop()
      if (dash) {
        rest = body; sub(/^-[[:space:]]*/, "", rest)
        sp++; dind[sp] = ind; kind[sp] = ind + length(body) - length(rest)
        cond[sp] = ""; when[sp] = ""
        rule_key(rest)
      } else if (sp > 0 && ind == kind[sp]) {
        rule_key(body)
      }
    }
    END { while (sp > 0) pop(); exit !found }
  ' "$1"
}

detect_ci_model() {
  local f trigger tag_workflow="" dispatch_workflow=""
  for f in .github/workflows/*.yml .github/workflows/*.yaml; do
    [[ -f "$f" ]] || continue
    trigger=$(workflow_trigger "$f")
    case "$trigger" in
      release)  echo "release-triggered $f"; return ;;
      tags)     [[ -n "$tag_workflow" ]] || tag_workflow="$f" ;;
      dispatch) if [[ -z "$dispatch_workflow" ]] && dispatch_publishes "$f"; then
                  dispatch_workflow="$f"
                fi ;;
    esac
  done
  if [[ -n "$tag_workflow" ]]; then
    echo "tag-triggered $tag_workflow"
    return
  fi
  if [[ -n "$dispatch_workflow" ]]; then
    echo "dispatch-triggered $dispatch_workflow"
    return
  fi
  # GitLab has no release-published event; a tag-gated pipeline is the shape.
  if [[ -f .gitlab-ci.yml ]] && gitlab_tag_gated .gitlab-ci.yml; then
    echo "tag-triggered .gitlab-ci.yml"
  fi
}

read -r ci_model workflow <<<"$(detect_ci_model || true)"
ci_model="${ci_model:-}"
workflow="${workflow:-}"

if [[ -n "$ci_model" ]]; then
  model="$ci_model"
elif [[ -n "$manifest" ]]; then
  model="bump-commit"
else
  model="no-version-artifact"
fi

# --- Version history: has this repo ever bumped, and how does it commit it? ---
# Walk the commits that touched the version file, newest first, and keep the ones
# where the value actually moved — a commit can touch the manifest without
# bumping it. The newest such commit is the de facto last release when no tag
# anchors one.
version_file="${manifest_source:-$manifest}"
bump_count=0
bump_commit=""
fold=0
standalone=0

if [[ -n "$version_file" ]]; then
  while read -r sha; do
    [[ -n "$sha" ]] || continue
    at=$(version_at_ref "$sha" "$version_file")
    before=$(version_at_ref "$sha^" "$version_file" 2>/dev/null || true)
    [[ "$at" == "$before" ]] && continue
    bump_count=$(( bump_count + 1 ))
    [[ -n "$bump_commit" ]] || bump_commit="$sha"

    # Bookkeeping-only means the bump stood alone; anything else means it rode
    # along with real work.
    others=$(git show --name-only --format= "$sha" | grep -vE \
      "^($version_file|$manifest|CHANGELOG(\.md)?|STATUS\.md|docs/|.*\.lock|package-lock\.json)$" || true)
    if [[ -z "$others" ]]; then
      standalone=$(( standalone + 1 ))
    else
      fold=$(( fold + 1 ))
    fi
  done < <(git log --format=%H -n 40 -- "$version_file" 2>/dev/null || true)
fi

if   (( standalone > 0 && fold > 0 )); then convention="mixed"
elif (( standalone > 0 ));            then convention="standalone"
elif (( fold > 0 ));                  then convention="fold"
else                                       convention="none"
fi

# --- What the remote has that this clone doesn't ------------------------------
# Fetched before the range is read: a CR merged on the forge lands on the remote,
# not here, so a clone that hasn't pulled reads zero commits since the last tag and
# would report nothing to release. The fetch also follows the tags that point into
# what it brings down, so a release tagged elsewhere moves the anchor too.
upstream=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)
fetch_state="none"
behind=0
if [[ -n "$upstream" ]]; then
  # A branch tracking another local branch (remote `.`) has nothing to fetch.
  upstream_remote=$(git config "branch.$(git rev-parse --abbrev-ref HEAD).remote" 2>/dev/null || true)
  if [[ -n "$upstream_remote" && "$upstream_remote" != "." ]]; then
    fetch_state="failed"
    if GIT_TERMINAL_PROMPT=0 git fetch --quiet "$upstream_remote" >/dev/null 2>&1; then
      fetch_state="ok"
    fi
  fi
  behind=$(git rev-list --count "HEAD..$upstream" 2>/dev/null || echo 0)
fi

# --- What is shipping ---------------------------------------------------------
latest_tag=$(git tag --list --sort=-v:refname 2>/dev/null \
             | grep -E '^v?[0-9]+\.[0-9]+' | head -1 || true)
if [[ -n "$latest_tag" ]]; then
  last_ref="$latest_tag"; last_kind="tag"
elif [[ -n "$bump_commit" ]]; then
  last_ref="$bump_commit"; last_kind="bump-commit"
else
  last_ref=$(git rev-list --max-parents=0 HEAD 2>/dev/null | tail -1 || true)
  last_kind="root"
fi

commits=0
[[ -n "$last_ref" ]] && commits=$(git rev-list --count "$last_ref..HEAD" 2>/dev/null || echo 0)

changelog=""
for c in CHANGELOG.md CHANGELOG; do
  [[ -f "$c" ]] && { changelog="$c"; break; }
done
has_current=0
unreleased=0
if [[ -n "$changelog" ]]; then
  if [[ -n "$version" ]] \
     && grep -qE "^#+[[:space:]]*\[?v?${version//./\\.}\]?([[:space:]]|$|\])" "$changelog"; then
    has_current=1
  fi
  grep -qiE '^#+[[:space:]]*\[?unreleased' "$changelog" && unreleased=1
fi

branch=$(git rev-parse --abbrev-ref HEAD)
# A repo with no remote yet still has a default branch to release from.
if ! default_branch=$(anchor_default_branch); then
  for c in main master; do
    git show-ref --verify --quiet "refs/heads/$c" && { default_branch="$c"; break; }
  done
fi
on_default=0
[[ "$branch" == "$default_branch" ]] && on_default=1

unpushed=0
[[ -n "$upstream" ]] && unpushed=$(git rev-list --count "$upstream..HEAD" 2>/dev/null || echo 0)

dirty=0
[[ -n "$(git status --porcelain)" ]] && dirty=1

# Notes paths, supplied here so the skill reads them rather than minting its own.
# The baseline is the left-hand side of the notes review, which only the models
# that publish the notes as a release body run — on bump-commit the notes are
# reviewed as part of the commit instead.
notes_path=$(anchor_tmpfile release-notes)
notes_baseline=""
case "$model" in
  release-triggered|tag-triggered)
    notes_baseline=$(anchor_tmpfile release-notes-baseline)
    : > "$notes_baseline"
    ;;
esac

# --- The dispatched workflow's own interface ----------------------------------
# Only meaningful on `dispatch-triggered`: the skill has to supply the level as
# an input, and the workflow names that input, not this script.
dispatch_inputs_csv=""
dispatch_bump_input=""
if [[ "$model" == "dispatch-triggered" && -n "$workflow" ]]; then
  while read -r input; do
    [[ -n "$input" ]] || continue
    dispatch_inputs_csv+="${dispatch_inputs_csv:+,}$input"
  done < <(dispatch_inputs "$workflow")
  dispatch_bump_input=$(bump_input_of "$workflow")
fi

# --- What the repo says about publishing --------------------------------------
# A repo is the authority on how it releases; inference from CI triggers is the
# fallback for one that says nothing. Naming the docs is the deterministic half —
# reading what they say is the skill's.
publish_docs=""
for d in AGENTS.md CONTRIBUTING.md; do
  [[ -f "$d" ]] || continue
  grep -qiE '(^#+[[:space:]].*(releas|publish))|(releases?[[:space:]]+(are|is)([[:space:]]|$))' "$d" \
    || continue
  publish_docs+="${publish_docs:+,}$d"
done

echo "RELEASE_MODEL=$model"
echo "RELEASE_FORGE=$(detect_forge || true)"
echo "RELEASE_WORKFLOW=$workflow"
echo "RELEASE_DISPATCH_INPUTS=$dispatch_inputs_csv"
echo "RELEASE_DISPATCH_BUMP_INPUT=$dispatch_bump_input"
echo "RELEASE_PUBLISH_DOCS=$publish_docs"
echo "RELEASE_MANIFEST=$manifest"
echo "RELEASE_MANIFEST_SOURCE=$manifest_source"
echo "RELEASE_MANIFEST_REGEN=$regen_cmd"
echo "RELEASE_VERSION=$version"
echo "RELEASE_VERSION_BUMPS=$bump_count"
echo "RELEASE_BUMP_CONVENTION=$convention"
echo "RELEASE_LAST_REF=$last_ref"
echo "RELEASE_LAST_REF_KIND=$last_kind"
echo "RELEASE_RANGE=$last_ref..HEAD"
echo "RELEASE_COMMITS=$commits"
echo "RELEASE_CHANGELOG=$changelog"
echo "RELEASE_CHANGELOG_HAS_CURRENT=$has_current"
echo "RELEASE_CHANGELOG_UNRELEASED=$unreleased"
echo "RELEASE_BRANCH=$branch"
echo "RELEASE_DEFAULT_BRANCH=$default_branch"
echo "RELEASE_ON_DEFAULT=$on_default"
echo "RELEASE_UPSTREAM=$upstream"
echo "RELEASE_UNPUSHED=$unpushed"
echo "RELEASE_BEHIND=$behind"
echo "RELEASE_FETCH=$fetch_state"
echo "RELEASE_DIRTY=$dirty"
echo "RELEASE_NOTES_PATH=$notes_path"
echo "RELEASE_NOTES_BASELINE=$notes_baseline"
echo "RESOLVED_VIA=$RESOLVED_VIA"
