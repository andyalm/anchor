---
name: commit
description: Stage changes, run tests, review the diff and drafted commit message with the user, then commit and push once they approve. Use when work is ready to commit or push; the diff review is a step of this skill, so don't offer to show the changes as a separate step beforehand.
---

# Commit and Push

Stage the paths you changed and read the repo's state, run tests, draft a commit message, review the pending changeset, then — once the review is clean — commit and push in one step.

**Don't narrate your work.** Every step below is an operating instruction, not a script to read aloud — follow the execute-quietly discipline: `${CLAUDE_PLUGIN_ROOT}/guides/execute-quietly.md`. For `/commit`, the only things worth surfacing are the resolved repo in one line, a failing test, any branch/shape decision that needs the user, and the review verdict; where a step prescribes exact output (e.g. `Committed [short-sha], pushed`), emit that and nothing more. **The message is presented once, at the review (Step 5)**: in `edit` mode the buffer the user saves is the message, and in `diff` mode it's printed verbatim with the launch manifest, since a diff viewer hides it or can't show it. Don't print it again or ask about it separately. No "checks pass, now staging…" transitions: run the step, read the result, move on.

**The pre-flight is internal — present the decision, not the derivation.** Staging, the working-tree state, the squash-gate result, the ahead-count, and the commit-vs-squash routing rationale are all inputs that *drive* the next decision; they are not output. Surface the decision and its options — the proposed route, the drafted message — never the `KEY=value` a helper emits, the "one commit ahead, unpushed" bookkeeping, or the chain of internal facts that led to the route. A sentence that explains *why* before it shows *what*, walking the user through the state you just read, is the failure this catches.

```mermaid
%%{ init: { 'look': 'handDrawn' } }%%
flowchart TD
    Start(["/commit"]) --> Stage

    subgraph "Step 1: Recon"
        Stage["commit-preflight.sh"] --> Staged{STAGED?}
        Staged -->|Yes| ReadDiff["Read staged diff"]
        Staged -->|No| CheckHead{AHEAD >= 1?}
        CheckHead -->|No| Stop([No local changes])
        CheckHead -->|Yes| ReadHead["Push-existing: skip to review"]
    end

    subgraph "Step 2: Tests"
        Tests["Run test suite"] --> TestResult{Tests pass?}
        TestResult -->|No| FixTests["Fix failures"] --> Tests
    end

    subgraph "Step 3-4: Draft & shape"
        Draft["Draft commit message"] --> OnDefault{On default branch?}
        OnDefault -->|Yes| Branch["Create feature branch"] --> Shape
        OnDefault -->|No| Shape["Decide new commit vs squash"]
    end

    subgraph "Step 5: Review changeset + message"
        ReviewStep["Review diff + message in tool"] --> Review{Review verdict?}
        Review -->|changes-requested| FixReview["Fix working tree / message"]
    end

    subgraph "Step 6-7: Commit, push, watch"
        CommitPush["commit.sh: commit + push"] --> Watch["pipeline-after-push.sh"]
        Watch --> Done([Committed, pushed, pipeline reported])
    end

    %% Cross-subgraph edges live here, after every node is declared: mermaid
    %% assigns a node to whichever subgraph mentions it first, so wiring these
    %% inline would pull ReviewStep and CommitPush into the wrong boxes.
    ReadDiff --> Tests
    TestResult -->|Yes| Draft
    Shape --> ReviewStep
    ReadHead --> ReviewStep
    FixReview --> Tests
    Review -->|approved| CommitPush
```

## Task tracking when orchestrated

Settle whether the task tools exist and whether an orchestrator owns the list as
`${CLAUDE_PLUGIN_ROOT}/guides/task-tracking.md` describes. **Only track tasks
when orchestrated:** under an orchestrator, run silently inside its list. Without
one, `/commit` is a direct interactive invocation, so **don't create a task
list.** It's a short flow whose payoff is seeing the review quickly; a five-item
task list is exactly the ceremony that buries the preview. Just run the steps.

Review precedes the commit on purpose: the pending changeset (and the drafted
message) are reviewed against `HEAD`, and only a clean verdict commits and pushes.
A `changes-requested` verdict sends you back through tests and re-review rather
than amending a commit that already exists.

## Target repo

Before anything else, resolve which repo this operates on — the working directory isn't a reliable proxy (edits may have landed in a sibling repo). Re-resolve on every invocation; don't assume the previous target carries forward.

