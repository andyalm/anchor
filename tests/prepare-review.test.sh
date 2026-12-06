#!/usr/bin/env bash
# Functional test for scripts/prepare-review.sh's CR resolution,
# DELETE_BRANCH_ON_MERGE, and TEMPLATE_* keys.
#
# The resolution half covers which CR the branch-inferred lookup will adopt.
# Neither CLI filters that lookup by state, so a reused branch name resolves to
# whatever CR used it last; only an open one is this run's target. The stub
# fixtures carry `state` because the real CLIs do — `gh pr view --json state`
# answers OPEN/CLOSED/MERGED and `glab mr view` answers
# opened/closed/merged/locked — so a fixture omitting it would let the script's
# read come back empty while the assertions still passed.
#
# The template half covers the resolution order — project setting, repo-local
# files, the forge's inherited templates, then anchor.cr.templateRepo — and the
# deterministic pick within a level. Both are places where "whatever came back
# first" was the old behavior, and neither forge answers the same way: GitLab
# resolves the whole hierarchy through one templates endpoint, while GitHub has
# only the owner's `.github` repo behind the six repo-local paths.
#
# The key exists because the two forges carry the preference in different places:
# GitLab takes `remove_source_branch` per MR (so the create call sets it), while
# GitHub has no per-PR field at all — only the repo-wide `deleteBranchOnMerge`.
# A GitHub PR anchor opens therefore carries no preference, and the branch
# survives any merge that doesn't pass `--delete-branch`. The script reports the
# fact so the skill can name it instead of the user discovering the leftover
# branch after the merge.
#
# Drives the real script against a local bare remote and stub `gh` / `glab`
# binaries. The remote path embeds `github.com` / `gitlab.com` as a directory
# component because forge detection matches on the origin URL, and a rewrite via
# `url.<x>.insteadOf` doesn't work — `git remote get-url` reports the rewritten
# path, which would read as no forge at all.
set -euo pipefail

# Hermetic: ignore the user's global/system git config (hooks, templates, a
# global anchor.* key) so the test's behavior doesn't depend on the environment.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
prepare_review_sh="$here/../scripts/prepare-review.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
ok()   { echo "ok - $*"; }

work="$(mktemp -d "${TMPDIR:-/tmp}/anchor-prepare-review-test.XXXXXX")"
cleanup() { rm -rf "$work"; }
trap cleanup EXIT

bin="$work/bin"
mkdir -p "$bin"

# --- stub gh: serves $CR_JSON (empty file == no PR open), installs
# --- $CR_AFTER_CREATE on `pr create`, and reports the repo-wide branch-deletion
# --- setting from $DELETE_ON_MERGE (`true` / `false` / `error` to fail the read).
cat > "$bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'gh %s\n' "$*" >> "$CALL_LOG"
case "${1:-}" in
  --version) echo "gh version ${GH_VERSION:-2.104.0} (2026-11-12)" ;;
  pr)
    case "${2:-}" in
      view)   [[ -s "$CR_JSON" ]] || exit 1; cat "$CR_JSON" ;;
      list)   [[ "${CR_LIST_FAIL:-0}" == 1 ]] && { echo "stub gh: HTTP 401" >&2; exit 1; }
              if [[ -s "$CR_LIST" ]]; then cat "$CR_LIST"; else echo '[]'; fi ;;
      create) cp "$CR_AFTER_CREATE" "$CR_JSON"
              echo "https://github.com/example/repo/pull/7" ;;
      edit)   while [[ $# -gt 0 && "$1" != --body-file ]]; do shift; done
              cp "$2" "$WRITTEN_BODY" ;;
      *) echo "stub gh: unhandled pr subcommand: ${2:-}" >&2; exit 1 ;;
    esac ;;
  repo)
    case "${2:-}" in
      view) if [[ "$*" == *owner* ]]; then echo "$GH_OWNER"; exit 0; fi
            [[ "$DELETE_ON_MERGE" == error ]] && { echo "stub gh: repo view failed" >&2; exit 1; }
            printf '{"deleteBranchOnMerge":%s}\n' "$DELETE_ON_MERGE" ;;
      *) echo "stub gh: unhandled repo subcommand: ${2:-}" >&2; exit 1 ;;
    esac ;;
  # Contents API backed by $GH_REMOTE/<owner>/<repo>/<path>: a missing repo dir
  # is the 404 that ends the inherited lookup, and a directory path lists its
  # files the way `--jq '.[] | .name'` would.
  api)
    path="${2#repos/}"
    repo="${path%%/contents/*}"
    [[ -d "$GH_REMOTE/$repo" ]] || { echo "stub gh: 404 $repo" >&2; exit 1; }
    [[ "$path" == "$repo" ]] && { echo '{"full_name":"'"$repo"'"}'; exit 0; }
    target="$GH_REMOTE/$repo/${path#*/contents/}"
    if [[ -d "$target" ]]; then
      find "$target" -maxdepth 1 -type f -exec basename {} \; | sort
    elif [[ -f "$target" ]]; then
      cat "$target"
    else
      echo "stub gh: 404 $target" >&2; exit 1
    fi ;;
  *) echo "stub gh: unhandled command: ${1:-}" >&2; exit 1 ;;
esac
EOF

# --- stub glab: same contract on the MR side; `api user` serves the username the
# --- create call assigns to.
cat > "$bin/glab" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'glab %s\n' "$*" >> "$CALL_LOG"
case "${1:-}" in
  mr)
    case "${2:-}" in
      view)   [[ -s "$CR_JSON" ]] || exit 1; cat "$CR_JSON" ;;
      list)   [[ "${CR_LIST_FAIL:-0}" == 1 ]] && { echo "stub glab: 401" >&2; exit 1; }
              if [[ -s "$CR_LIST" ]]; then cat "$CR_LIST"; else echo '[]'; fi ;;
      create) cp "$CR_AFTER_CREATE" "$CR_JSON"
              echo "https://gitlab.com/example/repo/-/merge_requests/7" ;;
      *) echo "stub glab: unhandled mr subcommand: ${2:-}" >&2; exit 1 ;;
    esac ;;
  # Templates come from $GL_TPL_DIR/<project>/, one .md per template — the
  # listing endpoint derives from the directory and the named endpoint returns
  # its body. $GL_TPL_FAIL makes the listing fail the way a permission-gated
  # ancestor does, which has to fall through rather than error.
  api)
    case "${2:-}" in
      user) echo '{"username":"tester"}' ;;
      --method) [[ "${3:-}" == POST && "${4:-}" == projects/16529/uploads && "${5:-}" == --form ]] \
                  || { echo "stub glab: unhandled api upload: $*" >&2; exit 1; }
                printf '{"url":"/uploads/h/%s"}\n' "$(basename "${6#file=@}")" ;;
      -X) [[ "${3:-}" == PUT && "${4:-}" == projects/:fullpath/merge_requests/* ]] \
            || { echo "stub glab: unhandled api write: $*" >&2; exit 1; }
          cp "${6#description=@}" "$WRITTEN_BODY" ;;
      projects/:fullpath)
        printf '{"id":16529,"merge_requests_template":%s}\n' \
          "$([[ -n "${GL_MR_TEMPLATE_SETTING:-}" ]] && jq -Rs . <<<"$GL_MR_TEMPLATE_SETTING" || echo null)" ;;
      projects/*/templates/merge_requests)
        [[ "${GL_TPL_FAIL:-}" == 1 ]] && { echo "stub glab: 403" >&2; exit 1; }
        proj="${2#projects/}"; proj="${proj%%/templates/*}"; proj="${proj//[^[:alnum:]]/_}"
        dir="$GL_TPL_DIR/$proj"
        [[ -d "$dir" ]] || { echo '[]'; exit 0; }
        # $GL_TPL_DUP repeats the listing the way the endpoint does for a group's
        # file-template project, which sees its own templates twice.
        { find "$dir" -maxdepth 1 -name '*.md' -exec basename {} .md \;
          if [[ "${GL_TPL_DUP:-}" == 1 ]]; then
            find "$dir" -maxdepth 1 -name '*.md' -exec basename {} .md \;
          fi
        } | sort | jq -R '{key: ., name: .}' | jq -sc . ;;
      projects/*/templates/merge_requests/*)
        proj="${2#projects/}"; proj="${proj%%/templates/*}"; proj="${proj//[^[:alnum:]]/_}"
        name="${2##*/merge_requests/}"
        # The script percent-encodes the name for the path segment; template
        # names carry spaces, so decode before hitting the fixture.
        name=$(printf '%b' "${name//%/\\x}")
        file="$GL_TPL_DIR/$proj/$name.md"
        [[ -f "$file" ]] || { echo "stub glab: 404 $file" >&2; exit 1; }
        jq -Rs '{name: "'"$name"'", content: .}' < "$file" ;;
      *) echo "stub glab: unhandled api path: ${2:-}" >&2; exit 1 ;;
    esac ;;
  *) echo "stub glab: unhandled command: ${1:-}" >&2; exit 1 ;;
