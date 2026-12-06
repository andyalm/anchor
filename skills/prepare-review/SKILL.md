---
name: prepare-review
description: Open the PR/MR on an already-pushed branch, rebase on its base branch if behind, and draft a description that tells reviewers WHY the change exists. Use when opening a PR/MR or creating a review.
---

# Prepare Review

Draft a description whose job is to convey *why* the change exists and *how* it addresses the current problem. The proposed code stands on its own — the diff shows *what* changed; the description supplies the *reason*. The rest routes reviewer attention in order of criticality so they get maximum value from whatever time they can spend.

**Audience assumption — ELI5 / assume unfamiliarity.** Write for a competent developer who has never seen this system. Explain *what it does today* and *why this change exists* in plain language; spare a sentence or two to establish the business/system context up front — that investment is almost always worth the words. Skip the parts the diff already speaks to (which loop does what, which file moved where).

**Default to terse on everything else.** Justifications, hedges, asides, and "we used to / now we" framing add bytes without adding signal. Trim aggressively on the first pass; reviewers will ask for more if they want it. The shape to aim for: a Context section that earns its 30-60 seconds, then a tight Review guide. Context's ceiling is **two short paragraphs, the change named in the first** — the template holds that cap and the padding patterns it rules out, so the unfamiliarity assumption above doesn't read as licence to expand. That ceiling is the shape at `anchor.cr.verbosity 100`; below it Context is the first thing the dial shortens, so at the default it's usually one paragraph (see "Honor `anchor.*` config"). Recency-polish bullets, decisions no one was going to question, and author-todo lists all belong somewhere else — see Step 3 "What to avoid".

CR = change request: a pull request on GitHub, a merge request on GitLab. Pick the
forge tool by the `origin` remote.

```mermaid
%%{ init: { 'look': 'handDrawn' } }%%
flowchart TD
    Start(["/prepare-review"]) --> CR{Open CR?}

    subgraph "Step 1: Gather the changeset"
        CR -->|No| Pushed{Pushed commits ahead?}
        CR -->|Yes| Behind
        Pushed -->|No| Commit["/anchor:commit commits and pushes, then re-gather"]
        Pushed -->|Yes| Behind
        Commit --> Behind{Behind main?}
        Behind -->|Yes| DoRebase["/anchor:rebase, then re-gather"]
        Behind -->|No| StateCheck
        DoRebase --> StateCheck["Sanity-check vs CR head"]
    end

    subgraph "Step 2: Resolve questions"
        StateCheck --> Why["Ask the WHY + open decisions"]
    end

    subgraph "Step 3-4: Draft, review, write"
        Why --> Recency["Anti-recency check"]
        Recency --> Draft["Draft Context + Review guide"]
        Draft --> Resolve["Resolve the placeholder links"]
        Resolve --> Tool{Review mode?}
        Tool -->|Yes| InTool["Review the description in the tool"]
        Tool -->|No| Chat["Walk the fallback ladder, then ask"]
        InTool --> Verdict{Verdict?}
        Verdict -->|approved| Open["Open the draft CR with the approved body"]
        Verdict -->|changes requested| Draft
        Chat -->|write| Open
        Chat -->|copy only| CopyOnly(["Print for paste"])
        Open --> Forge(["Expand the deep links, write to CR"])
    end
```

## Execute quietly — do the thinking, don't show it

Follow the execute-quietly discipline: `${CLAUDE_PLUGIN_ROOT}/guides/execute-quietly.md`. It bites hardest here because **the reviewer reviews A → B — the net change from base to final state — not the path you took to get there.** The session's pivots, dead ends, and intermediate iterations are development *process*, not the change under review; narrating that process — to the user, or into the description — is this skill's recurring failure. Step 1's recon and Step 4's review each fold into one call precisely so there is nothing to narrate between them: run the call, read the result, move on.

**The entire visible output of a run is:**

1. a decision the script flagged that needs the user (`BEHIND`, a `STATE` mismatch, a `CR_CREATE_ERROR`);
2. the resolved CR URL, once;
3. the Step 2 questions;
4. the review feedback echoed back, and the one-line result of the write.

The drafted description itself is *shown in the review tool*, not pasted into chat — the exception is the no-tool fallback in Step 4, where chat is the only surface it has.

Everything else is internal: the per-step recon plumbing ("origin is GitLab, 1 ahead, no template, tree clean" — the script already ran it), the Step 3 anti-recency disposition (Centerpiece / Footnote / Cut scratch that *shapes* the draft, never output), and session-internal A → B history (which also gets cut from the description as a "Drift artifact" — see Step 3). Reserve prose for the steps that need *your* judgment or the *user's* input — the Step 2 prompts, drafting in Step 3, presenting options in Step 4.

## Step 1: Gather the changeset

