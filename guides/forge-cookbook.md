# Forge cookbook

Canonical `gh` (GitHub) and `glab` (GitLab) invocations for the operations
`anchor`'s skills perform — creating and updating change requests (CRs: pull
requests on GitHub, merge requests on GitLab), filing issues, and posting
review comments. Both CLIs reason more reliably from explicit flags than from
guessing, so prefer these forms over re-deriving them.

Pick the CLI by the `origin` remote: a GitHub remote → `gh`; a GitLab remote →
`glab`. Both must be authenticated with read+write scope — `gh auth login` /
`glab auth login`.

When you run `glab` from **outside** a GitLab checkout — no `origin` to infer the
host from — target the host explicitly with `--hostname <host>`. That flag is
valid on **`glab api`** only; porcelain subcommands (`glab mr view`, `glab issue
view`, …) reject it with *"Unknown flag"*. So when you need to name the host,
reach for the `glab api` form of the operation rather than its porcelain
shorthand.

## Targeting a repo that isn't the working directory

Every form below defaults to the repo backing the current directory. When the
work targets a *different* repo — you're in repo A but operating on a CR in repo
B — retarget explicitly rather than relying on cwd (which files the operation
against the wrong project):

| Command form | How to retarget |
|---|---|
| `git …` | `git -C <path> …` |
| `gh` subcommand (`gh pr view`, `gh pr edit`, …) | `-R [HOST/]OWNER/REPO` |
| `glab` subcommand (`glab mr view`, …) | `-R OWNER/REPO` (full URL/Git URL also accepted) |
| `glab api projects/:fullpath/…` | **no `-R`** — substitute the URL-encoded project for `:fullpath` (e.g. `group%2Fproject`), plus `--hostname <host>` for self-hosted |

Derive `OWNER/REPO` and the host once from `git -C <path> remote get-url origin`.

**`anchor`'s helper scripts take `--repo <path>` instead.**
`prepare-review.sh`, `squash-check.sh`, `look-ahead.sh`, `review-diff.sh`, and
`pipeline-status.sh` `cd` into the given checkout for their (single-process) run,
so every git/`gh`/`glab` call inside them targets it with no per-command flag —
and `glab mr create` works because it runs *inside* the target checkout (passing
it `-R` is ignored and creates against the cwd repo → a `422` fork-mismatch).
Reach for the per-command flags above only for forge operations a skill runs
directly across separate Bash calls, where there's no persistent `cd`.

## Resolving a named target repo

The forms above take a *path*. When the user instead names a target — "file this
against `payments-api`", "open the MR in `customer-svc`" — resolve the name rather
than guessing from cwd or improvising a `-R` slug:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/resolve-target.sh" <name>
```

It takes a remote URL, a `owner/repo` (or `group/subgroup/repo`) slug, or a bare
name, and prints `TARGET_VIA`:

- **`resolved`** — one match, with `TARGET_URL`, `TARGET_FORGE`, `TARGET_HOST`,
  `TARGET_PROJECT`, `TARGET_LOCAL`. Use `TARGET_PROJECT` / `TARGET_HOST` with the
  per-command forms above (`gh -R`, `glab :fullpath` + `--hostname`), and
  `TARGET_LOCAL` as the checkout for anything needing a work tree.
- **`ambiguous`** — `TARGET_CANDIDATES` (`[{key,url,local}]`); prompt the user. A
  bare name can live on more than one forge, or twice on one.
- **`cwd`** — nothing matched; fall back to the cwd `origin`. `TARGET_NOTE`
  separates "no repo by that name" from "no authenticated forge to ask".

A bare name is matched against every repo you can reach on each host `gh` and
`glab` report you're logged in to, on the **basename, exactly**. A URL or a
host-qualified path carries its own facts and costs no forge call at all.

**Local vs remote-only.** `TARGET_LOCAL` holds the working directory's repo when
its `origin` is the repo that resolved, and is empty otherwise — anywhere else on
the machine the repo might be cloned is unknown here. Pure-remote operations —
filing/updating an issue, describing or querying a CR — work fine remote-only via
`-R` / `:fullpath`. Operations that need a work tree — committing, pushing,
opening a CR (there must be a branch to push) — require a checkout: pass
`TARGET_LOCAL` as `--repo <path>` when present, and when it's empty ask for an
explicit `--repo <path>` rather than proceeding.

## Linking an ordering dependency between CRs

When one CR must land *after* another (a shared library before its consumer; a
config that points at the consumer), record the ordering on the forge — not only
in prose — so the two can't merge out of order.

**GitLab — a real, enforced dependency** (Premium/Ultimate; the `/blocks`
sub-resource, GitLab ≥ 17.5). Mark the dependent MR blocked by its predecessor:

```bash
glab api -X POST "projects/:fullpath/merge_requests/<iid>/blocks" \
  -F blocking_merge_request_iid=<predecessor-iid> \
  -F blocking_project_id=<predecessor-project-id>   # omit when same project
```

Related endpoints: `GET …/merge_requests/<iid>/blocks` (what this MR waits on),
`GET …/merge_requests/<iid>/blockees` (what waits on it), `DELETE
…/merge_requests/<iid>/blocks/<block_id>`. Use the `glab api` form (there's no
`glab mr` porcelain verb for blocks); add `--hostname <host>` for a non-cwd or
self-hosted instance.

**Detect-by-attempt, degrade cleanly** — don't pre-probe the tier/version, just
read the status:

| Status | Meaning | Do |
|---|---|---|
| `201` | dependency created | done |
| `409` | already linked | treat as success |
| `404` | instance predates the `/blocks` API (< 17.5) | fall back to the prose reference |
| `403` | not Premium/Ultimate, or no permission | fall back to the prose reference |

**GitHub — no native cross-PR dependency exists.** There's nothing to set; the
ordering lives in the description as a prose reference, which the forge does *not*
enforce. (GitHub has "blocked by" for issues, not PRs.)

**The prose reference (both forges, always when a dependency exists).** Add a line
to the description: `Depends on !<iid>` (GitLab) / `Depends on #<num>` (GitHub) —
bare, so it autolinks — and nothing more. A predecessor in another project takes
its full reference (`<group>/<project>!<iid>`) or its URL, since a bare `!<iid>`
links to that number in the current project. On GitLab this *complements* the
enforced block; on GitHub (or a GitLab fall-back) it's the only signal. Either
way, don't narrate whether the forge enforces the order: that's a tooling
limitation, not something the reviewer needs from the description. Where it
matters, tell the author in the session instead.

## Linking a stack of CRs

A chain of CRs, each targeting the branch below, orders them for git. Whether
the forge also holds them as a stack differs by forge.