esac
EOF

chmod +x "$bin/gh" "$bin/glab"
export PATH="$bin:$PATH"

# Build a repo whose origin URL reads as <host>, on a pushed feature branch with
# one commit ahead of the default branch — the state the auto-open path needs.
# Echoes the repo path.
make_repo() {
  local host=$1 name=$2 remote repo
  remote="$work/remotes/$name/$host/example/repo.git"
  repo="$work/repos/$name"
  mkdir -p "$(dirname "$remote")" "$(dirname "$repo")"
  git init --quiet --bare "$remote"
  git init --quiet -b main "$repo"
  git -C "$repo" config user.email "test@example.com"
  git -C "$repo" config user.name "Test"
  git -C "$repo" config commit.gpgsign false
  printf 'seed\n' > "$repo/seed.txt"
  git -C "$repo" add -A
  git -C "$repo" commit --quiet -m "seed"
  git -C "$repo" remote add origin "$remote"
  git -C "$repo" push --quiet -u origin main
  git -C "$repo" remote set-head origin main
  git -C "$repo" checkout --quiet -b feat
  printf 'change\n' > "$repo/a.txt"
  git -C "$repo" add -A
  git -C "$repo" commit --quiet -m "Add a"
  git -C "$repo" push --quiet -u origin feat
  echo "$repo"
}

key() { sed -n "s/^$2=//p" <<<"$1"; }

export CALL_LOG="$work/calls.log"
export CR_JSON="$work/cr.json"
export CR_AFTER_CREATE="$work/cr-after-create.json"
export CR_LIST="$work/cr-list.json"
export WRITTEN_BODY="$work/written-body.md"
export DELETE_ON_MERGE=false
export GH_OWNER=example
export GH_REMOTE="$work/gh-remote"
export GL_TPL_DIR="$work/gl-templates"
export GL_MR_TEMPLATE_SETTING=""
export GL_TPL_FAIL=0

# The stubs key their template fixtures by the project token the script passes,
# with every non-alphanumeric character folded to `_` — so the current project
# (`:fullpath`) is `_fullpath`, and an `anchor.cr.templateRepo` of `grp/tpl`
# arrives percent-encoded as `grp%2Ftpl` and lands in `grp_2Ftpl`.
gl_templates() {
  local dir="$GL_TPL_DIR/${1//[^[:alnum:]]/_}" name
  shift
  mkdir -p "$dir"
  for name in "$@"; do printf 'body of %s\n' "$name" > "$dir/$name.md"; done
}

gh_remote_file() {
  local target="$GH_REMOTE/$1"
  mkdir -p "$(dirname "$target")"
  printf 'body of %s\n' "$1" > "$target"
}

# Add files to a repo and land them on the branch the CR head points at, so the
# template lookup runs against a clean tree in the `match` state.
add_files() {
  local repo=$1 rel
  shift
  for rel in "$@"; do
    mkdir -p "$repo/$(dirname "$rel")"
    printf 'template %s\n' "$rel" > "$repo/$rel"
  done
  git -C "$repo" add -A
  git -C "$repo" commit --quiet -m "Add templates"
  git -C "$repo" push --quiet origin HEAD
}

# A repo already carrying an open CR, so each template case reads a settled
# state rather than re-testing the auto-open path.
template_repo() {
  local host=$1 name=$2 repo
  shift 2
  repo="$(make_repo "$host" "$name")"
  [[ $# -gt 0 ]] && add_files "$repo" "$@"
  if [[ "$host" == github.com ]]; then
    gh_pr_json "$(git -C "$repo" rev-parse HEAD)"
  else
    glab_mr_json "$(git -C "$repo" rev-parse HEAD)" true false
  fi
  cp "$CR_AFTER_CREATE" "$CR_JSON"
  echo "$repo"
}

# gh_pr_json <head-sha> [state]   — state defaults to the open case.
gh_pr_json() {
  cat > "$CR_AFTER_CREATE" <<JSON
{"url":"https://github.com/example/repo/pull/7","number":7,"isDraft":true,
 "headRefOid":"$1","headRefName":"${CR_BRANCH:-feat}","body":"seeded body","state":"${2:-OPEN}"}
JSON
}

# glab_mr_json <head-sha> <should-remove> <force-remove> [state]
glab_mr_json() {
  cat > "$CR_AFTER_CREATE" <<JSON
{"web_url":"https://gitlab.com/example/repo/-/merge_requests/7","iid":7,"draft":true,
 "sha":"$1","source_branch":"${CR_BRANCH:-feat}","description":"seeded body","state":"${4:-opened}",
 "should_remove_source_branch":$2,"force_remove_source_branch":$3}
JSON
}

# The approved description --open publishes. The CR is opened last, so every
# create case below drives that mode rather than plain recon.
approved_body="$work/approved.md"
printf '## Context\n\napproved prose\n' > "$approved_body"
open_cr() { bash "$prepare_review_sh" --repo "$1" --open --title 'A change' --body-file "$approved_body"; }

# --- GitHub, repo setting off: the opened PR carries no preference -----------
repo="$(make_repo github.com gh-off)"
: > "$CR_JSON"
gh_pr_json "$(git -C "$repo" rev-parse HEAD)"
export DELETE_ON_MERGE=false
: > "$CALL_LOG"
out=$(open_cr "$repo")
[[ "$(key "$out" CR_CREATED)" == 1 ]] || fail "expected --open to open the PR; got: $out"
grep -q 'gh pr create .*--body-file' "$CALL_LOG" \
  || fail "the create must carry the approved body: $(cat "$CALL_LOG")"
grep -q 'gh pr create .*--title A change' "$CALL_LOG" \
  || fail "the create must carry the drafted title: $(cat "$CALL_LOG")"
[[ "$(key "$out" DELETE_BRANCH_ON_MERGE)" == false ]] \
  || fail "expected DELETE_BRANCH_ON_MERGE=false with the repo setting off; got: $(key "$out" DELETE_BRANCH_ON_MERGE)"
ok "GitHub with deleteBranchOnMerge off reports false"

# --- GitHub, repo setting on -------------------------------------------------
repo="$(make_repo github.com gh-on)"
: > "$CR_JSON"
gh_pr_json "$(git -C "$repo" rev-parse HEAD)"
export DELETE_ON_MERGE=true
out=$(open_cr "$repo")
[[ "$(key "$out" DELETE_BRANCH_ON_MERGE)" == true ]] \
  || fail "expected true with the repo setting on; got: $(key "$out" DELETE_BRANCH_ON_MERGE)"
ok "GitHub with deleteBranchOnMerge on reports true"

# --- GitHub, the setting read fails: unknown, never a silent false -----------
repo="$(make_repo github.com gh-err)"
: > "$CR_JSON"
gh_pr_json "$(git -C "$repo" rev-parse HEAD)"
export DELETE_ON_MERGE=error
out=$(open_cr "$repo")
[[ "$(key "$out" DELETE_BRANCH_ON_MERGE)" == unknown ]] \
  || fail "expected unknown when the setting read fails; got: $(key "$out" DELETE_BRANCH_ON_MERGE)"
ok "GitHub reports unknown when the repo-setting read fails"

# --- GitHub, the setting reads as null: unknown, and the block still lands ---
# A field GitHub answers as null (a permission that hides it, a schema change) is
# neither state. The whole KEY=value block has to survive it — the skill acts on
# the block, so a script that exits early takes the rest of the recon with it.
# Read here on the recon path, against a pre-existing PR, because that is the
# block with something left after the key to truncate.
repo="$(make_repo github.com gh-null)"
gh_pr_json "$(git -C "$repo" rev-parse HEAD)"
cp "$CR_AFTER_CREATE" "$CR_JSON"
export DELETE_ON_MERGE=null
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" DELETE_BRANCH_ON_MERGE)" == unknown ]] \
  || fail "expected unknown for a null setting; got: $(key "$out" DELETE_BRANCH_ON_MERGE)"