Run the gather script once. It performs Step 1's deterministic recon and the safe default-path setup — detect the forge, resolve the CR if one is already open, find the base branch (the open CR's target, the CR this branch is stacked on, or the default branch) and count the gap to it, capture the current description as the Step 4 diff baseline, check local state against the CR head, read the project template and `anchor.*` config — then prints one `KEY=value` block on stdout:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/prepare-review.sh"
```

Read the block and act only on what it surfaces; don't re-run the individual probes. The keys:

| Key | What to do with it |
|-----|--------------------|
| `RESOLVED_VIA` | `cwd` (inferred from the working directory) or `repo` (an explicit `--repo` was honored) — see "Operating against a non-cwd repo" |
| `FORGE` | `github` / `gitlab` picks the CLI for the rest of the skill; `none` → the URL-free `skip-deep-links` path |
| `DEFAULT_BRANCH` | the repo's default branch; `ON_DEFAULT_BRANCH` is measured against it |
| `BASE_BRANCH` / `BASE_SOURCE` | the branch the CR targets, and what `AHEAD`, `BEHIND`, the diff, and the deep links are measured against. `stacked` or `onto` → see "A stacked branch" |
| `STACK_CR_IID` / `STACK_CR_URL` | the open CR whose branch `BASE_BRANCH` is; the ordering dependency Step 2 would otherwise ask for |
| `STACK_LOOKUP_ERROR` | the open-CR listing failed, so a stacked branch may read as based on the default branch. Surface it; on an auth failure ask for fresh credentials |
| `ON_DEFAULT_BRANCH=1` | HEAD is the default branch — there's no branch to open a CR *from*. With work to review, `NEEDS_BRANCH=1` routes through branch creation first; clean with nothing ahead → `NOTHING_TO_REVIEW=1` and the script exits 65 |
| `NOTHING_TO_REVIEW=1` | **The script exited 65.** There is no branch to open a CR from and nothing to put in one, so this flow does not apply here — report that and stop. Say it plainly: a chain that named `/anchor:prepare-review` has lost its CR step, and the user needs to know *before* anything downstream (a merge, a release) runs. Never paraphrase it into "this step was moot" and continue |
| `AHEAD=0` | nothing ahead of the base branch — `NEEDS_COMMIT=1` chains to `/anchor:commit` (see below); otherwise say so and stop |
| `NEEDS_BRANCH=1` | on the default branch with work to review — a feature branch must exist before a CR can be opened (see "Get to a reviewable, pushed commit") |
| `NEEDS_COMMIT=1` | no reviewable commit yet — chain into `/anchor:commit` before continuing (see "Get to a reviewable, pushed commit") |
| `NEEDS_PUSH=1` | commits are ahead, no CR yet, but the branch isn't pushed — chain into `/anchor:commit`, which commits and pushes, then re-gather (see "Get to a reviewable, pushed commit") |
| `BEHIND=<n>` | `>0` → run the rebase dialog below |
| `CR_URL` / `CR_IID` | an already-open CR — the write target. Empty on `CR_PENDING` and on `skip-deep-links` |
| `CR_PENDING=1` | no CR is open and one can be. Draft, review, *then* open it in Step 4 — nothing is published under the author's name until they have approved the text |
| `CR_DRAFT` | the CR's draft flag |
| `PRIOR_CR_IID` / `PRIOR_CR_STATE` | non-empty → the branch name already carries a CR that isn't open, which this run passed over; name it once (see "A reused branch name") |
| `STATE` | `match` → proceed; anything else → surface and stop (see "Act on `STATE`") |
| `CURRENT_DESC_PATH` | the review's left-hand side in Step 4 — an empty file until a CR holds a description |
| `CR_REVIEW_STATUS_PATH` | the description's Review status section (REVIEW-31), set aside so the draft and its review hold prose alone, with the rounds the branch's commits had before the CR existed added from the local record; `--write` puts it back. Empty where there is neither |
| `DESC_DRAFT_PATH` | where to write the drafted description in Step 4 — already `mktemp`'d, so don't make your own |
| `TEMPLATE_PATH` | the CR template to compose into (Step 3); empty when the hierarchy holds none, or when the pick needs the author |
| `TEMPLATE_SOURCE` | which level answered — `local` / `project-settings` / `inherited` / `configured` / `ambiguous` / `none` |
| `TEMPLATE_CANDIDATES` | `ambiguous` only — `[{name, path}]` for the author to pick from (see "Honor an existing forge template") |
| `DELETE_BRANCH_ON_MERGE` | `false` on a CR this run opened → name it and offer the remediation (see "Branch deletion on merge"); `unknown` → say nothing |
| `ANCHOR_CONFIG` | `anchor.*` keys to apply (Step 3), as JSON |

If the block carries a `CR_CREATE_ERROR=…` line, the draft-open hit an auth or push failure — surface it and ask the user to refresh credentials; do **not** fall back to the URL-free path (the fail-fast-on-auth rule). A `PREPARE_ERROR=…` line names a review record (the CR's Review status section, or the local record) that isn't JSON, an `--onto` branch origin doesn't have, or an `--onto` the open CR's target disagrees with: surface it and stop, since writing the description would carry the broken record forward or drop it, and a CR opened against the wrong base shows the wrong diff.

### A stacked branch (`BASE_SOURCE`)

A branch cut from another branch that has an open CR is *stacked* on it, and its CR targets that branch so the diff holds only its own commits. The script finds the predecessor and reports it as the base; the author confirms it before anything opens.

- **`cr`** — the open CR already targets `BASE_BRANCH`. Nothing to ask.
- **`stacked`**, on `CR_PENDING=1` — ask once (header `Base`), before drafting: **Stack on `<BASE_BRANCH>`** (`STACK_CR_URL`'s reference, which must merge first) or **Target `<DEFAULT_BRANCH>`** (the CR's diff will carry the predecessor's commits too). On *Target*, re-run the gather script with `--onto <DEFAULT_BRANCH>` and continue from that block.
- **`onto`** — the author named the base (`/anchor:prepare-review --onto <branch>`, passed to the gather script as given). Nothing to ask.

When `STACK_CR_IID` is set, that CR is the predecessor: treat it as the ordering dependency Step 2 captures, without asking again, so Step 3 records it and Step 4 sets it on the forge. Pass `--onto <BASE_BRANCH>` to every later `prepare-review.sh` call in this run, `--open` included. When the predecessor merges, the forge retargets this CR to the default branch, and a later run reads that from the CR (`BASE_SOURCE=cr`).

### Operating against a non-cwd repo

When the CR lives in a repo other than the session's cwd (you're in repo A, the CR is in repo B), don't drive B off cwd. **With B given as a name** — "open the MR in `customer-svc`" — resolve it with `${CLAUDE_PLUGIN_ROOT}/scripts/resolve-target.sh <name>` (see the cookbook's "Resolving a named target repo") and act on `TARGET_VIA`:

- **One match** — use `TARGET_LOCAL` as B's checkout. Opening a CR needs a work tree (there has to be a branch to push), so when `TARGET_LOCAL` is empty, ask where the checkout lives rather than proceeding.
- **`ambiguous`** — prompt with `TARGET_CANDIDATES`, then use the chosen entry.
- **`cwd`** — the name matched nothing. **Don't open a CR in the cwd repo when the user named a different one**: say the name didn't resolve and ask for an explicit `--repo <path>`. This flow writes — it opens a CR, describes it, and may rebase and force-push — so a silent fall-back publishes work against a repo nobody named.

**With B given as a path**, that path is the checkout; there's nothing to resolve.

Either way, thread the checkout through every later command — the harness resets cwd between Bash calls, so each one needs it again: `prepare-review.sh --repo <path>`, `deep-links.sh --repo <path>`, `git -C <path>`, `-R <owner/name>` on `gh`/`glab` subcommands, and the URL-encoded project for `:fullpath` (plus `--hostname <host>`) on `glab api`, which has no `-R`. The full threading rules are in `${CLAUDE_PLUGIN_ROOT}/guides/forge-cookbook.md`.

`--cr <iid|url>` resolves a CR that isn't the checkout's branch — updating an MR while the checkout sits on a WIP branch. The deep-link and diff steps still read the checkout's branch, and `--write` refuses a CR whose source branch isn't the checkout's, so point `--repo` at a checkout on the CR's branch to write its description.

When the target is just the session cwd (no non-cwd repo in play), skip all of this — everything below is plain `git` / `gh` / `glab` against the working directory.

### Get to a reviewable, pushed commit (`NEEDS_BRANCH` / `NEEDS_COMMIT` / `NEEDS_PUSH`)

**prepare-review is meant to run from any state.** A CR needs a commit on a feature branch that is **ahead of its base branch and pushed** — opening the draft is a pure forge operation on the pushed branch, since `/anchor:commit` now does the push. When that state doesn't exist yet, the script says so (instead of letting `glab mr create` / `gh pr create` dead-end on a raw *"Could not find any commits between origin/`<base>` and `<branch>`"*) and the skill chains into `/anchor:commit` to get there. The cases, keyed off the block:

- **`NEEDS_COMMIT=1`, `NEEDS_BRANCH=0`** — on a feature branch, work uncommitted. Chain into `/anchor:commit`: it runs its flow (tests, staging, message, the visual review) and, on a clean review, commits **and pushes**. Then re-gather.
- **`NEEDS_BRANCH=1`, `NEEDS_COMMIT=1`** — on the *default* branch, work uncommitted. Still chain into `/anchor:commit` — it detects the default branch, creates the feature branch (named from the subject it drafts), commits onto it, and pushes it. Then re-gather.
- **`NEEDS_PUSH=1`** — a feature branch with commit(s) ahead of the base branch that were never pushed (e.g. committed with raw `git`). Pushed is read from the remote a plain `git push` sends the branch to, so a branch on a contributor's fork counts, and Step 4's `--open` opens the CR from the fork. The branch just needs pushing, which is `/anchor:commit`'s job now — chain into it rather than pushing here, then re-gather.
- **`NEEDS_BRANCH=1`, `NEEDS_COMMIT=0`** — on the default branch with commits that exist only on the local default branch (committed to `main` by habit, never pushed). Move them onto their own branch first, then chain into `/anchor:commit` to push it. Slug the latest subject (`git log -1 --format=%s`, the convention `/anchor:commit` uses), confirm the name with the user, then:

  ```bash
  git branch <slug>                    # point the new branch at the current commits
  git reset --hard origin/<default>    # rewind the local default branch to the remote
  git switch <slug>                    # continue on the feature branch
  ```

  This is safe because the local default branch was only *ahead* of `origin/<default>` — the reset drops those commits from the default branch, but they're preserved on `<slug>`. Now on a feature branch with unpushed commits, chain into `/anchor:commit` to push, then re-gather.

After the branch/commit/push lands, **re-run the gather script** so it resolves the now-creatable CR:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/prepare-review.sh"
```