- **With an argument** (`/anchor:commit <name>`): resolve the name — `bash "${CLAUDE_PLUGIN_ROOT}/scripts/resolve-target.sh" <name>` (see the cookbook's "Resolving a named target repo"). On `TARGET_VIA=resolved`, use `TARGET_LOCAL` as the checkout; committing needs a work tree, so if `TARGET_LOCAL` is empty (the repo exists on the forge but isn't the one you're standing in) say so and stop rather than committing to the wrong place. `ambiguous` → prompt with `TARGET_CANDIDATES`. `cwd` (no match) → fall back to a case-insensitive substring-match of `<name>` against the basename of every git repo the session has touched; one match → use it (confirm in one line), zero/multiple → ask.
- **No argument**: don't probe for it — the pre-flight in Step 1 defaults to the working directory and reports the checkout it resolved as `REPO_ROOT`. Read it from that block rather than spending a call on `git rev-parse --show-toplevel`. If the session touched more than one repo, or edits landed outside it, state that resolved path and ask which to target before going further.

Run git with `-C <checkout>` when the working directory isn't the target, rather than `cd`. The test runner in Step 2 and every git command below operate on the resolved checkout. The helper scripts this skill launches — `commit-preflight.sh`, `review-diff.sh`, `commit.sh` — read their own `origin`/git state, so pass them the same target with `--repo <checkout>`. On its own each would otherwise fall back to the cwd repo.

## Step 1: Stage and read changes

**This is the first command the flow runs.** It's cheap, deterministic, and it decides whether the later steps have anything to do — so nothing precedes it, tests included. Run the pre-flight recon **once**; it stages the paths you name, then gathers the resolved checkout, staging state, stat, branch/default, ahead-count, squash gate, and `anchor.*` config into one `KEY=value` block, so the steps below read a single command's output instead of six separate probes:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/commit-preflight.sh" --path <p> [--path <p>...] [--staged-path <p>...]
```

**Name every path you changed, and nothing else.** One `--path` per file, relative to `REPO_ROOT`; an absolute path is refused. This is not `git add -A`: a checkout can be shared with another agent session, and staging the whole tree puts that session's in-flight files into your review and your commit, under a message that doesn't describe them. Take the list from the edits *you* made this session — the files you wrote, plus any you deleted or renamed. A path with nothing to stage is an error (exit 65), which is how a typo or a wrong-root path surfaces instead of quietly dropping a file from the commit.

**A file you staged only part of goes in as `--staged-path <p>`**, not `--path`. It isn't staged, and the commit carries its staged hunks and nothing else. Naming a partly staged file as `--path` exits 67 with the index untouched, because `git add` would fold in the hunks you left out. On that exit, decide which you meant: only the staged hunks (`--staged-path`), or the whole file (`--path`, after staging the rest yourself).

If the user asks to commit work you didn't make yourself, list the paths from `git status --porcelain` first, show them, and confirm the set before staging.

Act only on the keys; don't re-run the folded-in probes (`git add`, `look-ahead.sh`, `squash-check.sh`):

| Key | Use |
|-----|-----|
| `REPO_ROOT` | the resolved checkout — the target this run operates on (see "Target repo") |
| `STAGED` | `1` → a path you named has a change to commit (read its full diff below, then test in Step 2); `0` → see push-existing |
| `OTHER_STAGED` | `>0` → someone else staged paths you didn't name. Say so, name the count, and carry the same `--path` list into Steps 5-6 so their work stays out of your commit. Don't unstage it — it isn't yours |
| `RENAME_SOURCES` | the old names of renames whose new name you named. They are part of this commit, not someone else's work: the review and the commit carry them with the new names, so name only the new name |
| `STAT` | the diffstat total — what's in scope |
| `BRANCH` / `DEFAULT_BRANCH` / `ON_DEFAULT_BRANCH` | the branch decision in Step 4 |
| `AHEAD` | unpushed commit count; on a branch never pushed, the commits no origin ref holds — drives push-existing |
| `UNPUSHED_BASE` | the commit the unpushed ones start after — the left side of the push-existing range |
| `SQUASH` / `SQUASH_FORCE_PUSH` / `ALLOW_MESSAGE_AMEND` / `PRIOR_SUBJECT` | the squash gate in Step 4 |
| `CR_REF` / `CR_URL` | the branch's CR as its forge writes it (`<repo>#<n>`, `<repo>!<n>`) and its page, for Step 5's manifest; empty with no CR |
| `ANCHOR_CONFIG` | the `anchor.*` keys (JSON) for Steps 3-4 |

When `STAGED=1`, read the staged diff of the paths you named so you can draft the message. The rest of the index can hold another session's work, which the message must not describe:

```bash
git diff --cached -- <p> [<p>...]
```

**Push-existing** — when `STAGED=0`, whatever `OTHER_STAGED` says (a path someone else staged is never pushed by this route): if `AHEAD` is `0` or empty, nothing is staged and nothing is unpushed — warn there are no local changes and stop. If `AHEAD` is `≥1`, the branch has unpushed commit(s) to push: **skip Steps 2-4**, review that range in Step 5 (`review-diff.sh --commit`, not `--local`), and push in Step 6. Read the range (substitute `UNPUSHED_BASE`):

```bash
git diff "<UNPUSHED_BASE>...HEAD"
```

(The message-only-amend case — an unpushed commit whose *message* is wrong, tree unchanged — is the `ALLOW_MESSAGE_AMEND` path in Step 4, not this push-only path.)

## Step 2: Run tests

Reached only when Step 1 found something to commit (`STAGED=1`). **Skip the suite on the push-existing and nothing-to-do routes** — there's no new code to test, and those commits were tested when they were made. Running it there spends the wall-clock of a full suite to learn the run is a `git push`.

Look for a test runner in the project (e.g., `just test`, `npm test`, `dotnet test`, `pytest`, `go test ./...`, a `Makefile` test target) and run it. Discovery is yours on purpose rather than scripted: you can report progress on a slow suite, pick the right target when a repo exposes several, and act on a failure in the same pass.

**A `verify` skill is the runner.** Where the project or user has a skill named `verify`, invoke it as this step instead of discovering a runner. Claude Code tells Claude to run that skill right before committing, so this run is that one: don't run it again before Step 6.

**Gate on the exit code, not on the output.** A suite's stdout is not a reliable pass/fail signal: a runner that exercises a validator against known-bad fixtures prints `*** Found 1 error(s)` on a *successful* run, and `| tail -30` of that reads as a failure. Reading the output then re-running to get a clean exit code runs the suite twice. So capture the status on the first invocation and let that decide. Run the suite bare and read the status the harness reports with it; a non-zero exit is surfaced without you asking for it. Where you need a pipeline's status, put the pipeline in a script and run the script — the safety analyzer reads only the outer command line, so `${PIPESTATUS[0]}` inside `bash run-tests.sh` costs nothing, while a `;`-sequenced `echo "exit: $?"` on the command line is gated on its shape and no allow rule can reach it.

**Run the suite as its own Bash call.** Don't chain it onto another command with `&&` or fold it into a `$(…)`: a compound hides the consequential step from the permission prompt, and a non-zero exit from either half becomes ambiguous.

**A passing suite is silent.** Don't report it: it's an input to the next step, not a decision the user makes (`${CLAUDE_PLUGIN_ROOT}/guides/execute-quietly.md`). Proceed to Step 3 without a word about tests.

If tests fail, **stop and fix them**. Present the failures and help the user resolve them. Do NOT proceed to Step 3 until the test suite exits cleanly. No exceptions — "pre-existing" failures still block the commit.

If no test suite is found, skip this step silently.

## Step 3: Write the commit message

Write the message following the format in `${CLAUDE_PLUGIN_ROOT}/templates/commit-message.md` — it owns the *shape* (the [cbea.ms](https://cbea.ms/git-commit/) rules and the trailer). Spend your effort on the *why*; the code already shows the *how*. If the change is trivial (typo fix, one-liner), a subject-only message is fine. The message says why the change exists; why a given line is the way it is, what you weighed, and what you want checked go in Step 5's notes, which the reviewer reads on the line and which leave with the review (`${CLAUDE_PLUGIN_ROOT}/guides/review-notes.md`).

Keep the body free of loaded framing — temporal blame, size-minimizers, self-congratulatory adverbs, defensive softeners. The tone discipline lives in `${CLAUDE_PLUGIN_ROOT}/guides/loaded-framing.md` (shared with `prepare-review` and `issue`); consult it while drafting.

### Honor `anchor.*` config

`ANCHOR_CONFIG` from Step 1's block holds the `anchor.*` keys as JSON (`{}` when none); the names come back lowercased (`anchor.worktrackerbaseuri`) — match case-insensitively. Apply the keys relevant to a commit; absent keys keep `anchor`'s defaults — never invent a value:

- **`anchor.workTrackerBaseUri`** — when the user mentions a ticket (a full tracker URL, or a bare id), append a `Refs:` trailer (a footer line after a blank line, below the body): use a full URL as-is, or build `<base-uri><id>` from a bare id. Don't scrape the branch or prompt for a ticket — no mention, no trailer. Skip it for a trivial subject-only commit unless the user asks.
- **`anchor.commit.rules`** — an extra rule layered onto the default commit-message rules for this message (the escape hatch for anything without a dedicated key).
- **`anchor.commit.verbosity`** — an integer 1–100 setting where the message *body* sits between brevity and thoroughness. **Unset behaves as `50`**: the why, plus the context the diff doesn't carry. **It is not a word budget** — nothing is counted or truncated, and two changesets at the same setting run to different lengths. Clamp an out-of-range or non-integer value into the 1–100 band and say so once rather than failing the draft.

  Apply it to the body alone. **The subject line is not on the dial** — its format rules (imperative, ≤50 chars, no trailing period) are the template's and hold at every setting, and so does the `Refs:` trailer. Work down this order and stop where the draft balances where the setting asks: asides and the clause qualifying a claim nobody disputes → the decisions-and-alternatives prose, down to the decision itself → the context paragraph, down to its *why* sentence. The floor is one sentence of why; a trivial change still earns the subject-only message the template allows, which is a judgment about the change, not a verbosity setting.

See `${CLAUDE_PLUGIN_ROOT}/guides/configuring.md` for the full key set.

Write the drafted message to a temp file (`$(mktemp -u /tmp/commit-msg.XXXXXX).md`) with the Write tool — the literal `/tmp` is what a caller's `Edit(//tmp/**)` grant reaches (`${CLAUDE_PLUGIN_ROOT}/guides/temp-paths.md`). Step 5 passes it into the review so you review the message alongside the diff, and Step 6 commits it (or the reviewer's edited version).

## Step 4: Settle the branch and shape

Nothing is committed in this step — it settles *where* and *how* the commit lands: the branch to commit on, and whether this is a new commit or a squash. The **message itself isn't confirmed here** — it rides into the Step 5 review, where you read it beside the diff.

**Show the `--stat` summary from Step 1 only when this step actually asks the user something** — the branch prompt or the squash prompt below. There it's the scope the choice applies to. On the path where neither fires (the ordinary `SQUASH=blocked` commit on a feature branch, which is the common one), there is no question for it to qualify, and Step 5's review opens on the same changeset moments later; printing it there is a line of output attached to no decision.

### When on the default branch — create a feature branch first

The commit **pushes** (Step 6), so landing directly on the default branch publishes to it. Step 1's block already resolved this: `ON_DEFAULT_BRANCH=1` (HEAD is `DEFAULT_BRANCH`) is the case to guard. **When it's `1`, don't commit onto the default branch** — a commit meant for a CR belongs on a feature branch, and pushing to the default branch directly lands the work with no CR for anyone else to review. Step 5 reviews the diff and the message on both paths; what the default branch skips is the CR, not the user's own look at the change — so describe this choice as landing without a CR, never as skipping or bypassing review. Offer the branch, named from the subject you just drafted:

- **Slug the subject** — lowercase, non-alphanumeric runs → single hyphens, trim leading/trailing hyphens, cap ~50 chars. `Add retry to checkout` → `add-retry-to-checkout`.
- Ask with `AskUserQuestion` (header `Branch`), recommended option first so the default lands on branch creation:
  1. **Create branch `<slug>`** *(recommended)* — `git checkout -b <slug>`, then the rest of the flow commits and pushes onto it.
  2. **Commit to `<default>`** — the deliberate, explicit direct-to-default case (a release commit, a docs typo on `main`); the flow proceeds and pushes to the default branch, so the change lands without a CR. Never the default path.
  3. **Edit name** — take a name from the user, then `git checkout -b <that>`.

Create the branch (when chosen) **before** the commit, so the commit lands — and pushes — on the feature branch. Once `/commit` pushes that branch, `prepare-review` opens the CR against it (it operates on an already-pushed branch and never pushes itself).

Committing directly to the default branch is never a squash target — the gate below returns `SQUASH=blocked`, so even the "commit to `<default>`" path lands as a new commit rather than amending the published tip.

### Squash gate

Whether squashing the staged changes into HEAD (via `git commit --amend` in Step 6) is on the table comes from **Step 1's block** — the gate is *"is HEAD out for review?"*, decided by `squash-check.sh` (folded into the recon), which returns only what you act on:

| Key | What to do with it |
|-----|--------------------|
| `SQUASH` | `allowed` → amending HEAD is safe; offer squash (gated further by relatedness below). `blocked` → the ordinary new commit (below) |
| `SQUASH_FORCE_PUSH` | meaningful only when `allowed`: `1` → HEAD is pushed (a draft CR, or no CR), so the amend must be followed by `git push --force-with-lease` in Step 6 |
| `ALLOW_MESSAGE_AMEND` | `1` → squash is `blocked`, but a message-only amend is permitted (the ready-CR case); gates the exception below. `0` → no amend of any kind |
| `PRIOR_SUBJECT` | HEAD's subject, for the squash option text |

The gate folds the push-state probe (including the no-upstream `origin/<default>..HEAD` fallback), the author guard, and the CR-draft probe into that decision — don't re-run them. It deliberately does **not** emit *why* squash is blocked: the block reason, push count, CR state, and author identity stay inside the script, so there's nothing here to narrate or keep quiet by hand (`${CLAUDE_PLUGIN_ROOT}/guides/execute-quietly.md`).

### When `SQUASH=blocked` — the ordinary commit

The vanilla path, and the common one: HEAD isn't yours to rewrite or it's out for review, so a plain new commit is the only sensible outcome — exactly what the user asked for when they said "commit." Nothing to confirm here — the message is reviewed in Step 5, and the shape is a **new commit**, so proceed straight to Step 5. The user never raised squashing; don't mention it.

**Narrow exception — message-only amend (`ALLOW_MESSAGE_AMEND=1`).** When the helper permits a message-only amend and the user reports the *message* (not the code) is demonstrably wrong — pasted from a different repo, references identifiers that don't exist here, doesn't match what the diff does — the tree is unchanged, so the reviewer-protection motivation doesn't apply. Plan a message-only amend via Step 6's `commit.sh --mode amend --force-with-lease` to fix the message. There is no tree change for Step 5 to review, but the corrected message still publishes under the user's name: print it verbatim in a fenced block, then ask one `AskUserQuestion` (header `Amend`) whose approve option names both halves, "amend to this message and force-push (`--force-with-lease`); the tree is unchanged", and carries the corrected message as its `preview`. Ask it in a message of its own, after the message is on screen (`${CLAUDE_PLUGIN_ROOT}/guides/asking-for-approval.md`). Anything other than that option amends nothing. The flag fires only where this is safe (a ready CR whose tree a message fix leaves untouched); when it's `0`, no amend — a new commit is the only path. Do not extend it to content rewrites; the moment any file content moves, the standard gate applies again.

### When `SQUASH=allowed` — apply the relatedness judgment

The gate is open; now *your* judgment decides squash vs new commit. Decide whether the staged changes are **related** to the prior commit (continuation, fix, or refinement of the same work) or **unrelated** (different topic, different files, new task):

- **Related** → recommend squash
- **Unrelated** → recommend new commit

When `SQUASH_FORCE_PUSH=1` (pushed draft CR), annotate the squash option so the user knows the follow-up push is a force-push — e.g. `_(CR is draft — mutable history is the norm; amend force-pushes with lease)_`. Don't let it flip the recommendation; a draft's history is expected to move.

Present the two options in recommended-first order (the message is reviewed in Step 5, so there's no message-edit option here):

If recommending a new commit:

1) **New commit** _(* recommended)_
2) **Squash into "[PRIOR_SUBJECT]"**

If recommending squash:

1) **Squash into "[PRIOR_SUBJECT]"** _(* recommended)_
2) **New commit**