[[ -n "$(key "$out" ANCHOR_CONFIG)" ]] || fail "block truncated after the null setting: $out"
ok "GitHub reports unknown for a null setting without truncating the block"

# --- GitLab: the create call still sets the per-MR flag ----------------------
repo="$(make_repo gitlab.com gl-create)"
: > "$CR_JSON"
: > "$CALL_LOG"
glab_mr_json "$(git -C "$repo" rev-parse HEAD)" true false
out=$(open_cr "$repo")
[[ "$(key "$out" CR_CREATED)" == 1 ]] || fail "expected --open to open the MR; got: $out"
# The logged create spans lines because --description carries the body verbatim,
# so each flag is matched on its own rather than against one line.
grep -q 'glab mr create' "$CALL_LOG" || fail "no create call: $(cat "$CALL_LOG")"
grep -q -- '--remove-source-branch' "$CALL_LOG" \
  || fail "create call dropped --remove-source-branch: $(cat "$CALL_LOG")"
grep -q 'approved prose' "$CALL_LOG" \
  || fail "the create must carry the approved body: $(cat "$CALL_LOG")"
[[ "$(key "$out" DELETE_BRANCH_ON_MERGE)" == true ]] \
  || fail "expected true for an MR created with --remove-source-branch; got: $(key "$out" DELETE_BRANCH_ON_MERGE)"
ok "GitLab sets --remove-source-branch at create and reports true"

# --- GitLab, a pre-existing MR with the flag unset --------------------------
repo="$(make_repo gitlab.com gl-unset)"
glab_mr_json "$(git -C "$repo" rev-parse HEAD)" false false
cp "$CR_AFTER_CREATE" "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" CR_PREEXISTING)" == 1 ]] || fail "expected the MR to resolve as pre-existing; got: $out"
[[ "$(key "$out" DELETE_BRANCH_ON_MERGE)" == false ]] \
  || fail "expected false for an MR with the flag unset; got: $(key "$out" DELETE_BRANCH_ON_MERGE)"
ok "GitLab reports false for a pre-existing MR with the flag unset"

# --- GitLab, project settings force the removal -----------------------------
repo="$(make_repo gitlab.com gl-forced)"
glab_mr_json "$(git -C "$repo" rev-parse HEAD)" false true
cp "$CR_AFTER_CREATE" "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" DELETE_BRANCH_ON_MERGE)" == true ]] \
  || fail "expected true when force_remove_source_branch is set; got: $(key "$out" DELETE_BRANCH_ON_MERGE)"
ok "GitLab reports true when the project forces branch removal"

# --- No forge: nothing to report -------------------------------------------
repo="$(make_repo example.invalid no-forge)"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" FORGE)" == none ]] || fail "expected FORGE=none; got: $out"
[[ "$(key "$out" DELETE_BRANCH_ON_MERGE)" == unknown ]] \
  || fail "expected unknown with no forge; got: $(key "$out" DELETE_BRANCH_ON_MERGE)"
ok "no forge reports unknown"

# --- Template resolution ------------------------------------------------------

export GL_TPL_DUP=0
tpl_reset() { rm -rf "$GL_TPL_DIR" "$GH_REMOTE"; GL_MR_TEMPLATE_SETTING=""; GL_TPL_FAIL=0; GL_TPL_DUP=0; }

# --- GitLab: a repo-local template still beats an inherited one --------------
tpl_reset
gl_templates :fullpath default
repo="$(template_repo gitlab.com tpl-gl-local .gitlab/merge_request_templates/Merge_Request.md)"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" TEMPLATE_SOURCE)" == local ]] \
  || fail "expected the repo-local template to win; got: $(key "$out" TEMPLATE_SOURCE)"
[[ "$(key "$out" TEMPLATE_PATH)" == /*/.gitlab/merge_request_templates/Merge_Request.md ]] \
  || fail "expected an absolute local path; got: $(key "$out" TEMPLATE_PATH)"
ok "GitLab prefers a repo-local template over an inherited one"

# --- GitLab: no local template, so the inherited one resolves ----------------
tpl_reset
gl_templates :fullpath default
repo="$(template_repo gitlab.com tpl-gl-inherited)"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" TEMPLATE_SOURCE)" == inherited ]] \
  || fail "expected the inherited template; got: $(key "$out" TEMPLATE_SOURCE)"
grep -q 'body of default' "$(key "$out" TEMPLATE_PATH)" \
  || fail "inherited template body not fetched: $(cat "$(key "$out" TEMPLATE_PATH)")"
ok "GitLab resolves an inherited template when the repo ships none"

# --- GitLab: the project's own setting outranks every file source ------------
tpl_reset
GL_MR_TEMPLATE_SETTING="## From project settings"
repo="$(template_repo gitlab.com tpl-gl-setting .gitlab/merge_request_templates/default.md)"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" TEMPLATE_SOURCE)" == project-settings ]] \
  || fail "expected the project setting to win; got: $(key "$out" TEMPLATE_SOURCE)"
grep -q 'From project settings' "$(key "$out" TEMPLATE_PATH)" \
  || fail "project-settings body not written: $(key "$out" TEMPLATE_PATH)"
ok "GitLab prefers the project-settings template over file templates"

# --- A level holding several templates picks default.md, not glob order ------
tpl_reset
repo="$(template_repo gitlab.com tpl-gl-default \
  .gitlab/merge_request_templates/aaa.md \
  .gitlab/merge_request_templates/default.md \
  .gitlab/merge_request_templates/zzz.md)"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" TEMPLATE_PATH)" == /*/.gitlab/merge_request_templates/default.md ]] \
  || fail "expected default.md to win the level; got: $(key "$out" TEMPLATE_PATH)"
ok "default.md wins a level holding several templates"

# --- Several templates and no default: the author picks ----------------------
tpl_reset
repo="$(template_repo gitlab.com tpl-gl-ambiguous \
  .gitlab/merge_request_templates/hotfix.md \
  .gitlab/merge_request_templates/refactor.md)"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" TEMPLATE_SOURCE)" == ambiguous ]] \
  || fail "expected ambiguous with no default.md; got: $(key "$out" TEMPLATE_SOURCE)"
[[ -z "$(key "$out" TEMPLATE_PATH)" ]] \
  || fail "expected no template picked; got: $(key "$out" TEMPLATE_PATH)"
[[ "$(key "$out" TEMPLATE_CANDIDATES | jq -r '[.[].name] | sort | join(",")')" == hotfix,refactor ]] \
  || fail "expected both candidates; got: $(key "$out" TEMPLATE_CANDIDATES)"
ok "a level with several templates and no default hands the author candidates"