The second run is on a pushed feature branch with a commit ahead, so it returns a normal block (`NEEDS_BRANCH=0`, `NEEDS_COMMIT=0`, `NEEDS_PUSH=0`, `CR_PENDING=1`). Proceed from there into the rebase / drafting flow as usual. If it still reports `NEEDS_COMMIT=1` / `NEEDS_PUSH=1` — the user declined `/anchor:commit`, or it produced nothing ahead or pushed nothing — say so and stop; don't loop.

**Why the CR is opened last (`CR_PENDING=1`).** The Review guide's deep links are drafted as `anchor:` placeholders that resolve against the diff, not against a URL — so a complete, checkable description exists before the forge has anything on it. Opening the CR is therefore the *last* step, in Step 4, with the body the author approved. Nothing carrying their name lands until they have read it. The script does **not** sniff for a "merges direct to `main`, never opens CRs" convention, because there's no reliable signal for it. One case gives way to the `skip-deep-links` path:

- **User asks not to open one** — the repo merges direct to `main` without CRs, or the CLI's default forge instance is wrong for this repo. Re-run with `--no-open` to proceed URL-free; or, if they'd rather open the draft themselves, pause until they confirm one is open, then re-run so the script resolves its URL.

(When `ON_DEFAULT_BRANCH=1`, nothing is pending either — but that routes through branch creation, not skip-deep-links; see above.)

### A reused branch name (`PRIOR_CR_IID` / `PRIOR_CR_STATE`)

Only an open CR is this run's target. Neither CLI filters its branch lookup by state, so a short topical branch name that has been used before resolves to whatever CR used it last — the script passes over a merged, closed, or locked one and reports `CR_PENDING=1` instead. When these keys are non-empty, say so in one line as part of reporting the CR Step 4 opens, so the author who expected the old one isn't left to work out why a new number appeared:

> Opened `#82`. `#57` used this branch name before and is merged, so it isn't this run's target.

Both keys empty → say nothing; there was no prior CR to pass over. An explicit `--cr <iid|url>` resolves whatever was named regardless of state, so this never fires on that path.

### Branch deletion on merge (`DELETE_BRANCH_ON_MERGE`)

The two forges keep this in different places, so `anchor` can only set it on one of them. GitLab takes `remove_source_branch` per MR and the create call passes it. GitHub has **no per-PR field** — the only standing setting is repo-wide `deleteBranchOnMerge`, so a PR `anchor` opens carries no preference of its own. `/anchor:merge` passes `--delete-branch`, which covers the branch for merges that go through it; a merge from the web UI, a bare `gh pr merge`, or auto-merge leaves the branch behind.

The key is answered by whichever call resolved a CR: recon on a pre-existing one, `--open` on the CR Step 4 creates. So when **this run opened the CR** (`CR_CREATED=1` in the `--open` block) and `DELETE_BRANCH_ON_MERGE=false`, name the gap once and offer to close it, alongside Step 4's write report. On a pre-existing CR (`CR_PREEXISTING=1`) or on `unknown`, say nothing — there's nothing this run decided.

> The source branch won't be deleted when `#7` merges — GitHub carries no per-PR setting and this repo's *"Automatically delete head branches"* is off. `/anchor:merge` deletes it anyway; a merge from the web UI wouldn't. Turn the repo setting on? `[yes / no]`

On `yes`, apply the forge's remediation and report what it did:

```bash
gh repo edit --delete-branch-on-merge                     # GitHub — repo-wide, needs admin
glab api -X PUT projects/:fullpath/merge_requests/<iid> \
  -F remove_source_branch=true                            # GitLab — this MR only
```

The GitHub form changes a setting for **every** PR in the repo, which is why it needs the user's yes rather than happening at create time. It needs admin on the repo; a 403 is an authorization failure — surface it and move on with the flow (the fail-fast-on-auth rule), since the branch still gets deleted by `/anchor:merge`. On `no`, proceed; don't re-ask on later runs.

Prefer the `glab api` form over `glab mr update --remove-source-branch`, whose help describes it as a *toggle* — it would turn the flag back off on an MR that already has it.

### Rebase on the base branch when `BEHIND > 0`

`BEHIND=0` → skip this section. Otherwise the branch needs `origin/<BASE_BRANCH>` before it can merge, and doing it now (while the change is fresh) is cheaper than after review. Secondary: deep links anchor to lines in the *current* diff, so a branch behind its base points at content that won't compose cleanly at merge time. Ask:

> Branch is `<BEHIND>` commits behind `origin/<BASE_BRANCH>`. Rebase now? `[yes / skip]`

- `yes`: chain into `/anchor:rebase`, passing `--onto <BASE_BRANCH>` (and `--repo <path>` when operating against a non-cwd repo) so it rebases onto the base this run resolved rather than asking again. It resolves conflicts and force-pushes the branch when origin held it as it stood. Then re-gather, since the rebase moved `LOCAL_HEAD_SHA` and the CR head. If it stops short of a rebased branch, say so and stop.
- `skip`: proceed with the current branch state. Note that deep links may render against lines that have shifted by merge time.

### Read the diff and commit history

Substitute `BASE_BRANCH` from the block:

```bash
git log origin/<BASE_BRANCH>..HEAD --oneline
```

```bash
git diff origin/<BASE_BRANCH>...HEAD --stat
```

```bash
git diff origin/<BASE_BRANCH>...HEAD
```

(`AHEAD=0` already routed you — chained to `/anchor:commit` on `NEEDS_COMMIT=1`, or stopped otherwise — so a run that reaches here is ahead of the base branch.)

### Act on `STATE`

The deep links you'll generate point at specific lines of the *current* CR diff, so drafting against stale state ships a description that renders against content the reviewer can't see. `STATE=match` → proceed. Otherwise *do not* draft until it is:

- **`dirty`** — uncommitted changes in the working tree. Running prepare-review on them says they're meant for the CR, so chain into `/anchor:commit` exactly as `NEEDS_COMMIT=1` does (see "Get to a reviewable, pushed commit"): it stages the paths this session changed, commits (amending or adding a commit as its squash gate decides), and pushes. Then re-gather. Don't ask first and don't explain how the tree got dirty; the commit's own review is where the user approves. If none of the dirty paths are ones this session changed, they're another session's work: say the tree has uncommitted changes this session didn't make and stop. If the re-gather still reports `dirty` — the user declined the commit, or it left paths uncommitted — say so in one line and stop; don't loop.
- **`head-mismatch`** — local HEAD ≠ CR head: the user's expected push hasn't landed, or you're on the wrong branch. Common cause: a force-push blocked by a hook, or a no-op push because the working tree was never committed. Surface the SHA mismatch (`LOCAL_HEAD_SHA` vs `CR_HEAD_SHA`) and ask.
- **`dirty+head-mismatch`** — handle as `dirty`; `/anchor:commit` pushes, which is the same fix, so don't report the SHA mismatch as a second problem. If the re-gather still reports `head-mismatch`, handle that as above.