**GitHub — a stack is its own object.** The stack view on each PR and a stack
number appear only once the PRs are linked. `gh` has no stack verb; the
[github/gh-stack](https://gh.io/stacks) extension supplies one, and its `link`
works on existing PRs without its own local tracking. `scripts/stack.sh link`
wraps it: `/anchor:prepare-review` runs it on a stacked PR it just opened, and
`/anchor:stack link` on a stack that already exists:

```bash
gh stack --version                                  # fails when the extension is missing
gh stack link --base <default-branch> <n> <n> ...   # PR numbers, bottom to top
```

Read whether PRs are already in a stack over GraphQL; a host whose schema
predates stacks answers `Field 'stack' doesn't exist on type 'PullRequest'`:

```bash
gh api graphql -F owner='{owner}' -F name='{repo}' -f query='
  query($owner: String!, $name: String!) { repository(owner: $owner, name: $name) {
    p1: pullRequest(number: <n>) { stack { number } } } }'
```

**GitLab — the chained targets are the stack.** `glab stack` tracks a stack
locally and chains the MR targets, the same chain `scripts/stack.sh` reads.

## Merging a stack of CRs

**GitHub can land a linked stack in one operation.** `gh stack merge` (gh-stack
extension) merges every PR of the stack, or every PR up to a chosen one, into
the base, all or nothing, with any of the repo's methods; a merge queue takes
the stack as one unit. It has no head guard, so read each PR's head right
before it. A bare number is read as a stack number first, then a PR number, so
pass the stack's number to merge it whole:

```bash
gh stack merge <stack-number> --yes --merge     # or --squash, --rebase
```

**GitLab has no stack merge.** `glab stack` (experimental) creates, syncs, and
reorders a stack but has no merge subcommand. Each MR lands on its own, from the
bottom.

**One at a time, retarget the next CR before the merge below it.** Deleting the
merged branch strands the CR that targets it: GitHub closes a PR whose base is
deleted unless it retargets it, and GitLab's retarget on source-branch removal
depends on the instance. Move it first:

```bash
gh pr edit <next> --base <default-branch>
glab mr update <next> --target-branch <default-branch>
```

**A retarget can reset the CR's approvals.** Moving a CR onto a new target
changes its diff base, and a forge configured to reset approvals on change can
treat that as one: on GitLab, a stacked MR retargeted onto the default branch
after the MR below merged has come back with its approvals removed. Expect the
CR above to need approving again before it can land.

Landing one at a time keeps the branches above valid only where the merge
leaves their commits in the default branch: a merge commit on either forge, or
GitLab's fast-forward. A squash or a rebase merge lands new commits, and
GitLab's semi-linear method and a GitHub base requiring up-to-date PRs refuse
the next CR until it is rebased. `scripts/merge-stack.sh` decides which applies.

## Defaults `anchor` applies

When `anchor` creates a CR or an issue on your behalf, it applies these defaults.
They reflect a single-maintainer-friendly workflow; adjust per project as
needed.

| Default | GitHub | GitLab |
|---|---|---|
| **Create CRs as draft** | `gh pr create --draft` | `glab mr create --draft` |
| **Assign to yourself** | `--assignee @me` | `--assignee <username>` (see below) |
| **Delete source branch after merge** | no per-PR field — the repo-wide `deleteBranchOnMerge`, plus `--delete-branch` at merge | `glab mr create --remove-source-branch` |
| **Assign issues to yourself** | `gh issue create --assignee @me` | `glab issue update <iid> --assignee <username>` after an API-form create |

GitLab has no `@me` shorthand. Capture your username once and reuse it
(`glab` has no `--jq` flag, so pipe to `jq`):

```bash
glab api user | jq -r '.username'
# → chris
```

**`glab api` has no `key[]=value` array syntax** (unlike `gh api`): a flat
`-F "assignee_ids[]=122"` goes up as a literal key GitLab silently ignores —
no error, the MR or issue just lands unassigned. For array-valued fields,
either run a follow-up command that takes usernames (`glab mr update <iid>
--assignee <username>`, `glab issue update <iid> --assignee <username>`) or
pass a JSON body via `--input` (the same trap exists for nested objects —
see the line-anchored discussion section).

## Multi-line bodies: write a file, pass it with -F / --body-file

For any body with tables, code blocks, or fenced content, write it to a temp
file and reference the file — no command substitution, no escape gymnastics.

Pick the path with `mktemp -u` — `-u` prints a unique name *without* creating
the file, so a follow-up `Write` treats it as fresh, and a random name won't
clobber a parallel session that hardcodes the same path. Keep the `XXXXXX`
**trailing** and append the suffix *outside* the template: BSD/macOS mktemp only
replaces a trailing run, so it takes `cr-body.XXXXXX.md` as a literal filename
(creating `cr-body.XXXXXX.md` verbatim, then colliding on it the next run —
`mkstemp failed … File exists`), whereas `$(mktemp -u …XXXXXX).md` behaves the
same on GNU, BSD, and Git Bash:

```bash
echo "$(mktemp -u /tmp/cr-body.XXXXXX).md"
# → /tmp/cr-body.aB3xKp.md
```

The `/tmp` is literal rather than `${TMPDIR:-/tmp}`: a caller grants paths by
prefix, and on macOS `TMPDIR` is always set, so the template resolves to
`/var/folders/…` and misses an `Edit(//tmp/**)` grant. See
[temp-paths](/guides/temp-paths) for the platform table, the allow rules to pair
with it, and why anchor's own scripts honor `$TMPDIR` where this guidance does
not.

Run inner commands (like the `glab api user` id lookup) as their own step and
reuse the captured value — chaining with `$(…)` or `;`/`&&` trips structural
safety gates in some agents and prompts unnecessarily.

## Forge autolink traps

For the renderer-general markdown gotchas — character escaping, nested code
fences, mermaid, collapsible `<details>`, tables in lists — see the bundled
`markdown-gotchas.md`. This section covers the forge-specific autolink trap:
output that links the wrong target, invisible in the markdown source until
rendered.

**Cross-project references need the full URL.** The `#NNNN` (issue), `!NNNN`
(MR), and `@name` (user) shortcuts resolve *within the current project*. In an
MR, a bare `#1234` autolinks to issue 1234 of that MR's project — not to a
same-numbered item in another project. CI/deploy pipelines routinely live in a
different project than the MR, so any reference to a pipeline, issue, or CR
outside the current project must use the full URL. The bare shortcut silently
links the wrong thing.

## PR create (GitHub)

`/anchor:prepare-review` runs this through `scripts/prepare-review.sh --open`.
anchor's `PreToolUse` hook denies the raw call (`[anchor:route-cr]`), so the
block below is what the script runs, not a step to take by hand.

```bash
# 1. Write the body to a unique temp path (see above).
# 2. Create the draft PR, assigned to you.
gh pr create \
  --draft \
  --title "PR title" \
  --body-file /tmp/cr-body.aB3xKp.md \
  --assignee @me
```

**GitHub has no per-PR branch-deletion preference** — `gh pr create` exposes no
flag for it and the PR object carries no field, so the create call can't set what
`glab mr create --remove-source-branch` sets on an MR. The standing setting is
repo-wide:

```bash
gh repo view --json deleteBranchOnMerge     # read it
gh repo edit --delete-branch-on-merge       # turn it on — every PR in the repo, needs admin
```

With it off, the branch survives any merge that doesn't pass `--delete-branch`
(the web UI, a bare `gh pr merge`, auto-merge). `/anchor:prepare-review` reports
the setting as `DELETE_BRANCH_ON_MERGE` and offers the repo edit; `/anchor:merge`
passes `--delete-branch` regardless.

## MR create (GitLab)

`/anchor:prepare-review` runs this through `scripts/prepare-review.sh --open`.
anchor's `PreToolUse` hook denies the raw call (`[anchor:route-cr]`), so what
follows is what the script runs, not a step to take by hand.

`glab mr create -d` only accepts a `<string>` (or opens an interactive editor —
undriveable from an agent), so use the API form for a file-sourced body:

```bash
# 1. Capture your username and the current branch.
glab api user | jq -r '.username'    # → chris
git branch --show-current            # → my-feature-branch

# 2. Write the body to a unique temp path, then POST the MR.
#    (No assignee here — glab api can't encode array fields; see the note
#    under "Defaults `anchor` applies".)
glab api -X POST projects/:fullpath/merge_requests \
  -F title="MR title" \
  -F "description=@/tmp/cr-body.aB3xKp.md" \
  -F source_branch="my-feature-branch" \
  -F target_branch="main" \
  -F remove_source_branch=true \
  -F draft=true

# 3. Assign it to yourself (capture <iid> from step 2's response).
glab mr update <iid> --assignee chris
```

To set branch deletion on an MR that was opened without it, use the API form —
`glab mr update --remove-source-branch` is documented as a *toggle*, so on an MR
that already has the flag it turns it off:

```bash
glab api -X PUT projects/:fullpath/merge_requests/<iid> -F remove_source_branch=true
```

Reading it back: the MR object carries `should_remove_source_branch` (what the
create/update set) and `force_remove_source_branch` (the project forcing it for
every MR) — either one true means the branch goes.

## Resolving the CR template a project inherits

The forges disagree about where an inherited template lives, and neither puts it
where a namespace walk would look.

**GitLab resolves the hierarchy for you.** One endpoint answers with every
template the project may use — its own, its parent group's, and the instance's:

```bash
glab api projects/:fullpath/templates/merge_requests            # [{key, name}, …]
glab api "projects/:fullpath/templates/merge_requests/<name>"   # {name, content}
```

Group templates live in a single **file-template project** the group designates
(a direct child of the group, Premium and up) — *not* in each ancestor's own
`.gitlab/merge_request_templates/`, so reading ancestors finds nothing. Two
things to know about the listing: the name is a path segment and template names
carry spaces (`Merge Request`), so percent-encode it; and the file-template
project itself lists its templates **twice** (once as its own, once as the
group's), so dedupe by name before counting.

Above every file source sits the project's own default-description-template
setting, which GitLab ranks first:

```bash
glab api projects/:fullpath | jq -r '.merge_requests_template'
```

**GitHub has no hierarchy** — one `.github` repo under the same owner, and it
must be public. There's no resolved-template endpoint, so read the file
directly, trying `.github/` then the root then `docs/` (the order GitHub itself
searches). The raw `Accept` header returns the body without the contents API's
base64, whose decode flag differs between GNU and BSD `base64`:

```bash
gh repo view --json owner --jq '.owner.login'
gh api "repos/<owner>/.github/contents/.github/pull_request_template.md" \
  -H "Accept: application/vnd.github.raw"
```

GitHub honors a template at six repo-local paths, not two:
`pull_request_template.md` under `.github/`, the root, or `docs/`, and a
`PULL_REQUEST_TEMPLATE/` directory in any of the three. GitHub has no
`default.md` convention for that directory — the author picks via a `?template=`
query parameter — while GitLab's `Default.md` is real and case-insensitive.

A level that 403s is a miss, not an error: permissions on an ancestor or the
instance are routinely tighter than on the project, so fall through to the next
level rather than failing the run.

## Back up before an overwrite

Any call below that edits an existing issue, CR, or milestone replaces what the
forge held, so save it first (FORGE-13):

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/forge-backup.sh" --kind <issue|cr|milestone> --id <n> \
  --expect-url <url> [--repo <path>] [--project <TARGET_PROJECT>] [--hostname <host>]
```

`--expect-url` is the url of the item you presented for approval. The script
saves the whole object as JSON under `.git/anchor/backups/` and prints
`BACKUP_SAVED=1` when the saved item is that one; write only then. It reports no
path, since there is nothing for the user to do with one until they ask for an
undo. A `BACKUP_ERROR=` line means the read failed or the number reached another
item (the line names both, and the saved copy), so stop rather than write. A GitLab milestone goes by its `id`, every
other kind by the number the forge shows. `prepare-review.sh --write` saves the
description it replaces, and `review-status.sh record` and `mark-ready.sh` save
the whole CR, each without reporting it, so their callers don't call this for
those writes. A label or milestone edit after `--write` still does.

## CR description update from a file

Editing the body of an existing CR. Back it up first (see above).

This is what `prepare-review.sh --write` runs, recorded for the gaps between the
forms. A session doesn't run it directly: anchor's `PreToolUse` guard denies a
raw description write (and a raw `gh pr create` / `glab mr create`) as
`[anchor:route-cr]` and sends it to `/anchor:prepare-review`, which checks the
branch carries the code the description describes before it writes.

```bash
# GitHub
gh pr edit <num> --body-file /tmp/cr-body.aB3xKp.md

# GitLab — `glab mr update -d` doesn't accept a file; use the API form.
glab api -X PUT projects/:fullpath/merge_requests/<iid> \
  -F "description=@/tmp/cr-body.aB3xKp.md"
```

## Mark a CR ready, and request reviewers

The final sign-off of a self-review: the author is happy with their own
change and wants eyes on it. Both halves are separate calls, and neither is
implied by the other — marking a CR ready does not name who should look at it.

```bash
# GitHub — ready, then reviewers (a team goes as ORG/team-slug).
gh pr ready <num>
gh pr edit <num> --add-reviewer monalisa,hubot

# GitLab — ready, then reviewers (comma-separated, or a repeated flag).
glab mr update <iid> --ready
glab mr update <iid> --reviewer alice,bob
```

Both name the target state rather than toggling it — the inverse is its own flag
(`gh pr ready --undo`, `glab mr update --draft`) — so running them on a CR that
is already ready doesn't send it back to draft, unlike `--remove-source-branch`
(see MR create above).

`anchor`'s own path to the ready half is
`${CLAUDE_PLUGIN_ROOT}/scripts/mark-ready.sh --forge <forge> --cr <num>`, which
covers both forges, reads the flag before touching it, and announces `cr.ready`.
Use it rather than the bare call, so a CR someone already marked ready comes back
as `ALREADY_READY=1` instead of as a transition this run reported making. The
reviewer half has no helper and stays on the calls above.

Two `glab` details worth knowing before reaching for the API form:

- **`--reviewer` replaces** the existing reviewer list by default. Prefix a
  username with `+` to add to it, `-` or `!` to remove — `--reviewer +carol`.
- **Reviewers and assignees are different fields.** `--assignee` sets who owns
  the MR (which `anchor` sets to the author at create time); `--reviewer` sets
  who is being asked to look. GitHub splits them the same way,
  `--add-assignee` / `--add-reviewer`.

Unlike the array-valued create-time fields, these porcelain flags do encode
multiple users correctly, so there is no need for the `glab api` form here.

## Check a CR's mergeable state

Before merging, read whether the forge considers the CR landable — conflicts or a
behind-base branch make the merge fail (or require a rebase first, which
`/anchor:prepare-review` owns).

```bash
# GitHub — mergeable is MERGEABLE / CONFLICTING / UNKNOWN;
# mergeStateStatus is CLEAN / BLOCKED / BEHIND / DIRTY / UNSTABLE / DRAFT / HAS_HOOKS.
gh pr view <num> --json mergeable,mergeStateStatus

# GitLab — detailed_merge_status is the single summarizing field (newer GitLab);
# merge_status (mergeable / cannot_be_merged) is the older fallback.
glab mr view <iid> --output json | jq '{detailed_merge_status, merge_status}'
```

GitLab's `detailed_merge_status` folds several gates into one value: `mergeable`,
`conflict` / `need_rebase` (not landable — rebase first), and the gate-not-met
states `not_approved`, `ci_still_running`, `ci_must_pass`, `discussions_not_resolved`,
`draft_status` (which the approval / pipeline / thread / draft checks below read
individually). On GitHub, `mergeStateStatus` of `BEHIND` means rebase-first,
`DIRTY` means conflicts, `BLOCKED` means a required gate (review/checks) isn't met.

## Check a CR's approvals

```bash
# GitHub — reviewDecision is APPROVED / REVIEW_REQUIRED / CHANGES_REQUESTED,
# or null when the repo requires no reviews (nothing to satisfy).
gh pr view <num> --json reviewDecision --jq '.reviewDecision'

# GitLab — the approvals sub-resource: approved (bool), approvals_required,
# approvals_left (0 when satisfied), approved_by[].
glab api "projects/:fullpath/merge_requests/<iid>/approvals" \
  | jq '{approved, approvals_required, approvals_left, by: [.approved_by[].user.username]}'
```

A GitHub `reviewDecision` of `null` and a GitLab `approvals_required` of `0` both
mean the repo has no approval rules — there's nothing to satisfy, so don't invent a
requirement.

## Merge a CR

Land an open CR into its target branch. Delete the source branch as part of the
merge (`--delete-branch` / `--remove-source-branch`) — on GitHub this is the only
place the branch gets cleaned up unless the repo-wide setting is on, and on GitLab
it repeats what the create call set. Guard the merge on the head SHA so a commit
that landed after you last looked can't sneak in unreviewed
(`--match-head-commit` / `--sha`).

```bash
# GitHub — pick exactly one strategy flag.
gh pr merge <num> --merge  --delete-branch --match-head-commit <sha>   # preserve commits
gh pr merge <num> --squash --delete-branch --match-head-commit <sha>   # squash into one
gh pr merge <num> --rebase --delete-branch --match-head-commit <sha>   # rebase, no merge commit

# GitLab — no --squash/--rebase flag means the project's configured merge method
# (merge commit / semi-linear / fast-forward). --yes skips the confirm prompt.
# glab enables auto-merge when a pipeline is running, so pass --auto-merge=false
# to merge immediately (the pipeline gate is already checked before this point).
glab mr merge <iid> --remove-source-branch --sha <sha> --yes --auto-merge=false          # preserve
glab mr merge <iid> --squash --remove-source-branch --sha <sha> --yes --auto-merge=false # squash
```

**Which strategies a repo allows.** GitHub enables merge/squash/rebase per repo
setting; a disabled strategy rejects the merge. Read them before offering a choice:

```bash
gh repo view --json mergeCommitAllowed,squashMergeAllowed,rebaseMergeAllowed
```

On GitLab the merge method (merge commit vs. semi-linear vs. fast-forward) is a
project setting, not a per-merge flag — `glab mr merge` follows it; `--squash` /
`--rebase` are the only per-merge overrides:

```bash
glab api projects/:fullpath | jq '{merge_method, squash_option}'
```

`merge_method` is `merge` / `rebase_merge` (semi-linear) / `ff` (fast-forward);
`squash_option` (`never` / `always` / `default_on` / `default_off`) says whether
squash is offered and its default. For `default_on` / `default_off` the author's
per-MR checkbox decides — read the MR's `squash` field to see which way it's set:

```bash
glab mr view <iid> --output json | jq '{squash}'
```

## Read back what a merge landed

A merge produces two facts the run that performed it doesn't hold: when the forge
recorded it, and which commit it landed as. `/anchor:merge` announces both, so
they come from the forge rather than from the local clock and the pre-merge head.

```bash
# GitHub
gh pr view <num> --json url,title,mergedAt,mergeCommit \
  | jq -r '[.url, .title, .mergedAt, (.mergeCommit.oid // "")] | @tsv'

# GitLab
glab mr view <iid> --output json \
  | jq -r '[.web_url, .title, .merged_at,
            (.merge_commit_sha // .squash_commit_sha // .sha)] | @tsv'
```

The landed commit sits under a different field per method, which is why both
reads take the first one the forge filled in. On GitLab a squashed MR can carry
`merge_commit_sha` and `squash_commit_sha` at once, and `sha` is the head to fall
back on; on GitHub the resulting commit is `mergeCommit.oid`, absent where the
forge reports none.

## Dispatch a release workflow

The publish step for the `dispatch-triggered` model (see
`guides/release-models.md`): the workflow derives the version, tags, and
publishes, so the only thing to get right here is the input name. It comes from
the recon block's `RELEASE_DISPATCH_BUMP_INPUT` — a workflow is free to call it
anything, and `bump` is a convention rather than a contract. `/anchor:release`
runs it through `scripts/release-publish.sh --dispatch`; anchor's `PreToolUse`
hook denies the raw call on a release workflow, so the invocation below is what
the script runs, not a step to take by hand:

```bash
# GitHub — one -f per input. The workflow file is named by path or by basename;
# the default branch's copy is the one that runs unless --ref says otherwise.
gh workflow run <workflow> -f <bump-input>=minor

# What the workflow declares, when the recon block isn't at hand:
gh workflow view <workflow> --yaml

# The dispatch prints nothing and exits as soon as the run is queued, so the run
# has to be found before it can be watched. It is not the newest run for the
# commit — the projection and test jobs share that commit:
gh run list --workflow <workflow> --limit 1 --json databaseId,status,url
```

A wrong input name fails at the API rather than in the run, so nothing is
published while you work it out:

```text
HTTP 422: Unexpected inputs provided: ["bogus"]
```

Omitting a required one is rejected the same way, before the run starts. Both are
argument errors rather than authorization ones — read the name off the workflow
instead of retrying.

GitLab has no equivalent for a tag-gated pipeline. Its nearest shape is a
manual job in a pipeline that already exists (`glab ci run --variables k:v` for
a fresh one), which is a different model — a repo that publishes that way is
documenting a path the four inferred models don't cover.

## Publish a release

Creating a release is the publish step for the `release-triggered` and
`tag-triggered` models (see `guides/release-models.md`). `/anchor:release` runs
it through `scripts/release-publish.sh --release`, and anchor's `PreToolUse` hook
denies a raw `release create`. Pass the notes by file —
they are multi-line prose, and the body is what a release-triggered workflow
proxies into the changelog verbatim:

```bash
# GitHub — creates the tag from the default branch's tip if it doesn't exist;
# --target points that elsewhere, --verify-tag instead aborts unless the tag is
# already pushed. Never --generate-notes: a generated body lands a list of
# unrelated prior PRs in the changelog section a release workflow writes.
gh release create v<X.Y.Z> --title "v<X.Y.Z>" --notes-file <path>

# --target takes a branch name or a FULL 40-char sha. An abbreviated sha is
# rejected, and the 422 reads as a bad tag rather than a bad target:
#   tag_name is not a valid tag
#   Published releases must have a valid tag
#   Release.target_commitish is invalid
gh release create v<X.Y.Z> --title "v<X.Y.Z>" --notes-file <path> --target <full-sha>

# GitLab — same default (tags the default branch's tip when the tag is missing);
# --ref points it at a specific commit, tag, or branch instead.
glab release create v<X.Y.Z> --notes-file <path>
glab release create v<X.Y.Z> --notes-file <path> --ref <sha>
```

**Check the token can write releases before drafting.** Pushing over SSH needs no
forge token at all, so a token missing `Contents: write` (GitHub) or the
equivalent scope fails only at the create:

```bash
gh auth status                      # scopes the token carries
glab auth status
```

**Confirm what the last release actually was**, rather than inferring it from
tags alone — a tag can exist with no release attached:

```bash
gh release view --json tagName,publishedAt,isDraft
glab release list --per-page 5
```

## Read back a published release

Where CI owns the version bump, the workflow derives the version and creates the
release, so the tag this run recommended is not necessarily what published.
`/anchor:release` announces what the forge holds instead.

```bash
# The project's latest release, which is what a workflow just published.
gh release view --json url,tagName                              # GitHub
glab release view -F json | jq '{url: ._links.self, tag_name}'  # GitLab

# A named tag, where the caller set it.
gh release view v1.2.0 --json url,tagName
glab release view v1.2.0 -F json | jq '{url: ._links.self, tag_name}'
```

Both take the latest release with the tag omitted. Two gaps between them past
that: `glab` spells the JSON switch `-F json` (`--output`), where `gh` takes
`--json <fields>`; and **GitLab's release object has no `url` field** — the web
address is `_links.self`, so asking for `.url` returns null, which is the shape
most likely to be announced as an empty string without anyone noticing.

## Issue list

Listing/ranking issues. The `backlog` skill does this through
`scripts/backlog.sh`, which also ties each issue to its CRs and branches (below).
Fetch as JSON and rank client-side: neither CLI sorts by two keys in one pass.
The description comes back in the same call (`body` on GitHub, which `--json`
has to name; `description` on GitLab, always present), so a summary of each
issue needs no `issue view` per issue.

```bash
# GitHub — assigned to me, open
gh issue list --assignee "@me" --state open --limit 50 \
  --json number,title,url,state,updatedAt,createdAt,milestone,labels,assignees

# GitLab — assigned to me (open is glab's default; --closed / --all widen it)
glab issue list --assignee=@me --output json --per-page 50
```

Filter flags:

| | GitHub | GitLab |
|--|--------|--------|
| **Unassigned** | `--search "no:assignee"` | *(no direct flag; use `--not-assignee <user>` or filter the JSON)* |
| **By assignee** | `--assignee <login>` | `--assignee <username>` |
| **By label** | `--label <name>` (repeatable) | `--label <name>` (comma-sep or repeatable) |
| **Include closed** | `--state all` (or `--state closed`) | `--all` (or `--closed`) |
| **By author** | `--author <login>` | `--author <username>` |

Known gaps:

- **No per-issue due date on GitHub.** Only milestones carry `dueOn` (via
  `--json milestone`); an issue's "due" is its milestone's due date, or absent.
  GitLab issues have a native `due_date`.
- **`glab` has no clean "unassigned" filter.** `--not-assignee` excludes a named
  user; a true "no assignee" view means filtering the JSON (`.assignees | length == 0`).
- **Compound rank isn't a CLI flag.** `glab --order` takes one field; `gh` sorts
  only via `--search "sort:…"`. For "due, then updated," rank locally with a
  stable two-pass sort — sort by the secondary key, then the primary:
  `jq 'sort_by(.updatedAt) | reverse | sort_by(.milestone.dueOn // "9999-12-31")'`
  (GitHub) / `jq 'sort_by(.updated_at) | reverse | sort_by(.due_date // "9999-12-31")'`
  (GitLab). The far-future sentinel sorts undated issues last.

Tying an issue to the CRs that carry it:

| | GitHub | GitLab |
|--|--------|--------|
| **Closing links** | `gh pr list --json closingIssuesReferences`, which an older `gh` rejects as an unknown field | not in `glab mr list` output; per MR it is `merge_requests/:iid/closes_issues`, one call each, so `backlog.sh` reads closing keywords from the description instead |
| **Head commit** | `headRefOid` | `sha` |
| **Draft** | `isDraft` | `draft` (`work_in_progress` on older servers) |
| **Merged CRs** | `gh pr list --state merged` | `glab mr list --merged` |

A closing keyword closes nothing when the CR merges into a branch other than the
default, on either forge, which is how an issue ends up open after the CR that
closes it has merged.

## Issue create

```bash
# GitHub
gh issue create \
  --title "Issue title" \
  --body-file /tmp/issue-body.aB3xKp.md \
  --assignee @me

# GitLab (API form so the body can come from a file; assignee is a
# follow-up — glab api can't encode array fields)
glab api -X POST projects/:fullpath/issues \
  -F title="Issue title" \
  -F "description=@/tmp/issue-body.aB3xKp.md"

glab issue update <iid> --assignee <username>
```

## Issue description update from a file

Editing the body of an existing issue, backed up first ("Back up before an
overwrite"). To diff a new draft against what's live,
fetch the current body first (`gh issue view <num> --json body --jq '.body'`;
`glab issue view <iid> --output json | jq -r '.description'`).

```bash
# GitHub
gh issue edit <num> --body-file /tmp/issue-body.aB3xKp.md

# GitLab — the API form takes a file (the porcelain `glab issue update` does not).
glab api -X PUT projects/:fullpath/issues/<iid> \
  -F "description=@/tmp/issue-body.aB3xKp.md"
```

## Labels and milestones

Applied to an issue when it's filed or updated (the `issue` skill), and to a CR
once its description lands (`prepare-review`). Read the sets first — both CLIs
take a **name**, so a value that isn't in the project's set is either an error or
a brand-new label nobody asked for.

```bash
# GitHub — labels, then milestones
gh label list --limit 100 --json name,description
gh api 'repos/{owner}/{repo}/milestones?state=open&per_page=50' \
  --jq '.[] | "\(.title)\t\(.due_on)\t\(.description)"'

# GitLab
glab label list --output json
glab milestone list --state active --output json
```

Applying them:

| | GitHub | GitLab |
|--|--------|--------|
| **Issue, on create** | `--label <name>` (repeatable), `--milestone <title>` | `--label a,b` / `-m <title>` on `glab issue create`; from the API form, `-F labels=a,b` — but the milestone wants a numeric `milestone_id`, so set it in the `glab issue update` follow-up |
| **Issue, on edit** | `--add-label <name>` / `--remove-label <name>`; `--milestone <title>` replaces, `--remove-milestone` clears | `--label a,b` adds, `--unlabel a,b` removes; `-m <title>` sets, `-m ""` clears |
| **CR** | `gh pr edit <num> --add-label <name> --milestone <title>` (same flag split as `issue edit`) | `glab mr update <iid> --label a,b --milestone <title>` (`--label` adds, `--unlabel` removes) |
| **Read what's set** | `gh issue view <num> --json labels,milestone` · `gh pr view <num> --json labels,milestone` | `glab issue view <iid> --output json` / `glab mr view <iid> --output json` (`.labels`, `.milestone`) |

Known gaps:

- **`gh` has no `milestone` command.** The list comes from the REST API
  (`gh api repos/{owner}/{repo}/milestones`); `--milestone` on `create`/`edit`
  still takes the title, not the number.
- **`gh` resolves `--milestone` against open milestones only.** Assigning a
  closed one, as when filing a shipped issue under the release it went out in,
  fails with `'<title>' not found`. Set it by number through the API:

  ```bash
  gh api 'repos/{owner}/{repo}/milestones?state=closed&per_page=100' \
    --jq '.[] | "\(.number)\t\(.title)"'
  gh api -X PATCH repos/{owner}/{repo}/issues/<num> -F milestone=<number>
  ```

  `glab issue update -m <title>` accepts a closed milestone as it is.
- **`gh issue edit` has no `--label`.** It's `--add-label` / `--remove-label`
  there, while `create` uses `--label` — the same word means different things on
  the two subcommands.
- **GitLab milestones can be group-level.** `glab milestone list` returns the
  project's own; `--group <path> --include-ancestors` reaches the ones a project
  inherits, which is where a release milestone usually lives in a group.
- **The GitLab issues API can't take the milestone by title.** `POST
  projects/:fullpath/issues` wants `milestone_id`, so `anchor` sets labels and
  milestone in the `glab issue update <iid>` call it already makes for the
  assignee.

## Milestone create and edit

A release plan creates the milestones it ships into and adjusts the ones already
open: the title, the due date, the description.

```bash
# GitHub — create, then edit by number (from the list call above).
gh api -X POST repos/{owner}/{repo}/milestones \
  -f title='<title>' -f due_on=<YYYY-MM-DD>T12:00:00Z \
  -F description=@/tmp/milestone-desc.aB3xKp.md
gh api -X PATCH repos/{owner}/{repo}/milestones/<number> \
  -f title='<title>' -f due_on=<YYYY-MM-DD>T12:00:00Z \
  -F description=@/tmp/milestone-desc.aB3xKp.md

# GitLab — create, then edit by the milestone's id.
glab api -X POST projects/:fullpath/milestones \
  -f title='<title>' -f due_date=<YYYY-MM-DD> \
  -F description=@/tmp/milestone-desc.aB3xKp.md
glab api -X PUT projects/:fullpath/milestones/<id> \
  -f title='<title>' -f due_date=<YYYY-MM-DD> \
  -F description=@/tmp/milestone-desc.aB3xKp.md
```

Send only the fields that change on an edit; both forges leave the rest alone.
Back up a milestone before editing it ("Back up before an overwrite").
Closing is an edit too:

```bash
gh api -X PATCH repos/{owner}/{repo}/milestones/<number> -f state=closed    # open to reopen
glab api -X PUT projects/:fullpath/milestones/<id> -f state_event=close     # activate to reopen
```

Known gaps:

- **GitHub's create shifts a midnight-UTC due date back a day.** `POST` reads
  `due_on` as UTC-8 and keeps that date, so `<date>T00:00:00Z` (anything before
  08:00 UTC) stores the day before. `PATCH` keeps the UTC date. Send noon UTC on
  both, so either path stores the date you meant; a bare date is a 422.
- **GitLab's due date is a date.** `due_date` takes `YYYY-MM-DD` and stores it as
  sent. The porcelain `glab milestone create` / `edit --due-date` takes the same
  form; `create` rejects a timestamp, though its `--help` asks for one.
- **GitLab edits by `id`, not `iid`.** The milestone's `id` is the global one in
  the list and create responses; the `iid` in its web URL is not what
  `PUT …/milestones/<id>` or `glab milestone edit <id>` takes.
- **`glab milestone create` ignores the host in `-R`.** Outside a GitLab
  checkout it posts to gitlab.com even when `-R` names another host. Use the `glab api` form
  with `--hostname <host>`.

## Issue / CR comment from a file

`glab issue note` / `glab mr note` only accept `-m <string>` or open an editor.
Use the API form for a file-sourced comment:

```bash
glab api -X POST "projects/:fullpath/merge_requests/<iid>/notes" \
  -F "body=@/tmp/comment.aB3xKp.md"
```

`gh` accepts a file directly: `gh pr comment <num> --body-file <path>`.

## Fetch a CR's head without checking it out

Both forges publish every CR head under a read-only ref namespace on `origin`,
so reviewing someone else's change needs no extra remote, no branch checkout,
and works when the CR came from a fork:

```bash
git fetch origin "+refs/pull/<num>/head:refs/anchor-review/<num>"            # GitHub
git fetch origin "+refs/merge-requests/<iid>/head:refs/anchor-review/<iid>"  # GitLab
```

Diff it with the three-dot form against the base the forge reports
(`baseRefOid` / `diff_refs.base_sha`), which resolves the merge base rather than
mixing in commits that landed on the target branch since.

## Line-anchored MR discussion (GitLab)

`glab mr note` posts a general discussion. To anchor a comment to a specific
line of the diff, hit the discussions endpoint with a nested `position` object.
Flat `-F "position[...]=..."` is silently dropped (the note posts unanchored) —
build a JSON file and pass it via `--input`.

```bash
# 1. Get the MR's diff_refs (the SHAs the position pins to).
glab api projects/:fullpath/merge_requests/<iid> | jq '.diff_refs'
# → {"base_sha":"…","head_sha":"…","start_sha":"…"}

# 2. Write the payload (use new_line for additions; include old_line for
#    modified/deleted lines), then POST with an explicit Content-Type.
cat > /tmp/discussion.xY1mP3.json <<'EOF'
{
  "body": "…",
  "position": {
    "position_type": "text",
    "base_sha":  "<diff_refs.base_sha>",
    "start_sha": "<diff_refs.start_sha>",
    "head_sha":  "<diff_refs.head_sha>",
    "new_path":  "path/to/file.ext",
    "new_line":  42
  }
}
EOF

glab api -X POST projects/:fullpath/merge_requests/<iid>/discussions \
  --input /tmp/discussion.xY1mP3.json \
  -H "Content-Type: application/json"
```

Verify the returned note is `"type": "DiffNote"` with a populated `position` —
a `DiscussionNote` with `position: null` means the position was dropped and the
comment landed unanchored.

## Line-anchored PR review comment (GitHub)

The counterpart to the GitLab form above: `line` plus `side` replace GitLab's
`position` object, and `commit_id` carries the SHA the anchor pins to. `body`,
`commit_id`, and `path` are required; `position` still exists but is deprecated
in favor of `line`.

```bash
gh api -X POST "repos/<owner>/<repo>/pulls/<num>/comments" \
  -F "body=@/tmp/finding.aB3xKp.md" \
  -f "commit_id=<head-sha>" -f "path=path/to/file.ext" \
  -F "line=42" -f "side=RIGHT"          # RIGHT = the new side, LEFT = the old
```

For a range, add `-F "start_line=<first>" -f "start_side=RIGHT"`; `line` is then
the *last* line of the range.

## Batch a whole review into one notification (GitHub)

Posting N comments individually sends the author N notifications. The reviews
endpoint takes them as one submission instead — its `body` becomes the review's
summary, and `event: COMMENT` leaves comments without recording an approval or a
change request. **Omitting `event` is not the same thing**: it leaves the review
`PENDING`, visible only to its author until separately submitted.

```bash
cat > /tmp/review.xY1mP3.json <<'EOF'
{
  "commit_id": "<head-sha>",
  "body": "the summary that leads the review",
  "event": "COMMENT",
  "comments": [
    {"path": "src/cache.js", "line": 42, "side": "RIGHT", "body": "…"}
  ]
}
EOF

gh api -X POST "repos/<owner>/<repo>/pulls/<num>/reviews" --input /tmp/review.xY1mP3.json
```

GitLab has no batch equivalent — each thread is its own POST to `discussions`.

## File-level comments: why `anchor` doesn't use them

Both forges accept a comment scoped to a whole file rather than a line, and the
two are not equally specified: GitHub documents `subject_type: file` (with `line`
then not required), while GitLab lists `file` among `position_type`'s allowed
values without saying what the rest of the position must hold. Using one and not
the other would make the same review render differently depending on where the
CR lives, so `/anchor:review` anchors to lines and posts nothing else: a comment
with no line to sit on isn't one the author can act on (REVIEW-08, REVIEW-39).
The one comment not on a line is the overall comment the user writes
themselves.

## List unresolved review threads

```bash
# GitLab — unresolved, human-authored discussions with their notes
glab api "projects/:fullpath/merge_requests/<iid>/discussions?per_page=100" \
  | jq '[.[] | select(.notes[0].system == false)
             | select([.notes[] | .resolvable and (.resolved | not)] | any)]'
```

Each discussion carries `id` (needed for replies/resolution), `notes[]`
(`id`, `author.username`, `body`), and — for line-anchored `DiffNote`s — a
`position` (`new_path`, `new_line`, `old_line`). A note has no URL field; its
page is the MR's `web_url` plus `#note_<notes[0].id>`, which opens the MR with
the thread in view.

```bash
# GitHub — review threads with resolution state (REST doesn't expose it; use GraphQL)
gh api graphql -f query='query($owner:String!,$repo:String!,$pr:Int!){
  repository(owner:$owner,name:$repo){pullRequest(number:$pr){
    reviewThreads(first:100){nodes{id isResolved path line
      comments(first:50){nodes{author{login} body databaseId url}}}}}}}' \
  -f owner=<owner> -f repo=<repo> -F pr=<num> \
  | jq '.data.repository.pullRequest.reviewThreads.nodes | map(select(.isResolved | not))'
```

A comment's `url` is its thread on the PR's Files tab
(`…/pull/<num>#discussion_r<databaseId>`); the first comment's is the thread's.

## Reply to a review thread

```bash
# GitLab — POST a note into the existing discussion (body from a file)
glab api -X POST \
  "projects/:fullpath/merge_requests/<iid>/discussions/<discussion-id>/notes" \
  -F "body=@/tmp/reply.aB3xKp.md"

# GitHub — reply to a review comment by its databaseId
gh api -X POST "repos/<owner>/<repo>/pulls/<num>/comments/<comment-id>/replies" \
  -F "body=@/tmp/reply.aB3xKp.md"
```

## Resolve / unresolve a review thread

```bash
# GitLab
glab api -X PUT \
  "projects/:fullpath/merge_requests/<iid>/discussions/<discussion-id>" \
  -F resolved=true        # false to unresolve

# GitHub — GraphQL mutation on the thread id from the listing query
gh api graphql -f query='mutation($id:ID!){
  resolveReviewThread(input:{threadId:$id}){thread{isResolved}}}' \
  -f id=<thread-id>
```

## CI / pipelines

A commit's CI run goes by different names per forge: GitHub calls it a
**workflow run** (the *Actions* tab), GitLab a **pipeline**. `anchor` uses
**pipeline** as the generic term for both — pick `gh run` on a GitHub origin,
`glab` (the pipelines API) on a GitLab one. The `/anchor:pipeline` skill and its
`${CLAUDE_PLUGIN_ROOT}/scripts/pipeline-status.sh` helper wrap the invocations
below; reach for them directly when scripting a one-off.

**Find the pipeline for a commit — ask by SHA, not by ref.** A run fired by a
published release or a pushed tag carries the *tag* as its branch, so
`--branch main` / `?ref=main` misses it even though the run is for that commit.
Both forges filter by commit directly:

```bash
# GitHub — every run for the commit, whatever ref triggered it.
gh api "repos/{owner}/{repo}/actions/runs?head_sha=<sha>&per_page=100" \
  | jq -c '.workflow_runs[] | {id, name, path, status, conclusion, html_url}'

# GitLab — the pipelines API filters by sha.
glab api "projects/:fullpath/pipelines?sha=<sha>&per_page=1" \
  | jq '.[0]'   # → {id, status, web_url, sha, ...}
```

**GitHub answers with one run per workflow.** There is no single "the pipeline"
for a commit: a push that triggers lint, test, and docs workflows produces three
runs, and a release adds a fourth on the same commit. Picking the most recent
one reports whichever finished last, so scope to the workflow you mean —
`/actions/workflows/<file>/runs?head_sha=<sha>` — or fold the runs into one
verdict (each workflow's latest attempt, then the worst state wins), which is
what `pipeline-status.sh` does.

**State vocabularies differ.** GitLab's pipeline `status` is a single field
(`success` / `failed` / `canceled` / `skipped` / `manual` are terminal;
`running` / `pending` / `created` / etc. are in flight). GitHub splits it: a run
is in flight until `status == "completed"`, then `conclusion` carries the
outcome (`success`, `failure`, `cancelled`, `timed_out`, `skipped`,
`action_required`, …). Normalize before comparing across forges.

**Failed jobs in a pipeline.**

```bash
# GitHub
gh run view <run-id> --json jobs \
  | jq -c '[ .jobs[] | select(.conclusion == "failure") | {name, url} ]'

# GitLab
glab api "projects/:fullpath/pipelines/<pipeline-id>/jobs?per_page=100" \
  | jq -c '[ .[] | select(.status == "failed") | {name, stage, url: .web_url} ]'
```

**One named job in a pipeline.** To poll a single gating job (a Terraform plan
job that the rest of the pipeline waits on, say) rather than the whole pipeline,
filter the same jobs list by name. Don't hand-write the `until … sleep` loop —
`pipeline-status.sh --job <name> [--watch]` wraps exactly this, resolving the
pipeline for the commit (or `--pipeline <id>` to pin it). The underlying calls:

```bash
# GitHub — jobs in a run, filtered by name (latest attempt if retried).
gh run view <run-id> --json jobs \
  | jq -c '[ .jobs[] | select(.name == "<job>") ] | sort_by(.databaseId) | last'

# GitLab — jobs in a pipeline, filtered by name.
glab api "projects/:fullpath/pipelines/<pipeline-id>/jobs?per_page=100" \
  | jq -c '[ .[] | select(.name == "<job>") ] | sort_by(.id) | last'
```

`glab ci status` / `glab ci get` and `gh run watch` exist for interactive use,
but the JSON-returning `gh run` / `glab api` forms above are what reason reliably
from a script.

## Image upload (screenshots in a CR, issue, or comment)

anchor's own writes host local images themselves: `prepare-review.sh --open` and
`--write` for a CR description, and `scripts/host-images.sh <body-file>` before
any other write. What follows is what those do, for reference.

### GitHub: `gh --attach`

`gh` 2.99.0 added `--attach <file>` to `pr create`, `pr edit`, `pr comment`,
`issue create`, `issue edit`, and `issue comment`. It uploads the file to
GitHub's user-attachments store (the one drag-and-drop uses, so the url doesn't
depend on any branch) and, when the body references that file, rewrites the
reference in place; a file the body doesn't reference is appended.

```bash
gh pr edit <num> --body-file /tmp/cr-body.aB3xKp.md --attach /abs/path/after.png
# ![After](/abs/path/after.png) → ![After](https://github.com/user-attachments/assets/<uuid>)
```

- A relative reference resolves against the body file's directory, then the
  working directory. `host-images.sh` rewrites each to an absolute path, so a
  body copied elsewhere before the write still matches.
- One `--attach` per file, not per reference: gh refuses the same file twice.
- Needs push access to the repo; images up to 10 MB; no GitHub Enterprise
  Server yet. If some uploads fail, gh still writes the body with the ones that
  landed and exits non-zero.
- No `--attach` on line-anchored review comments (`gh api` threads).

### GitLab: `--form`, not `-F`

`glab api` uploads a PNG straight through — no token, no `curl`, no web UI —
**as long as you reach for `--form`, not `-F`/`--field`.** They look
interchangeable and aren't: `-F` is short for `--field`, which JSON/string-
encodes an `@file` value — fine for a text file (a commit message, an MR
description) but it mangles binary content, which is the HTTP 400 this used to
produce. `--form` sends real `multipart/form-data`, which is what a binary
upload endpoint expects. Chasing the 400 into "glab can't do this, fall back to
`curl` with a raw token" is the wrong turn: it works, and the extra token
extraction it seems to demand is both unnecessary and a step downward — pulling
a token out of `glab`'s own credential store is exactly the kind of action a
permission classifier should (and will) balk at, and does not belong in a
script.

```bash
# 1. Get the numeric project id (the uploads endpoint requires it, not :fullpath).
glab repo view --output json | jq -r '.id'   # → 16529

# 2. POST the file — glab authenticates it the same as any other `glab api` call.
glab api --method POST "projects/<id>/uploads" --form "file=@/path/to/image.png"
# → { "markdown": "![image](/uploads/<hash>/image.png)", ... }
```

The returned `markdown` field embeds directly into an MR description — swap it
in before the write, and the description lands with working images on the
first PUT. No return trip through the web UI.

## Etiquette: history is mutable until the CR is marked ready

Gate history rewrites (amend, squash, rebase, force-push) on push state and
the CR's **draft flag** — declared author intent, which is reliable in a way
inferred engagement signals (note counts, reviewer lists) are not:

- **Unpushed commits** — yours; amend, squash, and rebase freely.
- **Pushed, CR still a draft** — mutable history is still the norm (`anchor`
  creates CRs as drafts for exactly this reason); amend and force-push with
  lease until it's marked ready.
- **Pushed, CR marked ready** — follow-up changes land as **new commits**.
  A new commit preserves the reviewer's "changes since you last looked"
  diff; force-pushing collapses that incremental view and marks inline
  threads outdated — and there is no reliable signal for whether someone
  has already looked.

Check the draft flag:

```bash
# GitLab
glab mr view --output json | jq '.draft'

# GitHub
gh pr view --json isDraft --jq '.isDraft'
```

Engagement signals (`glab api projects/:fullpath/merge_requests/<iid> | jq
'{reviewers, user_notes_count}'`, `gh pr view --json
reviews,reviewRequests,comments`) are advisory context for a prompt — they
never silently permit a force-push on a ready CR.

## Etiquette: fail fast on auth

On authentication or authorization failures — 401, 403, expired token, OAuth
refresh failure — stop after one attempt. Surface the error and ask the user to
refresh credentials. Don't retry the same call, don't try alternative endpoints
to work around it, and don't silently fall back to degraded behavior. Auth
failures are environmental (expired token, wrong account, network policy), not
transient; retrying burns the session without changing the underlying state.
Network failures (DNS, connection refused, timeout) follow the same rule: one
retry maximum, then stop and report.