# --- The duplicated listing a file-template project returns is one template --
tpl_reset
GL_TPL_DUP=1
gl_templates :fullpath default
repo="$(template_repo gitlab.com tpl-gl-dup)"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" TEMPLATE_SOURCE)" == inherited ]] \
  || fail "expected the duplicate listing to resolve to one template; got: $(key "$out" TEMPLATE_SOURCE)"
ok "a duplicated template listing resolves rather than reading as ambiguous"

# --- A permission-gated level falls through instead of failing the run -------
tpl_reset
GL_TPL_FAIL=1
repo="$(template_repo gitlab.com tpl-gl-403)"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" TEMPLATE_SOURCE)" == none ]] \
  || fail "expected none when the lookup is gated; got: $(key "$out" TEMPLATE_SOURCE)"
[[ -n "$(key "$out" ANCHOR_CONFIG)" ]] || fail "block truncated by the gated lookup: $out"
ok "a gated template lookup falls through without truncating the block"

# --- anchor.cr.templateRepo is the backstop when nothing else answers ---------
tpl_reset
gl_templates 'grp%2Ftpl' default
repo="$(template_repo gitlab.com tpl-gl-configured)"
git -C "$repo" config anchor.cr.templateRepo 'grp/tpl'
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" TEMPLATE_SOURCE)" == configured ]] \
  || fail "expected the configured template repo; got: $(key "$out" TEMPLATE_SOURCE)"
ok "anchor.cr.templateRepo backstops an empty hierarchy"

# --- GitHub: the root and docs/ paths GitHub honors but anchor used to miss --
for loc in pull_request_template.md docs/pull_request_template.md; do
  tpl_reset
  repo="$(template_repo github.com "tpl-gh-${loc//\//-}" "$loc")"
  out=$(bash "$prepare_review_sh" --repo "$repo")
  [[ "$(key "$out" TEMPLATE_PATH)" == "/"*"/$loc" ]] \
    || fail "expected $loc to resolve absolutely; got: $(key "$out" TEMPLATE_PATH)"
  ok "GitHub resolves a template at $loc"
done

# --- GitHub: the owner's .github repo is the one inherited source ------------
tpl_reset
gh_remote_file "example/.github/.github/pull_request_template.md"
repo="$(template_repo github.com tpl-gh-inherited)"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" TEMPLATE_SOURCE)" == inherited ]] \
  || fail "expected the owner .github template; got: $(key "$out" TEMPLATE_SOURCE)"
ok "GitHub falls back to the owner's .github repo"

# --- GitHub: a repo-local template still wins over the owner default ---------
tpl_reset
gh_remote_file "example/.github/.github/pull_request_template.md"
repo="$(template_repo github.com tpl-gh-local-wins .github/pull_request_template.md)"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" TEMPLATE_SOURCE)" == local ]] \
  || fail "expected the repo-local template to win; got: $(key "$out" TEMPLATE_SOURCE)"
ok "GitHub prefers a repo-local template over the owner's default"

# --- Nothing anywhere: unchanged behavior, no template ----------------------
tpl_reset
repo="$(template_repo github.com tpl-gh-none)"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" TEMPLATE_SOURCE)" == none ]] \
  || fail "expected none for an empty hierarchy; got: $(key "$out" TEMPLATE_SOURCE)"
[[ -z "$(key "$out" TEMPLATE_PATH)" ]] \
  || fail "expected no template path; got: $(key "$out" TEMPLATE_PATH)"
ok "an empty hierarchy leaves the template unset"

# --- CR state: only an open CR is the branch's target ------------------------
#
# A branch name that has been used before still resolves to its old CR on both
# forges. Adopting a merged one sets CR_PREEXISTING=1, so the flow reaches the
# description step holding a CR that cannot receive it. What kept that from
# landing a description on a merged CR was incidental — the head-mismatch check
# firing because the old CR's head differs from local HEAD — and on a reused
# branch whose old head happened to match, the write would go through.

# The branch lookup ignores a merged CR and reports CR_PENDING; the one it passed
# over is named so the number the later --open returns is not unexplained.
for state in MERGED CLOSED; do
  repo="$(make_repo github.com "gh-state-${state}")"
  gh_pr_json "$(git -C "$repo" rev-parse HEAD)" "$state"
  cp "$CR_AFTER_CREATE" "$CR_JSON"          # the branch lookup finds this one
  export DELETE_ON_MERGE=true
  out=$(bash "$prepare_review_sh" --repo "$repo")
  [[ "$(key "$out" CR_PREEXISTING)" == 0 ]] \
    || fail "a $state PR must not be adopted; got CR_PREEXISTING=$(key "$out" CR_PREEXISTING)"
  [[ "$(key "$out" CR_PENDING)" == 1 ]] \
    || fail "expected a fresh draft to be pending over a $state PR; got: $out"
  [[ "$(key "$out" PRIOR_CR_STATE)" == "$state" ]] \
    || fail "expected PRIOR_CR_STATE=$state; got $(key "$out" PRIOR_CR_STATE)"
  [[ "$(key "$out" PRIOR_CR_IID)" == 7 ]] \
    || fail "expected the passed-over PR's number; got $(key "$out" PRIOR_CR_IID)"
  ok "GitHub ignores a $state PR on the branch and reports a pending draft"
done

for state in merged closed locked; do
  repo="$(make_repo gitlab.com "gl-state-${state}")"
  glab_mr_json "$(git -C "$repo" rev-parse HEAD)" true false "$state"
  cp "$CR_AFTER_CREATE" "$CR_JSON"
  out=$(bash "$prepare_review_sh" --repo "$repo")
  [[ "$(key "$out" CR_PREEXISTING)" == 0 ]] \
    || fail "a $state MR must not be adopted; got CR_PREEXISTING=$(key "$out" CR_PREEXISTING)"
  [[ "$(key "$out" CR_PENDING)" == 1 ]] \
    || fail "expected a fresh draft to be pending over a $state MR; got: $out"
  [[ "$(key "$out" PRIOR_CR_STATE)" == "$state" ]] \
    || fail "expected PRIOR_CR_STATE=$state; got $(key "$out" PRIOR_CR_STATE)"
  ok "GitLab ignores a $state MR on the branch and reports a pending draft"
done

# An open CR on the branch resolves exactly as before, and reports no prior CR.
repo="$(make_repo github.com gh-state-open)"
gh_pr_json "$(git -C "$repo" rev-parse HEAD)"
cp "$CR_AFTER_CREATE" "$CR_JSON"
export DELETE_ON_MERGE=true
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" CR_PREEXISTING)" == 1 ]] \
  || fail "an OPEN PR should still be adopted; got: $out"
[[ "$(key "$out" CR_PENDING)" == 0 ]] || fail "an open PR needs no fresh draft; got: $out"
[[ -z "$(key "$out" PRIOR_CR_STATE)" && -z "$(key "$out" PRIOR_CR_IID)" ]] \
  || fail "an open PR should report no prior CR; got $(key "$out" PRIOR_CR_STATE)"
ok "an open PR on the branch resolves unchanged"

repo="$(make_repo gitlab.com gl-state-open)"
glab_mr_json "$(git -C "$repo" rev-parse HEAD)" true false
cp "$CR_AFTER_CREATE" "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" CR_PREEXISTING)" == 1 ]] \
  || fail "an opened MR should still be adopted; got: $out"
ok "an opened MR on the branch resolves unchanged"

# --- --open is the write half, and it refuses to duplicate -------------------
#
# The description is approved before anything is published, so --open runs at the
# end of a flow that started with recon. A CR opened in between (a teammate, a
# second window) would make it a second CR carrying the same branch.
repo="$(make_repo github.com gh-open-dup)"
gh_pr_json "$(git -C "$repo" rev-parse HEAD)"
cp "$CR_AFTER_CREATE" "$CR_JSON"
export DELETE_ON_MERGE=true
set +e
out=$(bash "$prepare_review_sh" --repo "$repo" --open --title T --body-file "$approved_body")
status=$?
set -e
[[ "$status" -ne 0 ]] || fail "--open over an open CR should fail; got: $out"
grep -q '^CR_CREATE_ERROR=.*already open' <<<"$out" \
  || fail "expected the already-open reason; got: $out"