Record the choice (new commit vs squash) and proceed to Step 5; the review runs before either is executed. **On squash, rewrite the message file now** as one message covering both the prior commit and the staged changes, so the text Step 5 shows is the text Step 6 commits.

## Step 5: Review the pending changeset

Before committing, open the pending changeset — the exact changes Step 6 will commit, against `HEAD` — in a visual review, **with the drafted message shown alongside it**. Launch the **dispatcher** in `--local` mode with `--message-file` (the message file from Step 3). It stages the paths you name so a new file is in the diff at all, diffs those paths (and the old name of any rename among them) against `HEAD`, and nothing else in the tree (the index instead, when you name a `--staged-path`, since the tree still holds the hunks the commit leaves out), seeds the drafted message (subject as the headline, body as prose) plus a repo/branch/summary header, runs the mode the subject calls for — a git range names a base to compare against, so that is `diff`, which opens in revdiff (`anchor.diff.tool` is ignored in 2.0; see the configuring guide's Defaults table), and — once it closes — prints the normalized result on its own stdout. So you review the message and the diff *together*, with no separate chat gate.

Run it as the review loop in `${CLAUDE_PLUGIN_ROOT}/guides/running-a-review.md` describes — probe, background launch, manifest, chat feedback while it's open, reading the verdict. What's particular to a commit:

**Notes on your changes** (COMMIT-23). Before the launch, write a note for each hunk a reader would stop and ask about, by the bar in `${CLAUDE_PLUGIN_ROOT}/guides/review-notes.md`: one per hunk at most, none on a mechanical change, and none at all for a changeset with nothing to ask about. When the caller handed you notes (`/anchor:review` hands each kept item's reason), seed those and add your own only for hunks they leave unexplained. Write them to a unique temp file as `{"notes": [{"file": "<path>", "line": <n>, "note": "<text>"}]}` (a line numbered in the working tree; no `line` for a note on the whole file) and pass it to the launch as `--notes`. With no notes, leave `--notes` off.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-diff.sh" --skill commit --probe --local [--from <sha>]
```

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-diff.sh" --skill commit --mode <REVIEW_MODE> --local --message-file <commit-msg-path> --path <p> [--path <p>...] [--staged-path <p>...] [--notes <notes.json>] [--from <sha>]
```

The notes are context the review carries, not a step of their own: write the file without comment. When the launch exits 65 with `NOTES_ERROR` lines instead of a verdict, nothing opened. Each names a note the review has nowhere to show: move it onto the change it explains, or drop it, and launch again.

- **The manifest** is the table in `${CLAUDE_PLUGIN_ROOT}/guides/execute-quietly.md`: **Repo** is `CR_REF` linked to `CR_URL` (the repo and branch when there's no CR), **Size** is Step 1's `STAT`, and **What's next** is the commit and push, the commit alone when the user asked to hold the push, or, when the push rewrites the branch, the `Force-push` question before the commit (Step 6). When the probe reports `REVIEW_MODE=diff`, print the message itself verbatim under the table in a fenced block (`${CLAUDE_PLUGIN_ROOT}/guides/execute-quietly.md`): revdiff shows it in a `(context).md` file the reviewer can approve without opening.
- **Notes the tool can't show.** When the probe reports `REVIEW_PRELOADS=0`, the review opens without them: list them in the manifest, one line each, `file:line` and the note.
- **A base the caller hands you.** A caller that wants the commit review to show more than the commit hands `--from <sha>`. Add it to the probe and the launch: the diff then runs from that commit, holding the commits on top of it as well as the paths about to land, and the header says what it is since (DIFF-50). It widens what the user reads and nothing else: staging, `REVIEW_INDEX`, and the commit still cover only the `--path` list. Size in the manifest is the round's own `STAT`, then *shown since `<sha>`*. A reply to it (`changes-requested`) drops `--from`, since it shows only what changed in answer.
- **The same `--path` and `--staged-path` lists** you gave the Step 1 pre-flight. The review and the commit have to cover the same set of files, or the user grades a changeset that isn't the one that lands. A `--staged-path` review shows the index, which revdiff reads with `--staged`.
- **Push-existing** (Step 1 found nothing staged, unpushed commits to push) has no drafted message; review those commits instead of the working tree: `review-diff.sh --skill commit --commit`, probed with `--commit` in place of `--local`. That path is a diff with no drafted artifact, so it always resolves to `diff`; a `--mode edit` there returns `no-verdict` naming `--mode diff`. Report that rather than pushing unreviewed.

What each verdict leads to here:

- **`approved`** → proceed to Step 6 to commit and push.
- **`changes-requested`** → **do not commit.** Fix the commented lines in the working tree (a reviewer's own edits per `${CLAUDE_PLUGIN_ROOT}/guides/reviewer-edits.md` — keep the fixes, answer the questions, and take their comment lines back out; a fix to a `--staged-path` file reaches the commit only once you stage that hunk yourself), then loop back to Step 2 so tests re-run before the re-review, which opens as a reply to the first: only what you changed, with your answer to each comment on its line (`${CLAUDE_PLUGIN_ROOT}/guides/running-a-review.md`, "Re-reviewing a changeset is a reply"). Seed the replies with `review-reply.sh --state <REVIEW_STATE> --replies <file>` and the same `--path` list, then launch `review-diff.sh --skill commit --local --reply <REVIEW_STATE> --message-file <commit-msg-path> --path <p>...`. **If a comment's `body` is short** (e.g. "I don't get what this flag means") **and the cited line range contains more than one distinct change** (e.g. two flag additions in a usage block, two unrelated lines in the same range), ask the user which token the comment refers to before fixing — a one-second clarification beats several minutes of guessing wrong. Fix the commented lines themselves; don't expand into adjacent pre-existing code (`${CLAUDE_PLUGIN_ROOT}/guides/changeset-scope.md`).
- **`rejected`** → nothing is committed, and nothing falls back: say the commit stopped, and leave the working tree as it is.
- **`incomplete`** → `Unreviewed changes — what do you want to change?`
- **`no-verdict`** with `raw.exitCode` `undecided` → ask Accept, Reject, or Reopen, and act on the answer as that verdict (`${CLAUDE_PLUGIN_ROOT}/guides/running-a-review.md`).
- **`no-verdict`** with `raw.exitCode` `sandboxed` → the agent's sandbox kept the pane from opening, so the review never ran: run the identical launch again outside the sandbox, with no error banner (`${CLAUDE_PLUGIN_ROOT}/guides/review-fallback.md`).
- Any other **`no-verdict`**, or no verdict line at all → nothing is committed. The ladder's changeset rung is the one to walk — go file by file over the pending changeset in your reply, and print the drafted message verbatim in a fenced block in that same reply, since it publishes with the changeset. The reply opens and closes with the error banner, and the commit waits on the `Unreviewed` question (`${CLAUDE_PLUGIN_ROOT}/guides/review-fallback.md`), asked in a message of its own with the drafted message as the commit option's `preview` (`${CLAUDE_PLUGIN_ROOT}/guides/asking-for-approval.md`); a bare "ok" to the walk-through doesn't commit.

**The message is under review too.** An `approved` review leaves the approved message in the Step 3 message file, the reviewer's edit included, so commit that file as it stands. A review that sends the message back with `editedFields` carrying `target: "commit-message"` (the message as saved before an edit review was switched to the viewer) is revised from that text rather than from the Step 3 draft. A `changes-requested` comment with `target: "commit-message"` is feedback on the message itself — revise the message and re-review. Its `quote` is the `(context).md` line it sat on: a quote from the title or the body is about the message, and one from the size, the box, or the repo and base lines is about the review's own text, which you report back rather than fold into the message. In a mode that can't round-trip an edited message (`capabilities.editableCommitMessage: false`, which is every diff viewer), keep the drafted message unless a comment asks to change it.

## Step 6: Commit and push

Reached only on a clean review (or the message-only-amend exception, which has no tree change to review). `anchor` performs the commit **and** the push through one helper — `commit.sh` — rather than separate `git commit` / `git push` calls: it's a single allowlistable invocation, and it owns the push-variant plumbing (the `@{u}` / `origin/<default>` probes) so that logic never runs from skill prose.

The message file already exists: the one from Step 3, holding the reviewer's edit where Step 5 approved one. For a **squash**, it already holds the combined message Step 4 wrote and Step 5 showed; if you change a word of it now, go back to Step 5. Then launch the helper with the shape chosen in Step 4:

- **New commit** → `--mode new --message-file <path>`
- **Squash** → `--mode amend --message-file <path>`; add `--force-with-lease` when `SQUASH_FORCE_PUSH=1` (HEAD is pushed) and the `Force-push` question below approved it.
- **Message-only amend** (the `ALLOW_MESSAGE_AMEND` exception) → `--mode amend --message-file <path> --force-with-lease` (a ready CR's HEAD is pushed); only after the `Amend` question in Step 4 approved the printed message.
- **Push-existing** (Step 1 found nothing staged but unpushed commits) → `--mode push-existing` (no message file — there's no commit to make).

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/commit.sh" --mode new --message-file <path> --reviewed-index <REVIEW_INDEX> --path <p> [--path <p>...] [--staged-path <p>...]
```

**Hold the push when the user asked to.** When the user asked to look at the commit before it goes out, or to commit now and push later, add `--no-push` to `--mode new` or `--mode amend`. The helper commits, prints `COMMIT_SHA`, `BRANCH`, and `PUSHED=held`, and pushes nothing. Report `Committed <COMMIT_SHA> on <BRANCH>, not pushed`, and that `/anchor:commit` with nothing staged pushes it when they're ready: that run reviews the unpushed commits and pushes them with `--mode push-existing`. A held commit has no commit review to record and no pipeline to watch, so the review record below and Step 7 don't run. `--no-push` on `--mode push-existing`, or beside `--force-with-lease`, exits 64.

**A force-push is its own question.** The review's verdict approves the change, not a rewrite of the remote branch, so whenever the push after the verdict is a force-push, ask before launching `commit.sh`. Use `AskUserQuestion` (header `Force-push`), and name the branch and why its history moved:

- a squash with `SQUASH_FORCE_PUSH=1`: the amend replaces a commit already pushed to `<BRANCH>`;
- the branch was rebased or otherwise rewritten after its last push, by the user or at their request in this session;
- a held amend of a pushed commit, going out now through push-existing.

The options are **Force-push `<BRANCH>` with lease**, **Commit without pushing** (`--no-push`; left off on push-existing, which has no commit to make), and **Stop**, which commits and pushes nothing. Only the first force-pushes. An amend force-pushes with `--force-with-lease`; a new commit or push-existing takes `--force-with-lease --rewritten-history`, and `commit.sh` refuses `--force-with-lease` there without it (exit 64, nothing committed or pushed). Pass `--rewritten-history` only when the history has moved and this question approved the push: a rebase that is pending or planned hasn't moved it, so the new commit goes out with a plain push. The message-only amend's `Amend` question (Step 4) already names its force-push, so it isn't asked again.

Carry the **same `--path` and `--staged-path` lists** through from Steps 1 and 5, so the commit holds exactly what was reviewed. They scope the commit as well as the staging: a path someone else staged stays staged rather than riding into your commit. Each path is committed as the index holds it, so an edit made after the review stays in the working tree.

**Pass `--reviewed-index` the `REVIEW_INDEX` line Step 5's review printed**, from the review whose verdict you're acting on, or from the launch whose `no-verdict` sent you to the chat walk. Every launch that gets as far as opening a tool prints it. A `--path` without it exits 64. It names the index entries the reviewer was shown, and `commit.sh` exits 68 with nothing committed when they've changed since: something staged more of a reviewed file after the review. On exit 68, go back to Step 5 and review again.

Two more refusals come from `commit.sh` itself, and both stop the flow:

- **Exit 69** — an amend, but HEAD can no longer be amended: the CR was marked ready, or HEAD was pushed to the default branch, since Step 1 read the gate. Nothing is committed. Say so and land the change as a new commit (`--mode new`).
- **Exit 71** — a `pre-commit` hook changed what the commit carries after the review. It is committed locally and not pushed, and stderr names the paths the hook changed. Report them and stop; the user decides whether to keep the hook's change (review it, then push) or undo the commit (`git reset --soft HEAD~1`). The message-only amend is the one call that takes no `--path` — there is no tree change to scope, and `--amend` keeps every file the commit already carried.

`commit.sh` picks the push variant itself — `-u origin <branch>` for a branch with no upstream, plain `git push` otherwise, `git push --force-with-lease` when you pass `--force-with-lease`. It also **refuses to commit onto the default branch** unless you pass `--allow-default-branch`; the Step 4 branch guard means you're normally already on a feature branch, so pass that flag only for the deliberate "commit to `<default>`" case the user chose there. Target a non-cwd checkout with `--repo <checkout>`, same as the other helpers.

Read the helper's stdout — `COMMIT_SHA`, `BRANCH`, `PUSH_MODE`, and `PUSHED=ok` on success (`PUSHED=held` with `--no-push`, above). Report the outcome and nothing more — `Committed <COMMIT_SHA>, pushed to <BRANCH>`. If the push is rejected (non-fast-forward, protected branch, auth), `commit.sh` leaves git's error on stderr and exits non-zero; surface that and stop rather than retrying or force-pushing without the lease.

**Record the commit review** (COMMIT-25). When `CR_REF` names a CR and `PUSHED=ok` follows a new commit or a squash, the user approved that commit in Step 5, so mark it in the CR's Review status section as approved at commit:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-status.sh" record --cr <the number in CR_REF> --base '<COMMIT_SHA>^' --head <COMMIT_SHA> --result approved --kind commit
```

**`--kind commit` is not optional.** A look at one commit before it lands is not the review `/anchor:review` makes, with the whole change read and the quality agents examining it; recording it as one would let that review skip the commit. The mark keeps who approved the commit and when, the commit stays unreviewed, and `/anchor:review` asks whether to look at it again.

On someone else's CR it writes only where the description already has the section and the CR is out of draft; `STATUS_SKIPPED` is a finished call. **With no CR yet** (`CR_REF` empty) on a branch other than the default, the mark goes to the local record instead, and `/anchor:prepare-review` carries it into the CR it opens: pass `--local` in place of `--cr <n>`. A `STATUS_ERROR` leaves the commit as it is: say what it reported in one line and go on.

**The forge's own "create a pull request" link is not the handoff.** Pushing a new branch makes GitHub print a `Create a pull request for '<branch>'` URL, and GitLab prints its `merge_requests/new` equivalent; both are in the push output you just read. Don't relay either one. That URL opens the forge's web form, which lands the CR non-draft, with the project template's checklist intact and no Review guide — the shape `/anchor:prepare-review` exists to replace (`${CLAUDE_PLUGIN_ROOT}/rules/use-forge-clis.md`). Where the next step comes up, name the skill: **`/anchor:prepare-review` opens the CR against the branch this just pushed.**

## Step 7: Report the pipeline the push triggered

The push is what starts CI, so this flow is holding the answer to whether the commit went green — don't leave the branch pushed-but-unverified and make the user think to ask. Reached only on a successful push (`PUSHED=ok`); a rejected push has no pipeline to watch.

Launch the watch immediately after reporting the commit, and run it as `${CLAUDE_PLUGIN_ROOT}/guides/watching-a-pipeline.md` describes — the foreground probe, the background launch, superseding an older watch, reading the verdict:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/pipeline-after-push.sh" --skill commit --probe   # foreground
bash "${CLAUDE_PLUGIN_ROOT}/scripts/pipeline-after-push.sh" --skill commit           # background, on PIPELINE_WATCH=launch
```

Retarget it the way you retargeted `commit.sh` (`--repo`). The commit is already reported, so this never holds the flow open — the pipeline report lands when the watch settles.