State drift between conversation belief and repo reality is silent and expensive. The script's read-only state check catches it; missing it ships a broken description.

## Step 2: Resolve open questions before drafting

The description needs the author's motivation **and any decisions still in flux**. If something would otherwise come out of the description as a hedge or an open offer ("happy to bump version if you'd like", "open to adding a test", "could split this into two CRs"), it's a question — ask it now, then draft. **The CR description is not a place to negotiate.** Any ambiguity is a reason to *defer* drafting, not park inside it.

Before drafting, scan for these common ambiguities and ask the user about each one that applies:

- **Why** — what problem this solves and why it matters (the prompt below)
- **Audience / threat model** — for security or visibility changes, *who* is the affected population? "Anyone who can read X" is too vague. Name the population concretely: anyone inside the network, anyone with read access to the source, the on-call team, etc.
- **Scope decisions** — should this be split? Squashed? Feature-gated? Released alongside something else?
- **Ordering dependency** — must this CR land *after* another one (a shared library before its consumer, a config that points at the consumer)? A stacked branch already answers this (`STACK_CR_IID`, see "A stacked branch"). Otherwise don't infer it aggressively — take it when the user says so, or when they've had you open the CRs as an ordered chain this session. If so, capture the predecessor CR (its iid/number, and project when cross-repo); Step 3 records it in the description and Step 4 sets the forge dependency.
- **Surface decisions** — version bump, deprecation timeline, migration guidance for downstream callers
- **Verification gaps** — anything you can't actually test from the working environment (UI, downstream consumers, prod-only behaviors). Surface these to the author so they can plan how/when to verify before merge. These are author homework — they do **not** become checklist items in the description.

Wait for answers to all of them before drafting. A description shipped with parked questions is worse than one shipped a turn later.

If the only open item is the WHY, ask:

> **What problem does this solve, and why does it matter?**
>
> The diff shows *what* changed — I need you to tell me *why*. A sentence or two is enough. For example:
> - "Users were getting 500 errors when their session expired mid-checkout"
> - "We need to support the new billing API before the March deadline"
> - "The old approach couldn't scale past 10k concurrent connections"

**Draft the WHY only from what you were actually given — the author's answer, the diff, or a cited doc. A correct-but-narrow WHY always beats a speculative-but-broad one.** When the WHY comes in thin, that thinness is the signal to *ask* (or confirm your reading) — not to fill. Don't elaborate the motivation past the source, and don't invent *supporting* detail to prop it up: not a surrounding narrative (a single named artifact — a script, a job — is not evidence of a category or a recurring practice), and not technical mechanics the author never stated, however plausible. A thin, sourced WHY ships; a rich, invented one is the "invented current state" failure (Step 3, "What to avoid").

## Step 3: Draft the description

### Honor an existing forge template

`TEMPLATE_PATH` from Step 1's block names the CR template the script resolved; empty means none was found, or the choice is yours to put to the author. `TEMPLATE_SOURCE` says which level answered — a repo-local file, the GitLab project's own setting, one `inherited` from a parent group / the instance / the owner's `.github` repo, or the `anchor.cr.templateRepo` backstop. The level makes no difference to how you compose: an inherited template is the team's scaffolding just as much as a committed one.

**`TEMPLATE_SOURCE=ambiguous` — ask, don't pick.** The level holds several templates and none is a `default.md`, so `TEMPLATE_CANDIDATES` carries them as `[{name, path}]` and `TEMPLATE_PATH` is empty. Shipping more than one template is the team's deliberate choice, so put the names to the author with `AskUserQuestion` and compose into the one they choose. Never pick for them, and never fall back to `anchor`'s default narrative — the templates exist.

When a template is resolved, it's the team's required scaffolding — **compose into it, don't replace it.** Fill the sections it defines; preserve the reviewer-facing structure (headings, approval checklists) verbatim while stripping author-facing scaffolding (a section's placeholder / helper text, dev-time reminder links); answer any justification checkbox with fact, not meta-commentary; and supply `anchor`'s prose where it leaves prose to the author. **Settle every checkbox from evidence, never from the state you found it in**: a tick in the template or in the CR's current description is the claim under test, so on an update re-derive every box rather than keeping it. The template's checkbox rule says which items to tick, leave, or drop. On a structure conflict the team template wins. The composition rules are documented in the "Honoring a project's forge template" section of `${CLAUDE_PLUGIN_ROOT}/templates/cr-description.md`.

### Honor `anchor.*` config

`ANCHOR_CONFIG` from Step 1's block holds the project + global `anchor.*` keys as JSON (`{}` when none). The section and the setting come back lowercased (`anchor.cr.templateRepo` as `anchor.cr.templaterepo`) while the qualifier keeps its case; match the first two case-insensitively and the qualifier exactly. Apply the keys relevant to a CR description; absent keys keep `anchor`'s defaults — never invent a value:

- **`anchor.reviewBudgetMins`** — the minutes of focused review you expect this CR to get (an *input*, not a length cap; unset behaves like ≈10). A tight budget (≈5) leads with the essentials and cuts asides hard; a generous one (≈30) keeps more supporting context and depth. This steers how aggressively the anti-recency and "What to avoid" passes cut — it steers *what to include*, never the *register*; a tight budget is not license for punchy or marketing tone (see Tone).
- **`anchor.cr.verbosity`**, with forge overrides **`anchor.gitlab.verbosity`** (GitLab) / **`anchor.github.verbosity`** (GitHub) — an integer 1–100 setting where the description sits between brevity and thoroughness. **Unset behaves as `25`**, well toward the brief end — third of `anchor`'s four verbosity defaults, which descend as the audience widens (issue `75` → commit `50` → CR `25` → release `10`); a reviewer working through a queue wants pointing, not explaining. `100` is the template's full shape. **It is not a word budget** — nothing is counted or truncated, and two changesets at the same setting run to different lengths. The number says how hard to lean on brevity when brevity and thoroughness pull against each other. Resolve the forge key exactly as `cr.rules` resolves — the forge-specific key replaces `cr.verbosity` when set — and resolve it independently of the rules key. Clamp an out-of-range or non-integer value to the 1–100 band and say so once rather than failing the draft.

  **Verbosity abbreviates a section; it never removes one.** Which sections a description has is settled by the template's `(rare)` / `(conditional)` conditions and by the budget — a section that meets its condition is present at every setting, down to `1`. Dropping a section drops *information*, which is the thing `reviewBudgetMins` does and the reason it was the wrong lever for length; a verbosity dial that also dropped sections would just be a second way to lose coverage.

  So apply it after the section list is settled: draft the sections the template and the budget call for, then decide how much prose each earns. **There are no thresholds** — work down the order asides → explanation (down to each section's load-bearing claim) → Review-guide clauses, then tiers → Context's second paragraph, and stop where the draft balances where the setting asks. Every section has a floor it reaches and stops at: Context is one sentence of *why*, the Review guide is its bare deep links, a conditional section is its one load-bearing sentence (for Validation, the evidence rows alone). The template's per-section **At lower verbosity** notes give each floor. A low setting buys *fewer words, not louder ones*; the register discipline under Tone governs at every setting.
- **`anchor.workTrackerBaseUri`** — when the user mentions a ticket (a full tracker URL, or a bare id), link it in the description: use a full URL as-is, or build `<base-uri><id>` from a bare id. No mention, no link — don't scrape the branch or prompt.
- **`anchor.cr.rules`**, with forge overrides **`anchor.gitlab.rules`** (GitLab) / **`anchor.github.rules`** (GitHub) — an extra rule layered onto the default CR-description rules. Pick the forge by the `origin` remote: use `gitlab.rules` / `github.rules` when set, else fall back to `cr.rules`.

See `${CLAUDE_PLUGIN_ROOT}/guides/configuring.md` for the full key set.

### Anti-recency-bias check (do this *before* drafting Context)

Recency bias is the dominant failure mode here: detail you spent the last hour polishing carries disproportionate weight in working memory and anchors the Context section even when the CR is about something much larger. **The headline is what the *branch* was for — usually the first commit, not the last.** Mechanical fix:

1. **List the 3-5 things you most recently iterated on** (in this session, or in the last few commits). Be concrete: "polished two chip labels", "rewrote cache-key construction".
2. **Write a disposition for each** against *would a fresh reviewer consider this central?* — **Centerpiece** (lead Context), **Footnote** (one bullet in Review guide), or **Cut**.
3. **If everything came out "centerpiece", redo it.** Follow-up commits are footnotes. If a follow-up deserves co-headline status, it's actually a separate CR.

Run this check **internally** — the disposition list is scratch that shapes the draft, not output. The only thing the user sees from this step is the resulting draft (see **Execute quietly** at the top).

### Title

A concise imperative phrase (under 72 characters) that captures the change. Same rules as a good commit subject line.

### Body structure

Draft the description following the section template in `${CLAUDE_PLUGIN_ROOT}/templates/cr-description.md`: **Context**, **Review guide**, **Approach & trade-offs** *(rare)*, **Testing** *(rare)*, and **Validation** *(when correctness is best shown by real-world use)*. The template owns the *shape*; the guidance below owns the *technique* for realizing it.

**Use these heading names verbatim** — Context / Review guide / Approach & trade-offs / Testing / Validation are canonical, not paraphrasable; reviewers scan for them. Omit a section that doesn't apply; never rename one. (The template spells out why.)

**Ordering dependency (when Step 2 captured one).** Near the top of Context, add a bare, autolinking reference — `Depends on !<iid>` (GitLab) / `Depends on #<num>` (GitHub) — and nothing more. "Depends on" already says which merges first, and whether the forge enforces that order is a fact about the tooling, not about the change, so the description doesn't narrate it on either forge. A predecessor in another project needs its full reference, `<group>/<project>!<iid>` (or `<owner>/<repo>#<num>`), or its URL: a bare `!<iid>` links to that number in *this* project.

**Deep-link construction (Review guide).** Always deep-link to the actual line, not just the file — reviewers should be one click away from the change. **Write a placeholder, not a URL:** `` [`<path>`](anchor:<path>#<token>) ``, where the token is a distinctive literal substring of the line you're pointing at (an identifier, a flag, a heading's text). Use the angle-bracket form — `` [`<path>`](<anchor:<path>#<token>>) `` — when the token carries spaces, parentheses, or a generic's `<` and `>` (`Task<int> Run`), and drop the `#<token>` for a file-level link. Step 4 resolves each token to its line and writes the forge URL in.

**Never write a line number, and never build an anchor.** A hand-read number still resolves — the forge scrolls to *a* line, just not the one your bullet describes — and nothing about the rendered link reveals it. The full form, and what to do when a token comes back ambiguous, is in `${CLAUDE_PLUGIN_ROOT}/guides/cr-formatting.md`.

**Pipeline artifacts — fetch, reason, include.** When the CR or its commit's pipeline produces an artifact that bears on review, fetch it, reason about what it shows, and include the pertinent excerpt (collapsed if long; see `${CLAUDE_PLUGIN_ROOT}/guides/cr-formatting.md`). Don't describe a change whose effect the pipeline already rendered without showing it.

**Validation — ask, don't guess.** The Validation section records *evidence* of real-world use, and applies only when the diff plus the rendered artifact don't settle correctness on their own — a shared component consumed by other repos, or a tool/automation whose value is the work it drives. When those signals fire, ask the author what validation looks like rather than guessing a checklist row; skip the section entirely when the diff plus CI already settle it. The detection signals, the prompt, and the evidence-row format live in the template's Validation section (`${CLAUDE_PLUGIN_ROOT}/templates/cr-description.md`).

### Tone

Conversational and informal. Reviewers are colleagues, not stakeholders — write like you'd talk through the change at a desk, not like a status report. Sentence fragments are fine. Mid-thought asides in parens are fine. Don't sweat capitalization on tier labels and short bullets, and don't sweat trailing punctuation on fragments — `core change, lives here` reads as well as `Core change, lives here.` and a closing period on a one-line bullet adds nothing. Save the more formal register for the *Why* paragraph where context actually matters; everywhere else, default low-friction.

**Neither length knob is license for marketing punch.** A low `anchor.reviewBudgetMins` (≈5) steers *what you include* and a low `anchor.cr.verbosity` steers *how much prose it gets*; neither loosens the register into hype. Short prose is where a tagline is most tempting and least affordable — at `cr.verbosity 1` the few words left are all a reviewer gets, so every one of them has to be a fact. Buzzwords, reviewer flattery ("you know this system cold"), and punchy taglines cost attention without earning it. Terse means *fewer words*, not *louder ones*; the no-hyperbole discipline in "What to avoid" governs at every budget.

### Formatting

**Presentation is a primary concern, not a finishing pass.** Before drafting, ask: *what shape is this data, and what visualization fits it?* — then pick deliberately; a diagram that doesn't match the data shape is worse than none. The full technique lives in the bundled `${CLAUDE_PLUGIN_ROOT}/guides/cr-formatting.md`: the data-shape → visualization menu, the prose bold/italic/backtick conventions (with the forge-autolink bare-token exception), collapsible `<details>`, mermaid diagram and before/after recipes, and the screenshot-capture workflow. Consult it while drafting. The render-time traps that break any forge markdown — character escaping, nested fences, mermaid-fence placement, the `<details>` blank-line rule — stay in `${CLAUDE_PLUGIN_ROOT}/guides/markdown-gotchas.md`.

### What to avoid

Categories of cruft. If something fits one of these, it doesn't belong in the description.

- **Drift artifacts** — recency-polish bullets (run the anti-recency check above; cut anything dispositioned "Footnote" or "Cut"); implementation-history phrasing that frames the change by what it *replaces* (`now-deprecated`, `previously`, `formerly`, `the old`, `we used to`, `used to be`); past-or-future speculation ("this was originally X", "will eventually become Y", "could one day be extended to Z"); invented incidents, audiences, or current state — generalizing one named artifact into a category, or inventing technical mechanics to justify a claim, both count. Every factual claim about prior workflow or current state needs a citable source — something the user said, the diff shows, or a doc establishes. A claim carried over from an existing description or a prior draft is *not* pre-sourced — re-verify it against the diff before repeating it; a plausible-sounding inherited claim is often the one the diff contradicts. (Exception: a deprecation CR whose entire purpose is announcing the deprecation — there, naming the deprecated thing is the point.)
- **Loaded framing** — temporal blame, size-minimizers, self-congratulatory adverbs, defensive softeners; the full discipline with examples lives in `${CLAUDE_PLUGIN_ROOT}/guides/loaded-framing.md`. The factual claim almost always survives the trim.
- **Things the diff already shows** — flat lists of files changed without criticality ordering; re-stated commit messages; implementation details obvious from reading the code; dead-end approaches you tried and abandoned; anything a reviewer could derive from one click on a deep link; Review-guide bullets that narrate a change in prose instead of pointing at it (the point-of-generation rule lives in the Review guide section of `${CLAUDE_PLUGIN_ROOT}/templates/cr-description.md`).
  - **The "stop before a code block" trigger.** When you're about to put a multi-line *code block* in the description, stop and ask: does this duplicate what the diff already shows? It almost always does — and it drifts from the diff the moment the code changes. Drop the block; use inline single-token backticks (`` `SomeType` ``, `` `--some-flag` ``) plus a deep link to the lines. Name the params, flags, and internal types the diff already carries in inline backticks, not in prose that re-describes them. (The exceptions stay as documented under Formatting: sample *output*, a created-file tree, a `terraform plan` — content the diff does **not** carry.)
- **Things that belong elsewhere** — author-only checklists (eyeball staging, fill a spot-check matrix, confirm rendering, drive a fixture table — these live in a personal task list, a self-review pass, or CR comments, not the description body); changelog content the CR already ships; decisions a reviewer wouldn't have questioned (Approach & trade-offs is for *contested* choices); testing claims CI already provides; reference-grade explanation of standing behavior that grew while drafting — with the author's sign-off, split it into the repo docs and link it from the description (high bar; see the bundled `${CLAUDE_PLUGIN_ROOT}/guides/description-vs-docs.md`).
- **Step-2 leftovers** — hedges, offers, or open questions ("happy to / open to / let me know if"); unsubstantiated verification claims ("verified" / "tested" / "confirmed" for things you didn't actually exercise). If ambiguity is still in flux, defer drafting; don't park it in the description.
- **Boilerplate** — generic openings ("This change updates…"); assuming domain knowledge the reviewer doesn't have.

The single exception to "no verification content in the description body" is the **Validation** evidence row — see the Validation section in `${CLAUDE_PLUGIN_ROOT}/templates/cr-description.md`. That row records *evidence* of real-world use, not a todo.

## Step 4: Review the drafted description

Write the drafted description to `DESC_DRAFT_PATH` from Step 1's block — the review below reads it, and the path is already `mktemp`'d, so this costs no `mktemp` call of your own.

**The user reads the description in the review tool, not in chat.** Same discipline as `/anchor:commit`, which reviews the drafted commit message alongside the diff it describes rather than gating on it in chat: you don't ask someone to approve prose they haven't read. The review *is* the presentation, so it comes **before** any write prompt — never after.

### Output checklist (walk this before the review opens)

The description gets pasted into a markdown renderer, so rendering bugs are user-visible — and the review shows the source, not the render, so a broken fence survives a clean verdict. Walk the general rendering gotchas in the bundled `${CLAUDE_PLUGIN_ROOT}/guides/markdown-gotchas.md` — character escaping (`~`/`$`/`_`/`*`), nested code fences, mermaid blocks, collapsible `<details>`, tables in lists — then these CR-description-specific checks:

- **Backtick coverage is generous — except for forge-autolink tokens.** Re-scan the description for grep-bait: env vars (`$FAMILY`, `$CI_PIPELINE_CREATED_AT`), config keywords (`extends:`, `needs:`, `on_success`, `manual`, `allow_failure`), job/product/feature suffixes that match identifiers in the diff, CLI flags, file paths. The "if a reader might paste it into a terminal" test is more permissive than "code identifier only" — err generous. **But** scan separately for CR/issue refs (`!148`, `#42`), commit SHAs, and user @mentions — these must be **bare text** to autolink; backticks render them as inert code spans.
- **Inline single quotes around `'all'` / `'true'` style values** read fine in prose but lose their distinguishing weight in scan-mode. Convert literal dropdown/enum values to backticks.
- **Nothing the template left for the author survives, and every checkbox has been settled** (when a template was composed in):

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/scripts/template-check.sh" --template <TEMPLATE_PATH> <DESC_DRAFT_PATH>
  ```

  It's a backstop for the composition rules, not a substitute for them. It reports only placeholders the template itself carries, so a comment or an angle bracket you wrote doesn't trip it. Each `PLACEHOLDER <line> <token>` is a slot drafting missed: replace it, or remove the line. It exits non-zero until none remain. Each `CHECKBOX <line> <state>` is a box to confirm you settled from evidence, whatever state it shows; the script reports the state, it doesn't vouch for it. Add the items you dropped as unverifiable to the review manifest so the author can restore one they can vouch for.
- **Every deep link is an `anchor:` placeholder** — no line numbers, no hand-built anchors (Step 3).
- **Resolve the placeholders before the review opens.** Every token has to name exactly one changed line, and that is checkable without a CR:

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/scripts/deep-links.sh" --check <DESC_DRAFT_PATH> \
    --base origin/<BASE_BRANCH> [--repo <path>]
  ```

  It exits non-zero with one `UNRESOLVED <kind> <path> <token>` per problem, and each kind is an authoring fix: `ambiguous` (several changed lines match — the candidates are listed with their content, so copy a longer substring off the one you meant), `unchanged` (in the file but not on a changed line), `absent` (a typo), `unknown-file` (a path the range doesn't touch), `malformed` (an `anchor:` that isn't a link destination), `unbracketed` (a token with a parenthesis written without the angle brackets, which cut it at the `)`). Fix and re-run until it's clean — a placeholder that survives into Step 4's expansion stalls the write on a CR that already exists. It needs the clean tree Step 1's `STATE=match` already established: line content comes from the working tree and changed hunks from `origin/<BASE_BRANCH>...HEAD`, and it emits `DEEP_LINK_TREE=dirty` when those have diverged. Skip it on the `skip-deep-links` path, where the description carries no links at all.
- **A description that predates this convention needs the backstop instead.** Re-running against a CR whose description came from elsewhere means hand-built anchors with hand-read line numbers, which `--check` doesn't see. Run `--verify <DESC_DRAFT_PATH> --forge <FORGE> --cr-url <CR_URL> --base origin/<BASE_BRANCH>` over those, and re-point each `SUSPECT`: `out-of-range`, `blank-line`, `unchanged-line`, `unknown-file`, `malformed` (a line part in a shape the forge won't resolve). A link that landed on the *wrong changed line* is the one case it can't see — which is what replacing it with a placeholder fixes.

### Open the review

The description review runs when a review tool is available. Run it as the review loop in `${CLAUDE_PLUGIN_ROOT}/guides/running-a-review.md` describes — probe, background launch, manifest, chat feedback while it's open, reading the verdict. What's particular to a CR description:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-diff.sh" --skill prepare-review --probe \
  --files <CURRENT_DESC_PATH> <DESC_DRAFT_PATH> \
  --title '<CR_REFERENCE>: <CR_TITLE>' \
  --detail branch=<BRANCH> --detail CR=<CR_URL>
```

- `REVIEW_MODE=edit` — what an empty `CURRENT_DESC_PATH` gets: no CR holds a description yet, so there is nothing to diff and the draft is all new. It opens in the user's editor and whatever they save *is* the description.
- `REVIEW_MODE=diff` — the CR already has a description, so the two sides make real hunks; or no editor was reachable and revdiff stood in. It opens in revdiff, the user comments, and you fold the comments in.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-diff.sh" --skill prepare-review --mode <REVIEW_MODE> --files \
  <CURRENT_DESC_PATH> <DESC_DRAFT_PATH> --name '<CR_REFERENCE>' \
  --title '<CR_REFERENCE>: <CR_TITLE>' \
  --detail branch=<BRANCH> --detail CR=<CR_URL>
```

The title is the review's heading, so it names the CR under review: its reference and title, and on `CR_PENDING` the repo and the Step 3 title (`<repo>: <title>`), since there is no reference yet.

`CURRENT_DESC_PATH` is the left-hand side — what the forge holds now, and an empty file where no CR holds anything yet. It's context for the draft, not the subject. `--name` gives the reviewed file the CR's reference (`<repo>#<number>`, `<repo>!<iid>`) in place of the draft's temp name; drop it where `CR_REFERENCE` is empty, and the editor names the buffer for the repo and branch.

**The manifest** names the CR (number and title), the repo and branch, the tool, the sections the draft carries, and any template checkbox items dropped as unverifiable — an editor window opens behind the terminal, and a review the user cannot see is one they never grade. After the table, the next thing you say is the verdict, the feedback echoed back, or the one-line write result.

What each verdict leads to here:

- **`approved`** — write `DESC_DRAFT_PATH` to the CR (see "Write it" below). An approved review leaves the approved text in that file, the reviewer's edit included. The reviewer read the description and signed off, so a second chat gate asking the same question is the ceremony this step exists to remove.
- **`changes-requested`** — fold in the comments and re-open on the revised draft, with the previous draft as the left-hand side rather than `CURRENT_DESC_PATH`: the description the forge holds is the comparison the first pass already answered.
- **`rejected`** — nothing is written to the CR, and nothing falls back; say so and stop.
- **`no-verdict`** with `raw.exitCode` `undecided` — ask Accept, Reject, or Reopen, and act on the answer as that verdict (`${CLAUDE_PLUGIN_ROOT}/guides/running-a-review.md`).
- **`incomplete`**, any other **`no-verdict`**, or no verdict line at all — nothing is written to the CR; take the fallback below.

### When the review didn't grade it (or there's no CR yet)

Three cases land here: no tool is installed, a review that came back without a usable verdict, and the `skip-deep-links` path where no CR will exist to write to.

Walk the ladder in `${CLAUDE_PLUGIN_ROOT}/guides/review-fallback.md` with `DESC_DRAFT_PATH` as the artifact. This skill's artifact is a drafted document, so the changeset walk doesn't apply; the document rungs do.

Then ask the guide's question (`AskUserQuestion`, header `Unreviewed`), with this skill's options:

- **Retry the review** — first, when the user can fix the cause.
- **Copy only** — leave it for the user to paste into the web UI themselves. The only option on the `skip-deep-links` path, where no CR will exist to write to.
- **⚠️ Write the description to `<CR_REF>` without a review** — never first.
- **Stop** — first, when a retry can't reach a review. Nothing is written.

An answer typed in place of these is the change the user wants: revise and present the draft again.

### Open the CR and write it

Reached on an `approved` review, or on the ⚠️ write choice from the fallback. Editing a description is reversible, which is why the review's sign-off is enough to write on. On 401/403 or similar auth failure, surface the error and ask the user to refresh credentials — do not silently fall back to copy-only. The draft is `DESC_DRAFT_PATH`.

**Run the three steps below one at a time, each after the last one's output is in hand.** Each takes what the one before printed: `CR_URL` and `CR_IID` come from the `--open` block, or from Step 1's on a pre-existing CR. Never work a number out from another CR's: numbers are shared across the project, so the next one may already be someone else's.

**1. Open the CR, if Step 1 said one is pending.** On `CR_PENDING=1`, this is where the CR first exists, and it exists carrying the text the author just approved:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/prepare-review.sh" --open --onto <BASE_BRANCH> \
  --title "<the Step 3 title>" --body-file <DESC_DRAFT_PATH>
```

It emits `CR_URL`, `CR_IID`, `CR_DRAFT`, `CR_CREATED=1`, `BASE_BRANCH`, and `DELETE_BRANCH_ON_MERGE` — act on that last one per "Branch deletion on merge". A `CR_CREATE_ERROR=` line is an auth or forge failure: surface it and stop, with the approved draft still in hand. On `CR_PREEXISTING=1` there is nothing to open; carry that CR's URL forward.

**Then, on GitLab with a predecessor, set the ordering link.** The invocation and the degrade ladder are in the cookbook's "Linking an ordering dependency between CRs":

```bash
glab api -X POST "projects/:fullpath/merge_requests/<CR_IID>/blocks" -F blocking_merge_request_iid=<predecessor-iid> [-F blocking_project_id=<id>]
```

Add `blocking_project_id` when the predecessor is in another project. **Detect by attempt, don't pre-probe:** `201` linked · `409` already linked (fine) · `404` the instance predates the API (< 17.5) · `403` not Premium/Ultimate or no permission.

- **`201` / `409`:** GitLab now blocks the merge until the predecessor merges.
- **`404` / `403`:** the `Depends on` line is the only ordering signal. Tell the user, not the description, that the order isn't enforced, and that they can set it in the UI if the instance supports it.

Either way the description stands as approved.

**Then, on GitHub with a predecessor, link the stack.** A PR that targets the PR below it is ordered for git but isn't one of GitHub's stacks: the stack view and the stack number on each PR appear only once the PRs are linked. The branch being stacked (`STACK_CR_IID`, from `/anchor:stack`'s new branch, an `--onto`, or the Base question) is the author's stack intention, so link it now rather than leaving a step for the web UI. Only on a CR this run opened (`CR_CREATED=1`); a pre-existing one was linked or not by whoever opened it, and `/anchor:stack` reports which:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/stack.sh" link [--repo <path>]
```

| Result | Then |
| --- | --- |
| `LINK=done` | carry `NATIVE_STACK_NUMBER` into the closing report (`stack #<n>`) |
| `LINK=unchanged` | nothing to add: the PRs below were linked and GitHub took this one in |
| exit 66, `CONFIRM_OTHERS=<pr>:<author>,…` | someone else opened a PR in the stack, and linking puts it in a stack its reviewers see. Ask (header `Link`): **Link** (re-run with `--allow-others`) or **Leave unlinked** |
| `STACK_ERROR` naming the gh-stack extension | name `gh extension install github/gh-stack`, then `/anchor:stack link` |
| `STACK_ERROR` naming a host with no stacks | say nothing: the chained targets are all this host has |
| any other `STACK_ERROR` | say it in one line, and name `/anchor:stack`, which shows the stack and what to fix |

The PR is open whatever the link does, so none of these stops the flow. On GitLab there is nothing to link: the chained targets are the stack.

**2. Expand the deep links against the URL.** The placeholders can only become URLs once the CR has one:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/deep-links.sh" --expand <DESC_DRAFT_PATH> \
  --forge <FORGE> --cr-url <CR_URL> --base origin/<BASE_BRANCH> [--repo <path>]
```

It rewrites the draft in place and reports `EXPANDED=<n>`. All-or-nothing: an unresolved placeholder leaves the file untouched and exits non-zero, which means the `--check` in the output checklist was skipped or the tree moved since. Fix what it names and re-run — the CR is already open and carrying the approved prose, so nothing is lost. Skip this on `skip-deep-links`, where the draft carries no placeholders.

**3. Write the expanded body to the CR.** The `--open` above already landed the approved text, so this is the same write in both cases: it replaces that body with the expanded one, or updates a pre-existing CR.

**Screenshots referenced by local path (GitLab) upload first.** `glab api --method POST projects/<id>/uploads --form "file=@local.png"` returns a `markdown` field pointing at a hosted URL — swap each local reference for its upload result in `DESC_DRAFT_PATH` before the write below, so the description lands with working images on the first try. See the forge cookbook's binary-upload recipe; the `-F`/`--form` distinction there is the part that bites.

Then write it:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/prepare-review.sh" --write --body-file <DESC_DRAFT_PATH> \
  --status-section <CR_REVIEW_STATUS_PATH> --cr <CR_IID> [--repo <path>]
```

The script puts the Review status section back on a copy of the draft, joined with whatever the CR holds now, and writes that copy, so `DESC_DRAFT_PATH` stays the text the author approved. Don't splice the section into the draft or write the description with `gh pr edit` / `glab api` yourself: the section is anchor's record, written without a prompt (CONFIRM-17), and this one call is what an allow rule names. It emits `CR_WRITTEN=1` and `STATUS_CARRIED=<0|1>`, and saves the description it replaced without reporting where (FORGE-13). A `CR_WRITE_ERROR=` line is either a refusal or a failure; surface it and stop. A refusal names a CR whose source branch isn't this checkout's, so its number didn't come from this branch's CR, or a deep-link placeholder still in the body, which `--expand` didn't finish: fix what it names, re-run the expansion, and write again. A failure is an auth or forge error, surfaced the same way as `CR_CREATE_ERROR`.

Report the write as one line once **Label it and set the milestone** below has run — the CR URL, that the description landed, and what the metadata came out as. **No CR to write to** (`skip-deep-links`, or the user picked copy-only): print the body for them to paste into the web UI themselves.

### Label it and set the milestone

**First, whether the metadata is yours to set.** A contributor can open a CR from a fork, but only someone with triage access to the project (GitHub) or the Developer role on it (GitLab) can label it or attach a milestone. Ask once, with `--repo <path>` when operating against a non-cwd repo:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/forge-triage.sh" --kind cr
```

`CAN_TRIAGE=0` → skip this step: no listing, no backup, no edit. Say in the write report that the CR carries no labels or milestone because the user's access to the project doesn't let them set either, and a maintainer sets them. `1` or `unknown` → carry on below.

A CR sits in the same triage queues an issue does, so give it the project's own labels and, where one fits, its milestone. Read the project's label set and its open milestones rather than naming one from memory — the listing calls are in the cookbook's "Labels and milestones" — then read what the CR already carries, which is what decides how much of it is yours to set:

```bash
# GitHub
gh pr view <CR_NUMBER> --json labels,milestone

# GitLab
glab mr view <CR_IID> --output json
```

Match the change against the descriptions the repo ships on its labels and apply the ones that plainly fit and the CR is missing. `--add-label` and `--label` add, so a CR the user already labelled keeps what it has; `--milestone` **replaces** on both forges, so attach one only where the CR has none and exactly one of the open ones fits. Where several labels are plausible and only one belongs, or several milestones fit, ask with `AskUserQuestion` — no label and no milestone are both legitimate answers, and where the project defines none, set nothing and don't raise it.

When a label or a milestone is about to be set, save the whole CR first, since `--write` saved only its description. Skip this where nothing is set. The flags are in the cookbook's "Back up before an overwrite"; retarget it like the calls below:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/forge-backup.sh" --kind cr --id <CR_NUMBER|CR_IID> --expect-url <CR_URL> [--repo <path>]
```

Edit on `BACKUP_SAVED=1`. A `BACKUP_ERROR=` line is a failed read or a backup of some other CR; surface it and stop.

```bash
# GitHub
gh pr edit <CR_NUMBER> --add-label "<label>" --milestone "<milestone title>"

# GitLab
glab mr update <CR_IID> --label "<a,b>" --milestone "<milestone title>"
```

Retarget the listing and these calls per "Operating against a non-cwd repo" (`-R`, `TARGET_PROJECT` for `{owner}/{repo}` in the `gh api` milestones path, `--hostname` for self-hosted GitLab). The full flag set and the CLI gaps — `gh` has no `milestone` command, and `gh pr edit` has no plain `--label` — are in the cookbook's "Labels and milestones".

### Report the branch's pipeline

Run this once the description has landed, as `${CLAUDE_PLUGIN_ROOT}/guides/watching-a-pipeline.md` describes, with `--repo <path>` when operating against a non-cwd repo:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/pipeline-after-push.sh" --skill prepare-review --probe   # foreground
bash "${CLAUDE_PLUGIN_ROOT}/scripts/pipeline-after-push.sh" --skill prepare-review           # background, on PIPELINE_WATCH=launch
```

Call it whether or not this flow pushed. It gates on the runs already reported, so a CR opened on the commit `/anchor:commit` just pushed and reported comes back `PIPELINE_WATCH=skipped`, `already-reported`, and nobody is told twice about one pipeline. Two cases still report: a force-pushed rebase is a *new* commit, and where CI is gated on the CR (`on: pull_request`), the pipeline that opening it starts is one nobody has seen — the push-time watch found nothing to report.

### The ordering dependency (when Step 2 captured one)

On GitLab it is set in "Open the CR and write it", once the CR exists. On GitHub the ordering link is the stack, linked in that same step; beyond it, the Step 3 `Depends on #<num>` line is the only signal, so tell the user in the closing report that GitHub won't enforce the order. No predecessor captured (a single CR, or an independent one) → skip this entirely.

> **On GitHub, one web-UI step remains:** `gh` exposes no equivalent upload endpoint, so screenshots embedded in the description must be dragged into the forge editor. After **Yes (write)** lands the body, open the CR in the browser, drop each PNG, and re-save — GitHub rewrites the local paths to hosted URLs. **On GitLab this step doesn't exist** — the "Write it" step above already uploaded each screenshot through `glab api --form` and wrote the description with hosted URLs, so there's nothing left to drag in.

### Announce what this run did

The last step of the phase, once every mutation above has landed. Siblings in the suite react to what anchor says it did; nothing here reads the output, and a machine where nobody is listening pays nothing for it.

**Exactly one announcement per run**, chosen by `CR_CREATED` from the `--open` block where this run opened the CR, and `0` where the CR existed before this run (Step 1's recon always reports `0`):

- **`CR_CREATED=1`** — announce nothing. `prepare-review.sh` already announced `cr.created` when it opened the CR, and setting up a CR this run just opened is not an update to it.
- **`CR_CREATED=0`** — the CR existed before this run and this run changed it:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/announce.sh" cr.updated \
  "uri=<CR_URL>" "title=<CR_TITLE>"
```

One announcement for the whole phase rather than one per mutation: a run that wrote a description, set labels, and attached a milestone changed one thing as far as a subscriber is concerned, and emitting per-mutation would make every consumer debounce. Skip it entirely where nothing was written — copy-only, or `skip-deep-links` with no CR to write to.

The publisher exits 0 on every path, so this can never turn a CR that landed into a tool call that failed. The contract it satisfies is in the marketplace repo at [`authoring/plugin-contract.md`](https://github.com/chris-peterson/claude-marketplace/blob/main/authoring/plugin-contract.md).