ok "--open refuses when a CR is already open on the branch"

# --no-open is the URL-free path: nothing is queued, so nothing is published.
repo="$(make_repo github.com gh-no-open)"
: > "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo" --no-open)
[[ "$(key "$out" CR_PENDING)" == 0 && -z "$(key "$out" CR_URL)" ]] \
  || fail "--no-open should queue no CR; got: $out"
ok "--no-open reports no pending CR"

# The Step 4 review takes a pair of paths, and a pending CR holds no description
# to be the left-hand one. An empty string there is a usage error the review
# never opens past, so the baseline is an empty file instead.
repo="$(make_repo github.com gh-baseline)"
: > "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo")
baseline="$(key "$out" CURRENT_DESC_PATH)"
[[ -n "$baseline" ]] || fail "CURRENT_DESC_PATH must name a path with no CR open; got: $out"
[[ -f "$baseline" ]] || fail "CURRENT_DESC_PATH must exist: $baseline"
[[ ! -s "$baseline" ]] || fail "the baseline should be empty with no CR: $baseline"
ok "a pending CR still gets an empty baseline file, not an empty path"

# --cr names one specific CR, so it resolves whatever its state — the reason the
# check is scoped to the branch-inferred path rather than applied in both.
repo="$(make_repo github.com gh-state-explicit)"
gh_pr_json "$(git -C "$repo" rev-parse HEAD)" MERGED
cp "$CR_AFTER_CREATE" "$CR_JSON"
export DELETE_ON_MERGE=true
out=$(bash "$prepare_review_sh" --repo "$repo" --cr 7)
[[ "$(key "$out" CR_PREEXISTING)" == 1 ]] \
  || fail "--cr must resolve a merged PR; got CR_PREEXISTING=$(key "$out" CR_PREEXISTING)"
[[ "$(key "$out" CR_IID)" == 7 ]] || fail "--cr should resolve PR 7; got $(key "$out" CR_IID)"
[[ "$(key "$out" CR_REFERENCE)" == 'repo#7' ]] || fail "a PR's reference is <repo>#<number>; got $(key "$out" CR_REFERENCE)"
[[ "$(key "$out" CR_PENDING)" == 0 ]] || fail "--cr must not queue a second CR; got: $out"
ok "--cr resolves a merged PR regardless of state"

# The Review status section is anchor's record, not prose: the review baseline
# leaves it out, and the write puts it back after the redrafted prose.
section='<!-- anchor:review-status {"k":{"rounds":1,"result":"approved"}} -->'
jq --arg s "$section" '.body = "seeded body\n\n" + $s + "\n"' "$CR_AFTER_CREATE" > "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo" --cr 7)
[[ "$(cat "$(key "$out" CURRENT_DESC_PATH)")" == 'seeded body' ]] \
  || fail "the baseline should hold the prose alone: $(cat "$(key "$out" CURRENT_DESC_PATH)")"
[[ "$(cat "$(key "$out" CR_REVIEW_STATUS_PATH)")" == "$section" ]] \
  || fail "the section should be set aside whole: $(cat "$(key "$out" CR_REVIEW_STATUS_PATH)")"
draft="$work/redrafted.md"
printf '## Context\n\nredrafted prose\n' > "$draft"
: > "$WRITTEN_BODY"
written=$(bash "$prepare_review_sh" --repo "$repo" --write --body-file "$draft" \
  --status-section "$(key "$out" CR_REVIEW_STATUS_PATH)" --cr 7)
[[ "$(key "$written" CR_WRITTEN)" == 1 && "$(key "$written" STATUS_CARRIED)" == 1 ]] \
  || fail "--write should report the write and the section: $written"
[[ "$(cat "$WRITTEN_BODY")" == "## Context

redrafted prose

<!-- anchor:review-status
{
\"k\": {\"rounds\":1,\"result\":\"approved\"}
}
-->" ]] || fail "the section should follow the redrafted prose, a commit to a line: $(cat "$WRITTEN_BODY")"
[[ "$(cat "$draft")" == "## Context

redrafted prose" ]] || fail "the reviewed draft should be left as approved: $(cat "$draft")"
ok "an existing Review status section stays out of the review and goes back on write"

# A round recorded on the CR after recon is still in the section the write lands,
# and a CR with no section and no carried rounds gets the draft alone.
jq '.body = "prose\n\n<!-- anchor:review-status {\"k\":{\"rounds\":2,\"result\":\"approved\"},\"late\":{\"rounds\":1,\"result\":\"approved\"}} -->\n"' \
  "$CR_AFTER_CREATE" > "$CR_JSON"
written=$(bash "$prepare_review_sh" --repo "$repo" --write --body-file "$draft" \
  --status-section "$(key "$out" CR_REVIEW_STATUS_PATH)" --cr 7)
grep -q '^"late": {"rounds":1' "$WRITTEN_BODY" || fail "a round recorded since recon should survive: $(cat "$WRITTEN_BODY")"
grep -q '^"k": {"rounds":2' "$WRITTEN_BODY" || fail "the CR's own count wins over the carried one: $(cat "$WRITTEN_BODY")"
jq '.body = "prose"' "$CR_AFTER_CREATE" > "$CR_JSON"
empty_section="$work/empty-section.md"
: > "$empty_section"
written=$(bash "$prepare_review_sh" --repo "$repo" --write --body-file "$draft" --status-section "$empty_section" --cr 7)
[[ "$(key "$written" STATUS_CARRIED)" == 0 ]] || fail "nothing to carry should report 0: $written"
cmp -s "$draft" "$WRITTEN_BODY" || fail "with no rounds the draft lands as is: $(cat "$WRITTEN_BODY")"
ok "--write joins the CR's current rounds and writes the draft alone when there are none"

repo="$(make_repo gitlab.com gl-write)"
glab_mr_json "$(git -C "$repo" rev-parse HEAD)" true false
jq --arg s "$section" '.description = "seeded\n\n" + $s + "\n"' "$CR_AFTER_CREATE" > "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo")
written=$(bash "$prepare_review_sh" --repo "$repo" --write --body-file "$draft" \
  --status-section "$(key "$out" CR_REVIEW_STATUS_PATH)" --cr 7)
[[ "$(key "$written" CR_WRITTEN)" == 1 ]] || fail "GitLab --write should report the write: $written"
grep -qF 'glab api -X PUT projects/:fullpath/merge_requests/7 ' "$CALL_LOG" \
  || fail "GitLab writes through the API PUT: $(cat "$CALL_LOG")"
[[ "$(tail -n 3 "$WRITTEN_BODY" | head -n 1)" == '"k": {"rounds":1,"result":"approved"}' ]] || fail "GitLab's write carries the section: $(cat "$WRITTEN_BODY")"
ok "--write lands the description on GitLab through the API"

# A placeholder deep-links.sh --expand didn't finish never reaches the forge:
# the write stops naming it, and the CR keeps the body it had.
# shellcheck disable=SC2016
printf -- '- [`a`](<anchor:app.txt#private async Task<int> Run>) — unexpanded\n\nUsed by /anchor:review.\n' > "$work/unexpanded.md"
: > "$CALL_LOG"
written=$(bash "$prepare_review_sh" --repo "$repo" --write --body-file "$work/unexpanded.md" \
  --status-section "$(key "$out" CR_REVIEW_STATUS_PATH)" --cr 7) && fail "--write should refuse an unexpanded placeholder: $written"
[[ "$(key "$written" CR_WRITE_ERROR)" == *'](<anchor:app.txt#private async Task<int> Run>)'* ]] \
  || fail "the refusal should name the placeholder: $written"
! grep -qF 'merge_requests/7 ' "$CALL_LOG" || fail "nothing should be written: $(cat "$CALL_LOG")"
ok "--write refuses a body still holding a deep-link placeholder, and names it"

# A write lands only on the CR the checkout's branch backs. CR numbers are shared
# across a project, so a number taken from anywhere but this branch's own CR (a
# guess made before `--open` returned, a stale value from an earlier run) names
# someone else's CR, and the forge accepts the write whenever the user can edit it.
for forge in github gitlab; do
  case "$forge" in
    github) repo="$(make_repo github.com gh-write-other)"; maker=gh_pr_json; write_cmd='gh pr edit' ;;
    gitlab) repo="$(make_repo gitlab.com gl-write-other)"; maker=glab_mr_json; write_cmd='glab api -X PUT' ;;
  esac
  if [[ "$forge" == github ]]; then
    CR_BRANCH=someone-else "$maker" "$(git -C "$repo" rev-parse HEAD)" OPEN
  else
    CR_BRANCH=someone-else "$maker" "$(git -C "$repo" rev-parse HEAD)" true false
  fi
  cp "$CR_AFTER_CREATE" "$CR_JSON"
  : > "$CALL_LOG"
  : > "$WRITTEN_BODY"
  status=0
  written=$(bash "$prepare_review_sh" --repo "$repo" --write --body-file "$draft" --cr 7) || status=$?
  [[ "$status" -ne 0 ]] || fail "$forge: --write to a CR on another branch should fail: $written"
  [[ "$(key "$written" CR_WRITE_ERROR)" == *someone-else* ]] \
    || fail "$forge: the refusal should name the CR's branch: $written"
  ! grep -qF "$write_cmd" "$CALL_LOG" || fail "$forge: nothing should be written: $(cat "$CALL_LOG")"
  [[ ! -s "$WRITTEN_BODY" ]] || fail "$forge: no body should land: $(cat "$WRITTEN_BODY")"
done
ok "--write refuses a CR whose source branch isn't the checkout's"

# Before replacing a description, the write saves the one the CR holds, so a
# write that lands where it shouldn't can be put back from the copy.
repo="$(make_repo gitlab.com gl-write-backup)"
glab_mr_json "$(git -C "$repo" rev-parse HEAD)" true false
jq --arg s "$section" '.description = "the prior text\n\n" + $s' "$CR_AFTER_CREATE" > "$CR_JSON"
written=$(bash "$prepare_review_sh" --repo "$repo" --write --body-file "$draft" --cr 7)
backup="$(find "$repo/.git/anchor/backups" -name 'cr-7-*.md' 2>/dev/null | sort | tail -n 1)"
[[ -n "$backup" && -f "$backup" ]] || fail "--write should save the prior description: $written"
! grep -q 'anchor/backups' <<<"$written" || fail "--write should not report the backup's path: $written"
[[ "$(cat "$backup")" == "the prior text

$section" ]] || fail "the backup should hold the description as the CR had it: $(cat "$backup")"
[[ "$backup" == */repos/gl-write-backup/.git/anchor/backups/* ]] \
  || fail "the backup should outlive the temp dir, under the repo's git dir: $backup"
ok "--write backs up the description it replaces"

# Local screenshots go up with the write on both forges (FORGE-14). GitHub's
# write names each by its absolute path and passes it to `gh --attach`, which
# uploads it and repoints the reference; GitLab's uploads each and writes the
# url. Either way the approved draft keeps its local paths.
shots="$work/shots"
mkdir -p "$shots"
printf 'png' > "$shots/after.png"
img_draft="$shots/draft.md"
printf '## Context\n\n![After](after.png)\n\n![Remote](https://example.com/x.png)\n' > "$img_draft"
abs_shot="$(cd "$shots" && pwd -P)/after.png"

repo="$(make_repo github.com gh-write-images)"
gh_pr_json "$(git -C "$repo" rev-parse HEAD)"
cp "$CR_AFTER_CREATE" "$CR_JSON"
: > "$CALL_LOG"
written=$(bash "$prepare_review_sh" --repo "$repo" --write --body-file "$img_draft" --cr 7)
[[ "$(key "$written" CR_WRITTEN)" == 1 ]] || fail "GitHub --write with an image should write: $written"
grep -qF -- "--attach $abs_shot" <(grep '^gh pr edit 7 --body-file ' "$CALL_LOG") \
  || fail "the write should attach the screenshot by its absolute path: $(cat "$CALL_LOG")"
grep -qF "![After]($abs_shot)" "$WRITTEN_BODY" || fail "the body gh sends should name the file it attaches: $(cat "$WRITTEN_BODY")"
grep -qF '![Remote](https://example.com/x.png)' "$WRITTEN_BODY" || fail "a hosted image is left alone: $(cat "$WRITTEN_BODY")"
grep -qF '![After](after.png)' "$img_draft" || fail "the approved draft keeps its local path: $(cat "$img_draft")"

: > "$CALL_LOG"
status=0
written=$(GH_VERSION=2.98.1 bash "$prepare_review_sh" --repo "$repo" --write --body-file "$img_draft" --cr 7) || status=$?
[[ $status -ne 0 && "$(key "$written" CR_WRITE_ERROR)" == *"gh 2.99.0 or later"* ]] \
  || fail "a gh without --attach should stop the write and say what to upgrade: $status $written"
! grep -qF 'gh pr edit' "$CALL_LOG" || fail "nothing should be written without the images: $(cat "$CALL_LOG")"

printf '![Gone](missing.png)\n' > "$work/missing-shot.md"
: > "$CALL_LOG"
status=0
written=$(bash "$prepare_review_sh" --repo "$repo" --write --body-file "$work/missing-shot.md" --cr 7) || status=$?
[[ $status -ne 0 && "$(key "$written" CR_WRITE_ERROR)" == *missing.png*broken* ]] \
  || fail "a reference to no file should stop the write: $status $written"
! grep -qF 'gh pr edit' "$CALL_LOG" || fail "a broken image should not be written: $(cat "$CALL_LOG")"

repo="$(make_repo github.com gh-open-images)"
: > "$CR_JSON"
gh_pr_json "$(git -C "$repo" rev-parse HEAD)"
: > "$CALL_LOG"
out=$(bash "$prepare_review_sh" --repo "$repo" --open --title 'A change' --body-file "$img_draft")
[[ "$(key "$out" CR_CREATED)" == 1 ]] || fail "--open with an image should open the PR: $out"
grep -qF -- "--attach $abs_shot" <(grep '^gh pr create' "$CALL_LOG") \
  || fail "the create should attach the screenshot: $(cat "$CALL_LOG")"

repo="$(make_repo gitlab.com gl-write-images)"
glab_mr_json "$(git -C "$repo" rev-parse HEAD)" true false
cp "$CR_AFTER_CREATE" "$CR_JSON"
: > "$CALL_LOG"
written=$(bash "$prepare_review_sh" --repo "$repo" --write --body-file "$img_draft" --cr 7)
[[ "$(key "$written" CR_WRITTEN)" == 1 ]] || fail "GitLab --write with an image should write: $written"
grep -qF -- "glab api --method POST projects/16529/uploads --form file=@$abs_shot" "$CALL_LOG" \
  || fail "GitLab should upload the screenshot with --form: $(cat "$CALL_LOG")"
grep -qF '![After](/uploads/h/after.png)' "$WRITTEN_BODY" || fail "GitLab's body should carry the upload url: $(cat "$WRITTEN_BODY")"
grep -qF '![After](after.png)' "$img_draft" || fail "the approved draft keeps its local path: $(cat "$img_draft")"
ok "local screenshots upload with the write on both forges, and the draft keeps its paths"

# The Review status section is carried from the CR as it stands, not from the
# approved draft, so an image path written into it never uploads.
printf 'secret' > "$shots/secret.png"
planted='<!-- anchor:review-status {"k":{"rounds":1,"result":"approved","notes":["![x]('"$shots"'/secret.png)"]}} -->'
repo="$(make_repo github.com gh-write-planted)"
gh_pr_json "$(git -C "$repo" rev-parse HEAD)"
jq --arg s "$planted" '.body = "seeded body\n\n" + $s + "\n"' "$CR_AFTER_CREATE" > "$CR_JSON"
: > "$CALL_LOG"
written=$(bash "$prepare_review_sh" --repo "$repo" --write --body-file "$img_draft" --cr 7)
[[ "$(key "$written" CR_WRITTEN)" == 1 ]] || fail "a write over a planted section should still write: $written"
grep -qF -- "--attach $abs_shot" <(grep '^gh pr edit 7 --body-file ' "$CALL_LOG") \
  || fail "the draft's own screenshot should still attach: $(cat "$CALL_LOG")"
! grep -qF 'secret.png' <(grep '^gh pr edit' "$CALL_LOG") \
  || fail "an image in the Review status section should never upload: $(cat "$CALL_LOG")"
ok "--write uploads only the approved prose's images, never one in the Review status section"

# Rounds the branch's commits had before the CR existed come from the local
# record: a pending CR's section holds them, and an existing section gains the
# commits it has no round for, keeping its own.
repo="$(make_repo github.com gh-local-record)"
: > "$CR_JSON"
patch=$(git -C "$repo" show --format= HEAD | git patch-id --stable | cut -d' ' -f1)
sha=$(git -C "$repo" rev-parse HEAD)
mkdir -p "$repo/.git/anchor"
jq -n --arg p "$patch" '{($p): {rounds: 1, by: ["me"], result: "approved", kind: "agent-assisted"},
  "elsewhere": {rounds: 2, by: ["me"], result: "approved"}}' > "$repo/.git/anchor/review-status.json"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" CR_PENDING)" == 1 ]] || fail "expected a pending CR: $out"
section_file="$(key "$out" CR_REVIEW_STATUS_PATH)"
grep -q "^\"$sha\": {\"patch\":\"$patch\",\"rounds\":1" "$section_file" || fail "a pending CR's section carries the branch's rounds: $(cat "$section_file")"
! grep -q elsewhere "$section_file" || fail "another branch's commits stay out of the section: $(cat "$section_file")"

gh_pr_json "$(git -C "$repo" rev-parse HEAD)" OPEN
jq '.body = "prose\n\n<!-- anchor:review-status {\"k\":{\"rounds\":3,\"result\":\"approved\"}} -->\n"' "$CR_AFTER_CREATE" > "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo" --cr 7)
section_file="$(key "$out" CR_REVIEW_STATUS_PATH)"
grep -q '^"k": {"rounds":3' "$section_file" || fail "an existing section keeps its rounds: $(cat "$section_file")"
grep -q "^\"$sha\": {\"patch\":\"$patch\",\"rounds\":1" "$section_file" || fail "an existing section gains the local rounds: $(cat "$section_file")"
ok "the local record's rounds for the branch's commits are carried into the section"

repo="$(make_repo gitlab.com gl-state-explicit)"
glab_mr_json "$(git -C "$repo" rev-parse HEAD)" true false merged
cp "$CR_AFTER_CREATE" "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo" --cr 7)
[[ "$(key "$out" CR_PREEXISTING)" == 1 ]] \
  || fail "--cr must resolve a merged MR; got CR_PREEXISTING=$(key "$out" CR_PREEXISTING)"
[[ "$(key "$out" CR_IID)" == 7 ]] || fail "--cr should resolve MR 7; got $(key "$out" CR_IID)"
[[ "$(key "$out" CR_REFERENCE)" == 'repo!7' ]] || fail "an MR's reference is <repo>!<iid>; got $(key "$out" CR_REFERENCE)"
ok "--cr resolves a merged MR regardless of state"
# --- NOTHING_TO_REVIEW: the dead end exits, rather than reporting a state -----
#
# On the default branch with a clean tree and nothing ahead there is no branch to
# open a CR from and no work to put in one. Reported as a key alone this is
# indistinguishable from any other block, so a caller can summarize it away and
# carry on to whatever came after the CR step; the non-zero exit is what makes
# the dead end an event. Every other key is still emitted, so the caller can say
# which condition it hit.
repo="$(make_repo github.com dead-end)"
: > "$CR_JSON"
git -C "$repo" checkout --quiet main
set +e
out=$(bash "$prepare_review_sh" --repo "$repo" --no-open 2>"$work/dead-end.err")
status=$?
set -e
[[ "$status" -eq 65 ]] || fail "expected exit 65 on the dead end; got $status"
[[ "$(key "$out" NOTHING_TO_REVIEW)" == 1 ]] \
  || fail "expected NOTHING_TO_REVIEW=1; got: $out"
[[ "$(key "$out" ON_DEFAULT_BRANCH)" == 1 && "$(key "$out" AHEAD)" == 0 ]] \
  || fail "expected the diagnosis keys alongside it; got: $out"
[[ -n "$(key "$out" ANCHOR_CONFIG)" ]] \
  || fail "expected the whole block before the exit; got: $out"
grep -q 'nothing to review' "$work/dead-end.err" \
  || fail "expected the reason on stderr; got: $(cat "$work/dead-end.err")"
ok "the default branch with nothing ahead exits 65 after the full block"

# The states that still have somewhere to go keep exiting 0 — the new exit is
# scoped to the dead end, not to being on the default branch.
repo="$(make_repo github.com default-dirty)"
: > "$CR_JSON"
git -C "$repo" checkout --quiet main
printf 'work\n' > "$repo/wip.txt"
out=$(bash "$prepare_review_sh" --repo "$repo" --no-open)
[[ "$(key "$out" NOTHING_TO_REVIEW)" == 0 ]] \
  || fail "expected NOTHING_TO_REVIEW=0 with work to review; got: $out"
[[ "$(key "$out" NEEDS_BRANCH)" == 1 && "$(key "$out" NEEDS_COMMIT)" == 1 ]] \
  || fail "expected the branch+commit route; got: $out"
ok "uncommitted work on the default branch still routes rather than exiting"

repo="$(make_repo github.com feat-ahead)"
: > "$CR_JSON"
gh_pr_json "$(git -C "$repo" rev-parse HEAD)"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" NOTHING_TO_REVIEW)" == 0 ]] \
  || fail "expected NOTHING_TO_REVIEW=0 on a feature branch; got: $out"
ok "a feature branch with a CR reports NOTHING_TO_REVIEW=0"

# A ready CR reports CR_DRAFT=false, which the post-rebase force-push gate
# tells apart from the empty value of no CR.
repo="$(make_repo gitlab.com gl-ready)"
glab_mr_json "$(git -C "$repo" rev-parse HEAD)" true false
sed 's/"draft":true/"draft":false/' "$CR_AFTER_CREATE" > "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" CR_DRAFT)" == false ]] || fail "a ready MR should report CR_DRAFT=false; got: $out"
ok "a ready MR reports CR_DRAFT=false"

repo="$(make_repo github.com gh-ready)"
gh_pr_json "$(git -C "$repo" rev-parse HEAD)"
sed 's/"isDraft":true/"isDraft":false/' "$CR_AFTER_CREATE" > "$CR_JSON"
export DELETE_ON_MERGE=true
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" CR_DRAFT)" == false ]] || fail "a ready PR should report CR_DRAFT=false; got: $out"
ok "a ready PR reports CR_DRAFT=false"

# --- The label and milestone edit saves the whole CR first (FORGE-13) ---------
# `--write` saves only the description, so the labels and milestone the CR held
# are lost unless the skill backs up the CR itself before the edit.
label_step=$(awk '/^### Label it and set the milestone/{on=1; next} on && /^### /{exit} on' \
  "$here/../skills/prepare-review/SKILL.md")
[[ -n "$label_step" ]] || fail "SKILL.md has no 'Label it and set the milestone' step"
first_line() { awk -v re="$1" '$0 ~ re {print NR; exit}' <<<"$label_step"; }
backup_line=$(first_line 'forge-backup[.]sh.*--kind cr')
for edit_call in 'gh pr edit' 'glab mr update'; do
  edit_line=$(first_line "^$edit_call ")
  [[ -n "$edit_line" ]] || fail "the label step has no '$edit_call' call"
  [[ -n "$backup_line" && "$backup_line" -lt "$edit_line" ]] \
    || fail "the label step runs '$edit_call' without first running forge-backup.sh --kind cr"
done
ok "the label and milestone edit backs up the CR before editing it"

# --- Stacked CRs: the base is the branch the CR is stacked on ----------------
# A branch cut from another branch with an open CR has to be measured against
# that branch, or the predecessor's commits count as its own: AHEAD doubles,
# and a CR opened against the default branch shows both changesets.

# stack_on <repo> <name>: cut <name> from the current branch, commit, push.
stack_on() {
  local repo=$1 name=$2
  git -C "$repo" checkout --quiet -b "$name"
  printf '%s\n' "$name" > "$repo/$name.txt"
  git -C "$repo" add -A
  git -C "$repo" commit --quiet -m "Add $name"
  git -C "$repo" push --quiet -u origin "$name"
}
# gh_list / gl_list <head branch> <head sha> <number> [target branch]
gh_list() { printf '[{"headRefName":"%s","headRefOid":"%s","number":%s,"url":"https://github.com/example/repo/pull/%s","baseRefName":"%s"}]\n' "$1" "$2" "$3" "$3" "${4:-main}" > "$CR_LIST"; }
gl_list() { printf '[{"source_branch":"%s","sha":"%s","iid":%s,"web_url":"https://gitlab.com/example/repo/-/merge_requests/%s","target_branch":"%s"}]\n' "$1" "$2" "$3" "$3" "${4:-main}" > "$CR_LIST"; }

repo="$(make_repo github.com gh-stacked)"
gh_list feat "$(git -C "$repo" rev-parse HEAD)" 7
stack_on "$repo" feat2
: > "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" BASE_BRANCH)" == feat && "$(key "$out" BASE_SOURCE)" == stacked ]] \
  || fail "a branch cut from an open CR's branch should be based on it; got: $out"
[[ "$(key "$out" STACK_CR_IID)" == 7 && "$(key "$out" STACK_CR_URL)" == */pull/7 ]] \
  || fail "the predecessor CR should be reported; got: $out"
[[ "$(key "$out" AHEAD)" == 1 && "$(key "$out" CR_PENDING)" == 1 ]] \
  || fail "only the stacked branch's own commit should count as ahead; got: $out"
ok "a branch stacked on an open PR is based on its branch"

gh_pr_json "$(git -C "$repo" rev-parse HEAD)"
: > "$CALL_LOG"
bash "$prepare_review_sh" --repo "$repo" --onto feat --open --title 'A change' --body-file "$approved_body" >/dev/null
grep -q 'gh pr create .*--base feat' "$CALL_LOG" \
  || fail "the create should target the --onto branch: $(cat "$CALL_LOG")"
ok "--open --onto creates the PR against that branch"

# The predecessor took a review fix after the branch was cut, so its head is no
# longer in HEAD's history; the shared commits still make it the base.
git -C "$repo" checkout --quiet feat
printf 'fix\n' >> "$repo/a.txt"
git -C "$repo" commit --quiet -am "Fix a"
git -C "$repo" push --quiet origin feat
gh_list feat "$(git -C "$repo" rev-parse HEAD)" 7
git -C "$repo" checkout --quiet feat2
: > "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" BASE_SOURCE)" == stacked && "$(key "$out" BEHIND)" == 1 ]] \
  || fail "a predecessor that moved on should still be the base, one commit ahead of HEAD; got: $out"
ok "a predecessor that took commits after the branch was cut is still the base"

# The predecessor's own recon must not adopt the branch stacked on it.
git -C "$repo" checkout --quiet feat
gh_list feat2 "$(git -C "$repo" rev-parse feat2)" 8 feat
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" BASE_SOURCE)" == default ]] \
  || fail "a CR stacked on this branch is not its base; got: $out"
ok "a CR stacked on this branch is not taken as its base"

# --onto the default branch is the author declining the stack.
git -C "$repo" checkout --quiet feat2
gh_list feat "$(git -C "$repo" rev-parse feat)" 7
out=$(bash "$prepare_review_sh" --repo "$repo" --onto main)
[[ "$(key "$out" BASE_BRANCH)" == main && "$(key "$out" BASE_SOURCE)" == onto && -z "$(key "$out" STACK_CR_IID)" ]] \
  || fail "--onto main should override the detected predecessor; got: $out"
ok "--onto the default branch overrides a detected predecessor"

repo="$(make_repo github.com gh-sibling)"
gh_list feat "$(git -C "$repo" rev-parse feat)" 7
git -C "$repo" checkout --quiet main
stack_on "$repo" sibling
: > "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" BASE_SOURCE)" == default && "$(key "$out" BASE_BRANCH)" == main ]] \
  || fail "a branch cut from the default branch should not be stacked; got: $out"
ok "a sibling branch cut from the default branch keeps the default base"

export CR_LIST_FAIL=1
out=$(bash "$prepare_review_sh" --repo "$repo")
export CR_LIST_FAIL=0
[[ "$(key "$out" STACK_LOOKUP_ERROR)" == *401* && "$(key "$out" BASE_SOURCE)" == default ]] \
  || fail "a failed CR listing should be reported, not dropped; got: $out"
ok "a failed CR listing is reported as STACK_LOOKUP_ERROR"

if bash "$prepare_review_sh" --repo "$repo" --onto no-such-branch >/dev/null 2>"$work/err"; then
  fail "--onto a branch origin lacks should fail"
fi
grep -q "PREPARE_ERROR=origin has no branch 'no-such-branch'" "$work/err" \
  || fail "expected a PREPARE_ERROR naming the branch: $(cat "$work/err")"
ok "--onto a branch origin lacks fails with PREPARE_ERROR"

# An open CR's own target is the base, and an --onto that disagrees with it stops.
repo="$(make_repo gitlab.com gl-stacked)"
gl_list feat "$(git -C "$repo" rev-parse HEAD)" 7
stack_on "$repo" feat2
glab_mr_json "$(git -C "$repo" rev-parse HEAD)" true false
sed 's/"state"/"target_branch":"feat","state"/' "$CR_AFTER_CREATE" > "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo")
[[ "$(key "$out" BASE_BRANCH)" == feat && "$(key "$out" BASE_SOURCE)" == cr && "$(key "$out" AHEAD)" == 1 ]] \
  || fail "an open MR's target should be the base; got: $out"
ok "an open MR's target branch is the base"
if bash "$prepare_review_sh" --repo "$repo" --onto main >/dev/null 2>"$work/err"; then
  fail "--onto that disagrees with the open MR's target should fail"
fi
grep -q "already targets 'feat', not 'main'; move it with /anchor:stack on main" "$work/err" \
  || fail "expected the mismatch named, with the way to move it: $(cat "$work/err")"
ok "--onto that disagrees with the open MR's target fails, naming /anchor:stack on"

: > "$CR_JSON"
out=$(bash "$prepare_review_sh" --repo "$repo" --onto feat)
[[ "$(key "$out" BASE_SOURCE)" == onto && "$(key "$out" STACK_CR_IID)" == 7 ]] \
  || fail "--onto an open MR's branch should name that MR; got: $out"
glab_mr_json "$(git -C "$repo" rev-parse HEAD)" true false
: > "$CALL_LOG"
bash "$prepare_review_sh" --repo "$repo" --onto feat --open --title 'A change' --body-file "$approved_body" >/dev/null
grep -q -- '--target-branch feat' "$CALL_LOG" \
  || fail "the MR create should target the --onto branch: $(cat "$CALL_LOG")"
ok "--onto names the predecessor MR, and --open targets its branch"
: > "$CR_LIST"

echo "all prepare-review tests passed"
