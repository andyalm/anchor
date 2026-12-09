# anchor — Spec Coverage Status

Tracking status of the requirements declared in [`SPEC.md`](SPEC.md).

**Last audit:** 2026-12-08
**Spec version:** root SPEC.md (unversioned)
**Plugin version:** 2.0.0
**Coverage:** 368 Covered, 33 Partial, 11 Missing, 0 Contradicts (412 total)

The implementation is the plugin itself — the skill prompts under
`skills/`, the ambient rules under `rules/`, and the helper scripts under
`scripts/`. Every requirement was read against that source on 2026-09-16, so a
row's status is what the code does rather than what the requirement asks for.
Where the two disagree, the divergence is under Open / Needs Decision below.

## Status by category

| Prefix | Count | Status | Notes |
|--------|------:|--------|-------|
| TARGET-01..11 | 11 | 6 Covered, 5 Partial (#179) | Target resolution — `scripts/resolve-target.sh`, each `skills/*/SKILL.md` "Target repo"; every skill routes a name argument through `resolve-target.sh`. `--repo` is read at any argv position and an unrecognized argument is an error rather than a dropped token, so an appended retargeting flag cannot leave a helper on the cwd repo while the flow uses the target (TARGET-09) — `scripts/review-diff.sh` (context-flag pass, `expect_consumed`), `scripts/look-ahead.sh`, `tests/review-diff.test.sh`. A name resolves through the forge CLIs anchor already requires, over the repos reachable on each host `gh auth status` / `glab auth status --all` report as logged in, so no sibling plugin gates the capability (TARGET-01) — `scripts/resolve-target.sh` (`authed_hosts`, `load_hosts`). A bare name matches on the basename exactly and case-insensitively, which is what separates `cloud-toolbox` from the `pwsh-toolbox` GitLab's substring search returns alongside it (TARGET-10) — `scripts/resolve-target.sh` (`collect`, `lower`). `TARGET_LOCAL` holds the working directory's repo only when its `origin` is the repo that resolved, an unauthenticated host is skipped, and a lookup with no host to query says so rather than reporting no match (TARGET-11) — `scripts/resolve-target.sh` (`local_checkout`, `fall_back_to_cwd`) **Gaps (2026-10-01):** TARGET-01: the GitLab name search is unpaginated and the name is not URL-encoded; TARGET-03: only `commit` and `pipeline` say to re-resolve per invocation; TARGET-05: `issue`, `backlog`, `review`, `prepare-review` skip the substring fallback (needs decision); TARGET-06: only `commit` and `pipeline` carry the multi-repo check; TARGET-11: a logged-in host whose API calls fail reads as no match (`scripts/resolve-target.sh`) |
| COMMIT-01..29 (+04a, 04b, 04c, 04d, 04e, 10a; 17 retired) | 34 | All Covered | An upstream counts as the branch's pushed copy only when it carries the branch's name, so a branch created from `origin/main` pushes with `-u origin <branch>` and its unpushed commits are the ones no origin ref holds (COMMIT-29) — `scripts/lib/resolve-context.sh` (`anchor_pushed_ref`), `scripts/{commit,squash-check,look-ahead,commit-preflight,review-diff}.sh`, `tests/commit.test.sh`. On a branch never pushed, the unpushed commits are the ones no origin ref holds, for `AHEAD`, the push-existing range (`UNPUSHED_BASE`), and the squash gate, which blocks an amend of a HEAD an origin ref holds (COMMIT-28) — `scripts/lib/resolve-context.sh` (`anchor_unpushed_count`, `anchor_unpushed_base`), `scripts/{look-ahead,squash-check,commit-preflight,review-diff}.sh`, `skills/commit/SKILL.md` Step 1, `tests/{squash-check,commit-preflight}.test.sh`. A commit the user asked to hold is committed without a push, reported `PUSHED=held`, and pushed later by push-existing; `--no-push` is refused on push-existing (COMMIT-26) — `scripts/commit.sh` (`--no-push`), `skills/commit/SKILL.md` Step 6, `tests/commit.test.sh`. A force-push after a review is asked as its own `Force-push` question naming the branch and why its history moved, and `commit.sh` refuses `--force-with-lease` on `--mode new` and `--mode push-existing` (exit 64, nothing committed or pushed) unless `--rewritten-history` is passed, naming that flag; an amend keeps `--force-with-lease` alone (COMMIT-11, 27) — `scripts/commit.sh` (`rewritten_history`), `skills/commit/SKILL.md` Steps 5/6, `tests/commit.test.sh`. A pushed commit the review covered is marked approved at commit, with who and when, in its own CR's Review status section, or in the local record on a branch with no CR, without counting a review round (COMMIT-25) — `skills/commit/SKILL.md` Step 6, `scripts/review-status.sh` (`record --kind commit`, `--local`), `tests/review-status.test.sh`. The pending changeset's review carries a note on each hunk a reader would ask about, seeded from the caller's where it hands some, read back as read unless edited, and listed in the manifest where the tool can't show them (COMMIT-23) — `skills/commit/SKILL.md` Steps 3 and 5, `scripts/review-diff.sh` (`--notes`), `scripts/lib/change-notes.sh`, `guides/review-notes.md`, `tests/{change-notes,review-diff}.test.sh`. A branch with no commit reviews against the empty tree and offers no squash (COMMIT-24) — `scripts/lib/stage-paths.sh` (`anchor_local_base`), `scripts/review-diff.sh`, `scripts/squash-check.sh`, `tests/{review-diff,squash-check}.test.sh`. Review-first commit-and-push flow (1.0), a squash's combined message written before the review (COMMIT-10a) and a message-only amend shown verbatim with its force-push (COMMIT-13), recon before tests, pipeline watch after the push (COMMIT-21), and the direct-to-default choice described as landing without a CR rather than as bypassing review (COMMIT-22) — `skills/commit/SKILL.md`, `scripts/{commit,commit-preflight,look-ahead,squash-check,pipeline-after-push}.sh`. Staging names its paths instead of adding the whole tree, stops on a path with no change at all, scopes the commit to the same set, and reports a staged path it did not stage rather than committing or unstaging it (COMMIT-04, 04a, 04b). The commit is built from a scratch index holding HEAD plus the named paths' staged entries, so each path lands as staged rather than as its working-tree copy (COMMIT-04b) — `scripts/commit.sh` (scratch-index commit), `tests/commit.test.sh`. A partly staged file is committed as its staged hunks: `--staged-path` takes it from the index without staging, and a `--path` naming one is refused with exit 67 before anything is staged (COMMIT-04d) — `scripts/lib/stage-paths.sh` (`anchor_refuse_partly_staged`, `anchor_require_staged`), `scripts/commit-preflight.sh` (`--staged-path`), `tests/commit-preflight.test.sh`. The review prints a `REVIEW_INDEX` id of the scoped paths' index entries before the tool opens, and the commit requires that id with `--path` and refuses with exit 68 when the entries no longer match it, so a `git add` after the review cannot ship unreviewed (COMMIT-04e) — `scripts/lib/stage-paths.sh` (`anchor_index_digest`), `scripts/review-diff.sh` (`REVIEW_INDEX`), `scripts/commit.sh` (`--reviewed-index`), `skills/commit/SKILL.md` Steps 5/6, `tests/{commit,review-diff}.test.sh`. Restaging the same list is safe for any mix of added, modified, deleted, and renamed paths, because a path already staged in full is skipped — so a staged deletion, or the old half of a rename, cannot make the `git add` fatal for the flows that stage their list twice (COMMIT-04c) — `scripts/lib/stage-paths.sh` (`anchor_stage_paths`, `anchor_other_staged_count`, `anchor_commit_pathspecs`), `scripts/commit-preflight.sh` (`OTHER_STAGED`), `scripts/commit.sh` (`--path`), `skills/commit/SKILL.md` Steps 1/5/6, `tests/{stage-paths,commit-preflight,commit}.test.sh` The review and the commit carry the named paths only, plus the old name of a named rename; a message-only amend commits no staged path; `AHEAD` counts against `origin/<default>` with no upstream; and a commit a git hook changed is not pushed (COMMIT-04, 04b, 04e, 05, 14) — `scripts/review-diff.sh` (`diff_paths`), `scripts/lib/stage-paths.sh` (`anchor_rename_sources`, `anchor_diff_specs`), `scripts/commit.sh` (`--only`, `reviewed_tree`), `scripts/look-ahead.sh`, `tests/{commit,commit-preflight,review-diff,review-edit}.test.sh` **2026-11-09:** push-existing reviews every unpushed commit the push sends, and `STAGED` counts only the paths the run names (COMMIT-05) — `scripts/review-diff.sh` (`determine_commit_range`), `scripts/commit-preflight.sh` (`staged`), `tests/{review-diff,commit-preflight}.test.sh`. A merged or closed CR on a reused branch name reads as no CR in the squash gate — `scripts/squash-check.sh`, `tests/squash-check.test.sh`. |
| AMEND-01..06 | 6 | All Covered | `/anchor:amend` reads `/anchor:commit`'s skill and runs its flow with an amend as the shape, routing on the pre-flight before Step 2 so neither the squash-or-new question nor the relatedness judgment is asked (AMEND-01); `SQUASH=blocked` with staged changes gets one line and an `Amend` question offering the new commit, with no reason given (AMEND-02); the message is drafted from HEAD's message, `git show HEAD`, and the staged diff, and one HEAD's message still covers is kept word for word and named in one manifest line (AMEND-03); `SQUASH_FORCE_PUSH=1` asks the `Force-push` question before `--force-with-lease`, and `commit.sh`'s exit 69 sends a new commit back through review with a redrafted message (AMEND-04); nothing staged is a message-only amend under `SQUASH=allowed` or `ALLOW_MESSAGE_AMEND=1`, stopping when the redraft matches or neither allows it (AMEND-05); the gate, review, and amend are `commit-preflight.sh`, `review-diff.sh`, and `commit.sh --mode amend`, which re-reads `squash-check.sh` and exits 69 on a closed gate (AMEND-06) — `skills/amend/SKILL.md`, `scripts/commit.sh`, `tests/commit.test.sh`, `tests/squash-check.test.sh` |
| PREPARE-01..27 (+02a, 03a, 06a, 10a, 10a1, 13a, 15a; 10b retired) | 34 | 33 Covered, 1 Partial (#179) | **2026-11-29:** a stacked PR this run opened on GitHub is linked into the stack through `stack.sh link`, asking over someone else's PR, naming a missing gh-stack extension, and leaving the PR open on a refusal (PREPARE-27) — `skills/prepare-review/SKILL.md` ("Then, on GitHub with a predecessor, link the stack"), the link itself covered by `tests/stack.test.sh`; **2026-11-19:** an angle-form placeholder is read to the `>)` that closes it, so a token carrying a generic (`Task<int>`, `Map<K, V>`) resolves, escaped brackets included, and `--write` refuses a body still holding a placeholder, naming it (PREPARE-10a1) — `scripts/deep-links.sh` (`placeholders`, `spec_of`), `scripts/prepare-review.sh` (the `--write` guard), `tests/{deep-links,prepare-review}.test.sh`. **2026-11-19:** the description names a cross-project predecessor by its full reference, and states the dependency as a bare `Depends on` reference without narrating whether the forge enforces it; where it doesn't (GitHub, or GitLab refusing the `/blocks` link with 403 / 404) the author is told in the session instead (PREPARE-12, **2026-11-25**) — `skills/prepare-review/SKILL.md` (Step 3 "Ordering dependency", Step 4 "Open the CR and write it"), `guides/forge-cookbook.md`. The base is the open CR's target, else `--onto`, else the open CR the branch is stacked on, else the default branch, and `AHEAD`, `BEHIND`, the rebase, the diff, the deep links, and the create's target use it (PREPARE-24); a stacked branch is confirmed before drafting and its predecessor is the ordering dependency, a failed listing reported as `STACK_LOOKUP_ERROR` (PREPARE-25); an `--onto` origin lacks or the open CR's target disagrees with is `PREPARE_ERROR` (PREPARE-26) — `scripts/prepare-review.sh` (`BASE_BRANCH`, `BASE_SOURCE`, `STACK_CR_*`), `scripts/lib/stack.sh`, `skills/prepare-review/SKILL.md` "A stacked branch", `tests/prepare-review.test.sh`. The description write refuses a CR whose source branch isn't the checkout's, naming that branch, and the skill runs open, expand, and write one at a time with the number from the open's output (PREPARE-23) — `scripts/prepare-review.sh` (`--write`, `cr_branch`), `skills/prepare-review/SKILL.md` Step 4, `tests/prepare-review.test.sh`. The local record's rounds for the branch's commits join the Review status section where it has none for them, and the record's other commits stay out (PREPARE-22) — `scripts/prepare-review.sh` (`CR_REVIEW_STATUS_PATH`), `scripts/lib/review-status.sh` (`review_status_pick`), `tests/prepare-review.test.sh`. A changeset carrying unrelated changes opens its Review guide naming them and groups the guide by concern (PREPARE-21) — `templates/cr-description.md` (Review guide, "Unrelated concerns get a group each"). The Review status section is set aside from the review's baseline and put back by the write itself, on a copy joined with the rounds the CR holds now, so the approved draft is left as approved (PREPARE-20) — `scripts/prepare-review.sh` (`CR_REVIEW_STATUS_PATH`, `--write`), `skills/prepare-review/SKILL.md` Step 4, `tests/prepare-review.test.sh`. `prepare-review`, pushed-branch only, reviews the description in the tool, opens the draft CR with the approved body and never before it (PREPARE-03) — `scripts/prepare-review.sh` (`--open`), `skills/prepare-review/SKILL.md` Step 4, `tests/prepare-review.test.sh`. Review-guide links are authored as `anchor:<path>#<token>` placeholders resolved against the changed hunks, an ambiguous or absent token halts with its candidates rather than guessing, and expansion into forge anchors runs once the CR exists and is all-or-nothing (PREPARE-10, 10a, 10b, 15) — `scripts/deep-links.sh` (`--resolve`, `--check`, `--expand`), `guides/cr-formatting.md`, `templates/cr-description.md`, `tests/deep-links.test.sh`. `--verify` stays as the backstop for a hand-built anchor and rejects a malformed line part as well as a mis-numbered one (PREPARE-15a) — `scripts/deep-links.sh` (`part_re`). A `/anchor:<skill>` mention is read as prose rather than as broken placeholder markup, so a description naming the skill that drafted it passes the check (PREPARE-10a1) — `scripts/deep-links.sh` (`stray_anchors`), `tests/deep-links.test.sh`. A bare placeholder whose token holds a parenthesis, cut at that `)`, is reported `unbracketed` rather than expanded with its tail left as text (PREPARE-10a1) — `scripts/deep-links.sh` (`run_resolution`), `tests/deep-links.test.sh`. The token reaches the matcher through the environment rather than an escape-processing `awk -v` assignment, so one carrying a backslash matches byte for byte instead of reporting as an untouched line (PREPARE-10) — `scripts/deep-links.sh` (`resolve`), `tests/deep-links.test.sh`. The review's baseline is always a readable path, an empty file where no CR holds a description, since the review wrapper takes a pair of paths and an empty value is a usage error it never opens past (PREPARE-13a) — `scripts/prepare-review.sh` (`current_desc_path`), `tests/prepare-review.test.sh`. Reports the branch's pipeline once the description lands (PREPARE-16), and names the source branch that won't be deleted on merge, offering the forge's remediation (PREPARE-17) — `skills/prepare-review/SKILL.md`, `scripts/{prepare-review,deep-links,pipeline-after-push}.sh`, `tests/prepare-review.test.sh`. The CR is labelled from the project's own set and given a milestone where one of its open ones fits, added to whatever it already carries (PREPARE-18) — `skills/prepare-review/SKILL.md` Step 4 ("Label it and set the milestone"), `guides/forge-cookbook.md` "Labels and milestones". An issue the CR resolves is referenced with the forge's closing keyword, so the merge closes it (PREPARE-19) — `templates/cr-description.md` Context. The default branch with a clean tree and nothing ahead reports `NOTHING_TO_REVIEW=1` and exits 65, so a dead end is an event rather than a key a caller can summarize past (PREPARE-02a) — `scripts/prepare-review.sh`, `tests/prepare-review.test.sh`. A dirty tree chains into `/anchor:commit` as `NEEDS_COMMIT` does and re-gathers, stopping in one line only where the dirty paths are another session's or the commit leaves the tree dirty (PREPARE-06a) — `skills/prepare-review/SKILL.md` "Act on `STATE`". The branch-inferred lookup adopts only an open CR, so a reused branch name whose earlier CR merged or closed gets a fresh draft, and the one passed over is reported as `PRIOR_CR_IID`/`PRIOR_CR_STATE`; an explicit `--cr` still resolves whatever was named (PREPARE-03a) — `scripts/prepare-review.sh` (`resolve_cr`), `skills/prepare-review/SKILL.md` "A reused branch name", `tests/prepare-review.test.sh` **Gaps (2026-10-01):** PREPARE-10a1: a prose `anchor:` is matched against claimed placeholders by substring, so it can ship raw (`scripts/deep-links.sh` `stray_anchors`) |
| REVIEW-01..41 (+03a, 38a) | 43 | 41 Covered, 2 Partial (#179) | **2026-11-28:** a self-review round counts untracked files as `git status` does, so a directory whose every file is ignored (a `.claude/` holding only `settings.local.json`) no longer refuses the round (REVIEW-17, #202) — `scripts/review-round.sh` (`start`), `tests/review-round.test.sh`. **2026-11-19:** the `Round` question and the final sign-off open with a clipboard of the review's progress, a checked row per finished round from the ledger, then the round in progress pointed at by a `>` in the margin, a `…` row, and the sign-off ahead, or at sign-off the `>` on the sign-off (REVIEW-18, 24) — `scripts/review-round.sh` (`progress`), `skills/review/SKILL.md` Step 7 items 1 and 5, `tests/review-round.test.sh`. **2026-11-19:** the `Round` question asks only whether this is the last round, every round's commit review showing that round's fixes alone (REVIEW-24), and a self-review ends in a final sign-off, one multi-select question whose picks run in order: a last look at the whole change (a note starts another round from the user's notes, a rejection stops), refreshing the description through `/anchor:prepare-review`, marking ready, requesting reviewers (REVIEW-18) — `skills/review/SKILL.md` (Step 7 items 1 and 5), `skills/commit/SKILL.md`, `guides/forge-cookbook.md`. **2026-11-18:** a round has no whole pass: the `Round` question is asked before the round's commit, and its answer picks what the commit review shows, the round's fixes alone or, after the last round, the whole change from the review's base beside the message (the default when finishing); a self-review's report is what landed, the CR's state, and what is left for the user, with no recap of the rounds (REVIEW-20, 22, 24, 27, 32, 41) — `skills/review/SKILL.md` Step 7, Step 10, `skills/commit/SKILL.md` Step 5, `scripts/review-round.sh` (`seed`, `finish`), `tests/review-round.test.sh`. **2026-11-18:** the first review started on a CR head runs the quality agents beside the read pass without the `Agents` question, saying so with the head and how to stop them; every later review of that head asks, a choice in the invocation wins over both, and a later round stays on the `Round` question (REVIEW-38a, 38) — `scripts/review-round.sh` (`start`'s `ROUND_FIRST_REQUEST`, the heads list in the git common directory), `skills/review/SKILL.md` intro, Step 3, `tests/review-round.test.sh`. **2026-11-16:** a note that asks something (a sentence-ending `?` anywhere in it, outside code) is a question for the agent: every read-back lists it in `questions` and keeps it out of `added`, `tableNotes`, `notes`, `rowNotes`, `general`, and the item decisions; the skill answers each before acting on the rest, the next pass's `(context).md` carries the answers, and a question never posts (REVIEW-40) — `scripts/lib/item-review.sh` (`asks`, `said`, `answer`), `scripts/review-round.sh` (`read`, `seed --answers`), `scripts/batch-edit.sh` (`read`), `skills/review/SKILL.md` "Answer the user's questions", Steps 3, 6, 7, 8, `guides/batch-review.md`, `tests/{review-round,batch-edit}.test.sh`. **2026-11-16:** the Review status comment holds a JSON object a commit to a line, keyed by each commit's sha with its patch-id in the entry; a write moves the CR's rebased commits to their new shas, and a one-line, patch-id keyed section from 2.0.1 or earlier is read and rewritten (REVIEW-31) — `scripts/lib/review-status.sh` (`review_status_rekey`, `review_status_section`, `review_status_block`), `scripts/review-status.sh`, `scripts/prepare-review.sh`, `tests/{review-status,prepare-review}.test.sh`. **2026-11-12:** the quality agents run, and another round or whole pass opens, only on a yes asked in the invocation: an `Agents` question asked once the read pass is open (run them while I read, run them and skip the read, no agents), the `Round` offer, and a `Reopen` question (REVIEW-38, 35) — `skills/review/SKILL.md` intro, Steps 3, 7. A finding is critical (worth halting the deploy) or a small fix (a typo, docs that contradict the code, an inconsistent name), phrased *suggest X so that Y* (REVIEW-28) — `templates/review-qualities.md` Output, `skills/review/SKILL.md` "Judge the candidates", Step 5. A commit only approved at commit, or whose rounds predate the version stamp, stays unreviewed, and the `Agents` question names how many and when (REVIEW-33) — `scripts/review-cr.sh` (`REVIEW_STATUS_COMMITTED*`, `REVIEW_STATUS_UNVERSIONED`), `tests/review-cr.test.sh`. Each round and commit mark carries the anchor version that wrote it (REVIEW-31) — `scripts/lib/review-status.sh` (`review_status_version`), `tests/review-status.test.sh`. Rounds carry a time and the kinds `agent-assisted`, `read-through`, `agents-only`; a self-review round's commit gets a `read-through` round (REVIEW-31, 32) — `scripts/lib/review-status.sh`, `scripts/review-status.sh` (`--kind`), `tests/review-status.test.sh`. On someone else's CR the items pass is the CR as written with each fix parked out of the tree and described in words in a 💡 note on its CR-head line, there is no whole pass, and each pass's table says what its diff is (REVIEW-20, 22) — `scripts/review-round.sh` (`seed`, `parked`, `item_on_head`, `revert`), `tests/review-round.test.sh`. Only line-anchored change requests and questions post; nothing is folded into an agent-written summary, the post refuses an unanchored finding, and the overall comment is the user's, written in the batch (REVIEW-08, 39) — `scripts/review-post.sh`, `tests/review-post.test.sh`, `templates/batch-items.md`. The comments are approved as a batch review, always, and post at once (REVIEW-09, 12) — `scripts/batch-edit.sh` (`comments/`), `skills/review/SKILL.md` Step 8, `tests/batch-edit.test.sh`. A branch with no CR stacked on another open CR is reviewed from that CR's branch, named as `BASE_BRANCH`, and the local record's rows run from that branch, named as `STATUS_BASE_BRANCH` (REVIEW-37) — `scripts/review-cr.sh` (`resolve_branch`), `scripts/review-status.sh` (`record --local`), `scripts/lib/stack.sh` (`anchor_branch_base`), `skills/review/SKILL.md`, `tests/review-cr.test.sh`. A branch that has never had a CR is reviewed as a self-review of its commits ahead of the default branch, their messages read as its description, its rounds kept in a local record in the git common directory and read for the branch's commits alone, and its handoff offering to open the CR (REVIEW-02, 36) — `scripts/review-cr.sh` (`resolve_branch`, `HAS_CR`), `scripts/lib/review-status.sh` (`review_status_local_*`, `review_status_pick`), `scripts/review-status.sh` (`record --local`), `skills/review/SKILL.md` Steps 1, 7, 9, `tests/review-cr.test.sh`. The first round opens the range in revdiff as written, with the CR's open threads listed beside it, while the quality agents examine it; the user's notes there become items marked as theirs, nothing is drafted while it is open, and a pass that closes before the agents finish asks whether to wait or go on with the notes alone (REVIEW-35) — `scripts/review-round.sh` (`seed --pass read`, `--threads`, `stash_pass`, `finish`), `skills/review/SKILL.md` Step 3, `tests/review-round.test.sh`. Each commit's latest round carries its kind, `agent-assisted` or `read-through` (REVIEW-31, 32) — `scripts/lib/review-status.sh` (`review_status_add`, `review_status_rows`), `scripts/review-status.sh` (`--kind`), `skills/review/SKILL.md` Step 9, `tests/review-status.test.sh`. Each item a recorded round dropped is a decision in the Review status data, on the round's newest commit, and a review reads every recorded decision as settled (REVIEW-34) — `scripts/lib/review-status.sh` (`review_status_add`, `review_status_notes`, `review_status_section`), `scripts/review-status.sh` (`--note`), `scripts/review-cr.sh` (`REVIEW_DECISIONS_PATH`), `skills/review/SKILL.md` Steps 3 and 9, `tests/{review-status,review-cr}.test.sh`. The own CR's description keeps a Review status section, one unrendered comment, of each commit's rounds, its reviewers, and its latest result, keyed by sha with the patch-id beside it so a rebase keeps them and an amend starts over (REVIEW-31) — `scripts/lib/review-status.sh`, `tests/review-status.test.sh`; a finished review round gives each commit in its range another round, on someone else's CR only where the section exists and the CR is out of draft (REVIEW-32) — `scripts/review-status.sh` (`record`), `skills/review/SKILL.md` Step 9; a review skips the commits already reviewed (by anyone on your own CR, by you on someone else's) unless asked for the whole CR, and asks when every commit is reviewed, handing off or stopping by default (REVIEW-33) — `scripts/review-cr.sh` (`REVIEW_STATUS_*`), `skills/review/SKILL.md` Step 1, `tests/review-cr.test.sh`. A round on your own CR hands each kept item's reason to the commit review as its note, and the round's message names the fixes (REVIEW-30) — `skills/review/SKILL.md` Step 7. Each round's size is drawn as a bar under the CR's, in the round's table and in the offer of another round (REVIEW-27) — `scripts/review-round.sh` (`seed`, `sizes`), `skills/review/SKILL.md` Step 7, `tests/review-round.test.sh`. One judgment over the examination's candidates, with two severities, a risk score, and no quota (REVIEW-28) — `skills/review/SKILL.md` "Judge the candidates", `templates/review-qualities.md` Output; items the user dropped are remembered as rejected and settled for later rounds (REVIEW-29) — `scripts/review-round.sh` (`finish`, `ROUND_REJECTED`), `tests/review-round.test.sh`; one note per item, naming its other sites (REVIEW-20) — `scripts/review-round.sh` (`seed`). Reviewing a CR in rounds — resolve it by number/URL/branch and read the description before the diff (REVIEW-01..04), and refuse to start without revdiff, since the round is carried by preloaded notes (REVIEW-05) — `skills/review/SKILL.md` Steps 1-2, `scripts/review-cr.sh`, `tests/review-cr.test.sh`. What a review looks for, and the bar a finding clears, is a template the user edits, weighed one agent per listed quality, and an empty result ends the review in one line (REVIEW-15, 16, 23) — `templates/review-qualities.md`, `skills/review/SKILL.md` Step 3. Findings one change resolves are one item with an id, slug, severity, and status; every item's fix that can be written as code is drafted and each recorded as its own patch in a private-index snapshot (REVIEW-19) — `skills/review/SKILL.md` Step 4, `scripts/review-round.sh` (`start`, `record`, `revert`), `tests/review-round.test.sh`. A note per item at each site, anchors checked against the pass's own diff before revdiff opens, and the `(context).md` table beside them, in up to three passes: the range as written (first round), the drafts alone from the CR head, then the CR with the kept fixes from the range's base, a note in a file its pass doesn't change going to the table (REVIEW-20) — `scripts/review-round.sh` (`seed --pass`, `finish`), `skills/review/SKILL.md` Steps 5-7, `tests/review-round.test.sh`. What the user left is read back into keep, change, drop, ask, and new, with edits made inside revdiff kept as theirs (REVIEW-07, 21) — `scripts/review-round.sh` (`read`), `skills/review/SKILL.md` Step 7. Someone else's CR is edited in a worktree at its head, and a kept fix becomes a suggestion when it is one run of lines, a thread otherwise, anchored to the line it maps to in the CR head (REVIEW-22) — `scripts/review-round.sh` (`start --worktree`, `suggest`, `map_line`). A self-review edits the checkout on the CR head, commits each round through `/anchor:commit`, offers another round over that commit with how much each round so far changed, and hands off by marking the CR ready (REVIEW-17, 18, 24) — `skills/review/SKILL.md` Step 7, `scripts/mark-ready.sh`. The round's table, state, and worktree go when it ends (REVIEW-25) — `scripts/review-round.sh` (`finish`). Threads already open on the CR are reported before a pass, routing the author to `/anchor:resolve-feedback` and checking someone else's against the head (REVIEW-26) — `scripts/review-cr.sh` (`OPEN_THREADS`, `OPEN_FEEDBACK_PATH`), `skills/review/SKILL.md` Step 1, `tests/review-cr.test.sh`. Rounds are numbered in a session ledger recording each one's items, the user's notes and their size, and the lines it changed as a percent of the CR, shown as a trend with each later round (REVIEW-27) — `scripts/review-round.sh` (`--ledger`, `finish`, `trend`), `tests/review-round.test.sh`. The post places each finding at the narrowest anchor, gates on the exact text, and refuses a head that moved (REVIEW-08..14) — `scripts/review-post.sh`, `tests/review-post.test.sh` **Gaps (2026-10-01):** REVIEW-12: GitLab posts one thread at a time where a draft-notes batch may exist (unverified, needs decision); REVIEW-06 (2026-10-29): the skill has no `incomplete` branch, unreachable while no tool reports `incomplete` **2026-11-09:** a self-review round refuses a checkout with untracked files, which the snapshot would otherwise show as drafts (REVIEW-17) — `scripts/review-round.sh` (`start`), `tests/review-round.test.sh`. A round offered after the previous one's commit runs from the head that round reviewed, without the every-commit-reviewed question (REVIEW-24, 33) — `scripts/review-round.sh` (`start --next-round`, `finish` ledger `head`), `skills/review/SKILL.md` Step 3 "A later round you offered", Step 7, `tests/review-round.test.sh`. The first round's read pass draws the CR alone and its items and whole passes draw the drafts over it (REVIEW-27) — `scripts/review-round.sh` (`seed`), `tests/review-round.test.sh`. |
| FEEDBACK-01..09 | 9 | 7 Covered, 2 Partial (#179) | Fetch, triage, act on threads, watch the fix commit's pipeline into the summary (FEEDBACK-09) — `skills/resolve-feedback/SKILL.md`, `scripts/pipeline-after-push.sh` **Gaps (2026-10-01):** FEEDBACK-01: no pagination, bots unfiltered, unthreaded comments always read as unresolved; FEEDBACK-07: no reply route for unthreaded feedback **2026-11-09:** a branch lookup counts only an open CR, and names a merged or closed one it passes over (FEEDBACK-02) — `skills/resolve-feedback/SKILL.md` "Target repo and CR", `tests/resolve-feedback.test.sh`. **2026-11-19:** each thread's *Where* in the triage and reply tables links to the thread on the forge, rendered as a terminal hyperlink (FEEDBACK-04) — `skills/resolve-feedback/SKILL.md` Steps 1, 2, 3c, `guides/forge-cookbook.md` "List unresolved review threads". |
| READY-01..05 | 5 | All Covered | `/anchor:ready` reads the named or the branch's open CR with `mark-ready.sh --check`, stops on one that isn't open (exit 65), and asks before marking a CR whose checkout is dirty or off its head (READY-01, 02); the flag comes off through `mark-ready.sh`, which reads it fresh, backs the CR up, and announces `cr.ready`, an already-ready CR reporting `ALREADY_READY=1` (READY-03); reviewers only when named, the head's pipeline read once, and the next step named (READY-04, 05) — `skills/ready/SKILL.md`, `scripts/mark-ready.sh`, `tests/mark-ready.test.sh` |
| REBASE-01..08 | 8 | All Covered | `rebase.sh` resolves the base in `prepare-review`'s order and fast-forwards the local default branch first, leaving a diverged one alone (`DEFAULT_FF`) (REBASE-01); `--check` lists the stack under the branch (`STACK_CHAIN`) and `--cascade` rebases it bottom-up, each branch above replaying its own commits from where it left the one below, a branch below taking origin's newer commits first and refusing one with commits origin lacks (REBASE-02); uncommitted changes, a foreign rebase, `PUSH_STATE=behind`/`diverged`, and a failed listing stop before any rewrite, and a branch on its base is `REBASE_STATUS=up-to-date` (REBASE-03); a conflict exits 75, `--continue` stages and refuses markers, `--abort` restores every branch the plan moved (REBASE-04); only a branch origin held as it stood is force-pushed, leased on that sha, the rest reported `not-pushed-*`, and one under a ready CR exits 66 with `CONFIRM_READY` until `--allow-ready` (REBASE-05); every git step runs in the script (REBASE-06); a push reports its pipeline (REBASE-07); a branch under someone else's CR exits 66 with `CONFIRM_OTHERS` until `--allow-others`, and its push prints `NOTIFY` for the skill's copy-ready message to the owner (REBASE-08). `anchor_open_crs` carries each CR's draft flag and author. `prepare-review` chains into it when behind (PREPARE-04) — `skills/rebase/SKILL.md`, `scripts/rebase.sh`, `skills/prepare-review/SKILL.md`, `tests/rebase.test.sh` |
| STACK-01..08 | 8 | All Covered | `scripts/stack.sh` `show` lists the open CRs once (GitHub's `gh pr list` carries checks, review decision, and merge state; GitLab's per-MR record and approvals fill in what its listing lacks, for the MRs shown alone), parents each CR under the open CR whose branch it targets, keeps the stacks holding the viewer's CRs or the current branch (`--all`: every stack), and renders the tree with each CR's draft flag, failing or running checks, requested changes, conflicts, and "mergeable now" on a bottom CR that can land (STACK-01). A CR targeting the default branch whose head `anchor_stack_pick` (now taking a tip other than HEAD, `scripts/lib/stack.sh`) finds on another shown CR's branch is drawn under it as `stacked-on:<branch>`, and one targeting a branch no open CR holds is `base-not-open` (STACK-02). `new` refuses an invalid or taken name, switches to the branch at HEAD, and reports the base's CR and whether it was pushed (STACK-03). `retarget` resolves `--onto` from a CR number, reference, URL, or branch, refuses a CR not open, a branch origin lacks, its own branch, and a base whose target chain reaches this branch, exits 66 with `CONFIRM_OTHERS` before moving someone else's CR, and reports `PREVIOUS_TARGET` for the skill's restore offer; the skill then continues with `/anchor:rebase`, whose target-mismatch error now names `/anchor:stack on` (STACK-04, STACK-06). `skills/stack/SKILL.md` Review walks `STACK_ORDER` bottom up through `/anchor:review`, asking between CRs (STACK-05) — `tests/stack.test.sh` (both forges: the tree, `--all`, both flags, `new`, every `--onto` form, the refusals, someone else's CR, an auth failure). On GitHub, `show` reports whether GitHub holds a one-line stack as one of its stacks (`NATIVE_STACK`, read from each PR's GraphQL `stack`) and whether the gh-stack extension is installed (STACK-07); `link` links it through `gh stack link`, bottom to top, refusing a fork, a mis-targeted CR, a host without stacks, a missing extension, and GitLab, and asking before taking in someone else's PR (STACK-08) — `tests/stack.test.sh`. |
| MERGE-01..23 | 23 | 22 Covered, 1 Partial (#179) | **2026-12-03:** a CR in a stack is landed with the stack: one gate row per CR, the CRs up to the lowest one a gate holds offered as one confirmation beside the bottom CR alone (MERGE-20); offered only where every branch sits on the head below it, each merge applies cleanly onto the ones before (simulated with `git merge-tree`), and no branch would need a rewrite between merges, else the reason and the bottom CR alone (MERGE-21); GitHub with gh-stack lands through `gh stack merge`, linking first and checking every head before it (MERGE-22); a sequential land retargets the CR above before the merge below, re-reads each CR's gates, and puts the target back on a refusal (MERGE-23) — `scripts/merge-stack.sh`, `scripts/merge-gates.sh` (`--stack-member`), `scripts/stack.sh` (`NATIVE_STACK_NUMBER`), `skills/merge/SKILL.md` Step 0, `tests/{merge-stack,merge-gates,stack}.test.sh`. An own CR's commits nobody has looked at (no review round, not approved at commit) ask before the merge, offering `/anchor:review`, the rest of the gates are still read, and a CR every commit of which was looked at says how many were approved only at commit and how many were last reviewed by a read-through (MERGE-19) — `scripts/merge-gates.sh` (`GATE_REVIEWS`, `GATE_REVIEWS_DETAIL`, `UNREVIEWED`), `skills/merge/SKILL.md` Step 1, `tests/merge-gates.test.sh`. Gate checks (ready/mergeable/pipeline/approvals/threads), method choice, merge + cleanup — `skills/merge/SKILL.md`, `guides/forge-cookbook.md`. The CR, the checkout, every gate, and the resolved method come from one call, stopping at the first blocking gate; the merge (guarded on the head SHA), its read-back, `cr.merged`, and the local cleanup from another (MERGE-13, 18) — `scripts/{merge-gates,merge}.sh`, `tests/{merge-gates,merge}.test.sh`. The draft, open-thread, and merge confirmations are `AskUserQuestion` prompts (MERGE-04, 10, 12). The draft gate clears the flag through `scripts/mark-ready.sh` rather than the CLI directly, so the transition is announced once wherever it is reached (EVENTS-12). The target branch's pipeline is watched on the landed SHA once the cleanup is done and reported through the shared template (MERGE-16) — `skills/merge/SKILL.md` Step 5, `scripts/pipeline-after-push.sh`, `guides/configuring.md` "Watching the pipeline a commit triggers". The gates report as one table and the method reaches the user as the confirmation prompt rather than prose ahead of it (MERGE-17) — `skills/merge/SKILL.md` Steps 1/2/6, `guides/execute-quietly.md` **Gaps (2026-10-01):** MERGE-10: GitLab bot threads count as human (`scripts/merge-gates.sh`) |
| RELEASE-01..20 (+03a, 03b, 03c, 04a, 06a) | 25 | 21 Covered, 4 Partial (#179) | **2026-12-08:** The recon fetches the upstream before reading the range and reports `RELEASE_BEHIND` / `RELEASE_FETCH`; a clean default branch that is behind is fast-forwarded and re-read before `RELEASE_COMMITS=0` can end the run, and an unclean pull is asked about (RELEASE-06a) — `scripts/release-recon.sh`, `tests/release-recon.test.sh`, `skills/release/SKILL.md` "Catch up with the remote first". **2026-12-01:** A versioned Codex manifest takes precedence over package manifests and defers to a versioned descriptor. A Codex manifest without either source of version information leaves release discovery to the next candidate (RELEASE-16). See `scripts/release-recon.sh` and `tests/release-recon.test.sh`. Both publish paths run through one script, which takes the notes by file and has no pass-through for `--generate-notes`; the dispatch confirmation is its own question after the notes land, and a denied publish stops rather than handing the user the raw command (RELEASE-20) — `scripts/release-publish.sh`, `tests/release-publish.test.sh`, `skills/release/SKILL.md` Step 5. Release-model detection, version recommendation, notes + review, per-model publish — `skills/release/SKILL.md`, `scripts/release-recon.sh`, `guides/release-models.md`, `guides/forge-cookbook.md`. A release workflow triggered only by `workflow_dispatch` reads as CI-owning the bump, gated on a second signal so the manual-run hatch that most workflows carry cannot name a docs deploy as the release workflow, and a `release`/tag trigger alongside it keeps its own model (RELEASE-03a) — `scripts/release-recon.sh` (`workflow_trigger`, `dispatch_publishes`, `detect_ci_model`), `tests/release-recon.test.sh`. The workflow's declared inputs and the one carrying the level are reported so the dispatch passes it by the workflow's own name (RELEASE-03b) — `scripts/release-recon.sh` (`dispatch_inputs`, `bump_input_of`, `RELEASE_DISPATCH_INPUTS`, `RELEASE_DISPATCH_BUMP_INPUT`). A repo that documents its publish path outranks the inference, and one that documents nothing behaves as before (RELEASE-03c) — `scripts/release-recon.sh` (`RELEASE_PUBLISH_DOCS`), `skills/release/SKILL.md` "The repo outranks the inference", `guides/release-models.md`. On that model the notes are committed into the accruing changelog section before the dispatch, so they are reviewed in the commit rather than as a release body, and the dispatch keeps its own confirmation (RELEASE-04a) — `skills/release/SKILL.md` Step 5, `scripts/release-recon.sh` (`RELEASE_NOTES_BASELINE`) **Gaps (2026-10-01):** RELEASE-03c: the publish statement is read only from `AGENTS.md` / `CONTRIBUTING.md` (needs decision); RELEASE-04a: no instruction when `## Unreleased` is absent; RELEASE-16: a shipyard regen is not detected (`find_regen_cmd`); RELEASE-19: merge Step 5 conditions on a `RELEASE_MODEL` no merge helper emits |
| ISSUES-01..15 | 15 | 14 Covered, 1 Partial (#179) | A batch planning a release carries the milestones it creates or edits as items beside the issues, published first, and a stored due date is read back against the approved one (ISSUES-13, 14) — `templates/batch-items.md` "Milestone", `skills/issue/SKILL.md` "Several issues at once", `guides/forge-cookbook.md` "Milestone create and edit". Author one issue — gather intent, guard duplicates, draft, file (`skills/issue/SKILL.md`). Filing also triages: labels come from the project's own set and a milestone from its open ones, ambiguity goes to the author, an existing issue is only added to, and both ride the body's approval (ISSUES-07..11) — `skills/issue/SKILL.md` Step 5 and Step 6 ("Write it"), `guides/forge-cookbook.md` "Labels and milestones". The approval leads with a link to where the write lands, so the user reads the target before the draft (ISSUES-12) — `skills/issue/SKILL.md` Step 6. The draft opens in a review tool before anything is asked about writing it, `edit` on a create and `diff` on an update, with the labels and milestone as review details, and a chat question is reached only from the fallback (ISSUES-15); acceptance criteria are asked for, never derived, and proposed ones are named as proposals (ISSUES-02) — `skills/issue/SKILL.md` Steps 2 and 6, `tests/approval-gate.test.sh` **Gaps (2026-10-01):** ISSUES-09: GitLab group milestones are not listed |
| BACKLOG-01..12 | 12 | All Covered | Survey what is filed against what is in flight — scope from the query, one script call for the facts, recommend one next step, write nothing (`skills/backlog/SKILL.md`, `scripts/backlog.sh`, `tests/backlog.test.sh`). Each issue is tied to the open CRs and branches carrying it by closing reference, reference keyword, title `#N`, or branch name, and to a merged CR only by a closing reference, so a CR that merely mentioned the issue does not mark it done (BACKLOG-07). Stage ranks before due date, and a CR needing the user's action ranks first (BACKLOG-03). Each CR's draft flag and its `/anchor:review` rounds, read from the Review status section of its description against its head commit, decide whether it waits on a review, on marking ready, or on someone else (BACKLOG-08). The next step is the script's too (`NEXT=`), as are the stale signals (landed, duplicate title, overdue, idle, quiet branch); an ask the repo already satisfies is the skill's to find and cite (BACKLOG-09); the edits go to `/anchor:issue` as one batch (BACKLOG-10). Each issue's description comes back from the same issue list call in a `DETAILS=` file, bounded to the top 20 ranked (`--details`) and 1500 characters each, so the table carries a summary of each ask and the recommended issue is summarized rather than offered for viewing (BACKLOG-11, BACKLOG-05); the skill reports findings only, never a stale check or search that came up empty (BACKLOG-12). GitHub carries no per-issue due date, so the milestone's stands in, and a GitLab issue without one takes its milestone's (BACKLOG-04) — `guides/forge-cookbook.md` "Issue list" |
| CI-01..16 | 16 | 14 Covered, 2 Partial (#179) | Status/watch/job modes, commit-scoped resolution, per-workflow fold and the single-run opt-out; run/job breakdown tabulated with per-state emoji (CI-10..12) and watched once per commit after a push (CI-13..14) — `skills/pipeline/SKILL.md`, `skills/merge/SKILL.md` (CI-09), `templates/pipeline-report.md`, `scripts/{pipeline-status,pipeline-after-push}.sh`, `tests/pipeline-{status,after-push}.test.sh`. A newer watch on the same work stops the older one and says so (CI-15) — `guides/watching-a-pipeline.md`, linked from every skill that watches; an abbreviated `--sha` is resolved to the full commit, and one naming no commit fails naming it (CI-16) — `scripts/pipeline-status.sh`, `tests/pipeline-status.test.sh` **Gaps (2026-10-01):** CI-03: no command for watching the pushed tip; CI-10: GitLab reports only the newest pipeline per sha (needs decision); a run whose jobs can't be read reports the forge unreachable (2026-11-09, `scripts/pipeline-status.sh` `jobs_github`/`jobs_gitlab`/`emit`, `tests/pipeline-status.test.sh`) |
| DIFF-01..51 (+13a, 20a, 25a, 25b, 25c; 10, 18, 46 retired) | 53 | 50 Covered, 3 Partial (#179) | **2026-12-01:** Both modes distinguish a host launch denied in the Codex sandbox (`sandboxed`), another host launch failure (`no-pane`), and a tool that ran and exited 125 (DIFF-27). See `scripts/lib/review-host.sh`, `scripts/review/modes/{diff,edit}.sh`, `tests/review-{diff,edit,host}.test.sh`, and the single and batch launch instructions in `guides/{running-a-review,batch-review}.md`. **2026-11-19:** a review of items (a batch, a round's items pass) confirms in its pane however it closed, a "Confirm" box counting accept / edit / skip / new by the item script's own `tally` (a dry `read`), `Z`/Enter confirming with the answers, `Q` stopping, and Esc reopening the review on the answers given, preloaded from a live copy of the notes (DIFF-51) — `scripts/review/verdict-ask.sh` (`tally_rows`), `scripts/review/modes/diff.sh` (`review_preload`, the pane's choice outranking a note's for items), `scripts/review/tools/revdiff.sh` (`diff_tool_command`), `scripts/{batch-edit,review-round}.sh` (`tally`, `notes.tally`), `tests/{review-diff,batch-edit,review-round}.test.sh`. The Review box is rewritten as three sections of keys (prev / next; `a` and `A`; `q`, `ZZ`, `ZQ`, the choices read from the `ZZ` and `ZQ` rows) and a dismiss line, saying what to do in the step and nothing about what follows; a round's read pass carries its own box, kept by `--own-context` where the tool's header used to replace it; a batch and an items pass share one box with no table (DIFF-40, DIFF-42) — `scripts/lib/verdict.sh` (`anchor_review_box`, `anchor_items_box`, `anchor_verdict_lines`), `scripts/lib/callout.sh` (`anchor_box_key`, key rows kept as written), `scripts/lib/hints.sh`, `scripts/review-diff.sh` (`--own-context`), `scripts/review/tools/revdiff.sh` (`revdiff_context_path`), `skills/review/SKILL.md`. DIFF-46 is retired (2026-11-19): the relaunch-in-editor choice is gone. **2026-11-18:** `--local --from <rev>` shows the change since an ancestor of HEAD, the commits on top of it with the named paths, while staging and `REVIEW_INDEX` cover only the named paths; it refuses a non-ancestor, `--staged-path`, `--reply`, and any other mode (DIFF-50) — `scripts/review-diff.sh`, `scripts/lib/change-notes.sh`, `tests/review-diff.test.sh`. **2026-11-16:** the iTerm2 pane runs the review once, claiming it on the first run, so a split of the pane (Cmd+D), which iTerm2 gives the same command, opens the user's login shell rather than a second review writing the first one's result (DIFF-25) — `scripts/review/hosts/iterm2.sh` (`iterm2_pane_command`), `tests/review-host.test.sh`. **2026-11-16:** the header's repo is named as `origin` names it, else for the main checkout, so a linked worktree's directory never stands in for the repo (DIFF-40), and the `edit` buffer name takes the same name — `scripts/lib/forge-url.sh` (`anchor_repo_name`), `scripts/review-diff.sh`, `scripts/review/tools/revdiff.sh` (`diff_tool_before`), `scripts/review/modes/edit.sh` (`editor_buffer_name`), `tests/review-diff.test.sh`. A revdiff review closed with nothing of the reviewer's asks for the verdict in its own pane, a centered Approve / Reject / Go back box whose answer reads as the Review box line it names, Go back reopening the review in that pane, `Z` bound to quit so `ZZ` and `ZQ` approve and reject through it, focus starting on Approve so Enter answers as `Z` does, with other typeahead discarded, a click on a button choosing it on release, and the box drawn on the alternate screen, the box drawn in revdiff's resolved theme, and Esc going back into the review (DIFF-49): `scripts/lib/review-host.sh` (`anchor_host_after`, `anchor_host_launch_script`), `scripts/review/verdict-ask.sh`, `scripts/review/tools/revdiff.sh` (`diff_tool_untouched`, `diff_tool_palette`, `revdiff_review_keys`), `scripts/lib/verdict.sh` (the box's `ZZ` / `ZQ` hint), `guides/configuring.md`, `scripts/review/modes/diff.sh` (the after-command, the pane's choice), `tests/review-diff.test.sh`, `tests/review-host.test.sh`. revdiff runs with stop-at-annotations; a missing revdiff is refused as `no-verdict` `absent` naming the install, and one older than 1.14.0 or with no readable version as `no-verdict` `unusable` naming the upgrade, by the launch, and reported unavailable with `REVIEW_UNUSABLE` carrying the same reason by the probe, asked of the same adapter hook; the consuming skill stops on either rather than taking the fallback ladder (DIFF-48) — `scripts/review/tools/revdiff.sh` (`diff_tool_unusable`, `revdiff_min_version`, `diff_tool_command`), `scripts/review/modes/diff.sh` (the `absent` and `unusable` gates), `scripts/review-diff.sh` (`tool_unusable`, `mode_available`), `guides/running-a-review.md` (the `REVIEW_UNUSABLE` and `absent`/`unusable` rows), `guides/review-fallback.md`, `tests/review-diff.test.sh`, `tests/review-edit.test.sh`. An edit made with revdiff's `e` in a `--files` review is written over the draft and returned as `editedFields`, an Accept of it coming back as `changes-requested` (DIFF-45) — `scripts/review/tools/revdiff.sh` (`diff_tool_edited`), `tests/review-diff.test.sh`. An `edit` review in Helix or Vim binds `ZZ` (approve), `ZQ` (exit 1, reject, as `:cq`), and `ZD` (save, exit 3, into `diff`), Helix through a workspace `.helix/config.toml` merged over the user's own and Vim through buffer-local maps; a buffer saved empty is `rejected` and an unsaved quit `undecided` (DIFF-44, DIFF-14, DIFF-39) — `scripts/review/modes/edit.sh` (`editor_open_args`, `editor_chords`, `editor_context`, `emit_review`), `tests/review-edit.test.sh`. A revdiff review's context file, and a batch's or round's table, carries a Review box: a note on the `approve` line is `approved`, on the `reject` line `rejected`, notes elsewhere `changes-requested`, a lone note saying only a verdict word (`lgtm`, `stop`, …) anywhere but on a preloaded note chooses as the line would (in a batch or round, only on the shared table off its rows, items' answers not counting against it), and no note of the reviewer's (a preloaded note returned as seeded is none) or both choices `no-verdict` `undecided`; the choosing note stays out of `REVIEW_RETURNED`, and `Q` is unbound for the review from the bindings `--dump-keys` reports (DIFF-42) — `scripts/lib/verdict.sh`, `scripts/review/tools/revdiff.sh` (`revdiff_review_keys`, `diff_tool_comments`, `diff_tool_shared_note`, `diff_tool_verdict`), `scripts/review/modes/diff.sh` (the preloaded filter, the lone verdict word, `undecided`), `scripts/{batch-edit,review-round}.sh`, `tests/review-diff.test.sh`. A `--files` review runs in a scratch repo with the left side committed and the right side over it, named for the object's reference where `--name` passes one (`CR_REFERENCE` from `scripts/prepare-review.sh`, the issue and release launch blocks), so it carries the context file, keys, and Review box, and the repo is removed when it closes (DIFF-43) — `scripts/review/tools/revdiff.sh` (`revdiff_files_scratch`, `diff_tool_cleanup`), `tests/review-diff.test.sh`, `tests/review-edit.test.sh`. The agent's notes on its own changes preload where the tool shows notes and are left out where it can't, the probe saying which (`REVIEW_PRELOADS`), with the context file kept and a note returned as seeded or deleted read as read (DIFF-41) — `scripts/review-diff.sh` (`--notes`, `tool_preloads`), `scripts/review/modes/diff.sh` (`diff_tool_file`, the seeded filter), `scripts/review/tools/revdiff.sh` (`revdiff_context_path`), `tests/review-diff.test.sh`. An `edit` review quit with status 3 reopens in `diff` mode on the draft as saved, returning that mode's verdict with any earlier edit in `editedFields`, and the buffer names revdiff as where the switch goes (DIFF-39) — `scripts/review/modes/edit.sh` (`editor_annotate`, `editor_viewer`), `tests/review-edit.test.sh`. A `diff` review's `(context).md` puts the repo, base, and size under the title, then one solid Review box set off by blank lines (the keys the viewer maps, read from `revdiff --dump-keys`, how to finish with a single `approve` or `reject` note, the choices, and how to hide the hints, which with `anchor.hints` false leaves only the choices), and the commit and body below it, the same box in a review round's and a batch's table, and a note left on the file comes back with its line and the text it sat on (DIFF-40) — `scripts/lib/hints.sh` (`anchor_revdiff_hints`), `scripts/lib/verdict.sh` (`anchor_review_box`), `scripts/review/tools/revdiff.sh` (`diff_tool_before`, `diff_tool_comments`), `scripts/{batch-edit,review-round}.sh`, `scripts/lib/callout.sh` (`anchor_box`, its title and hanging indent), `scripts/lib/verdict.sh`, `tests/{review-diff,batch-edit,review-round}.test.sh`. A review's size is drawn as bars, and a reply review stacks each pass on one scale, newest first, down to the change the first review saw, the earlier passes carried from one review state to the next (DIFF-38) — `scripts/lib/size-stack.sh` (the width set by the largest pass, `tests/size-stack.test.sh`), `scripts/review-diff.sh` (`sizes.tsv`, `review_state_save` `earlier`), `scripts/review/tools/revdiff.sh` (`diff_tool_before`), `tests/review-reply.test.sh`. Tool-agnostic review contract — dispatcher `scripts/review-diff.sh` + adapters `scripts/review/modes/{edit,diff}.sh` + `scripts/review/tools/`; consumers read the normalized verdict, and treat an unparseable or absent one as no-verdict (DIFF-12) — `skills/{commit,prepare-review,issue,release,review}/SKILL.md` verdict sections. `edit` mode edits the artifact rather than commenting on it, reads the save as the verdict — a buffer left unsaved or saved empty aborts, and a save read from the buffer rather than from how the editor left survives the terminal going away afterwards — refuses a review with no artifact, and discounts a no-op `GIT_EDITOR` — continuing past git's own chain to git's compiled default where a terminal can be hosted and a blocking editor on `PATH` where none can, read independent of the ambient terminal and of the no-op values already discounted, so an agent harness holding no configured editor resolves the one a plain `git commit` would open and renders it in the pane anchor labels rather than a window behind the terminal (DIFF-13..16) — `scripts/review/modes/edit.sh` (`emit_review`), `scripts/lib/review-editor.sh` (`anchor_editor_resolve`, `anchor_editor_usable`); the buffer takes the artifact's own extension, so a markdown draft opens with the editor's markdown mode and preview available rather than as plain text (DIFF-13) — `scripts/review/modes/edit.sh` (`editor_buffer_ext`), `tests/review-edit.test.sh`; an approved edit that changed the text is written over the artifact file the caller named and no other, an approval given in `diff` after a switch included, every other outcome leaving that file as drafted and a failed write returning `no-verdict` `write-failed` (DIFF-13) — `scripts/review/modes/edit.sh` (`editor_write_back`, `editor_annotate`), `tests/review-edit.test.sh`; the buffer is named for the reference the caller passes (`--name`), else `<repo>@<branch>.<artifact>`, in a directory of its own, helix starts in that directory so its status line shows the name, and the `opened by` / `next` rows lead the details below the scissors (DIFF-13a, DIFF-34) — `scripts/review/modes/edit.sh` (`editor_buffer_name`, `editor_open_args`), `scripts/lib/tmpfile.sh` (`anchor_tmpdir`), `tests/review-edit.test.sh`; an editor that saved nothing is named rather than numbered — `unsaved`, `pane-closed`, `no-pane`, `no-host` on `raw.exitCode`, the first two carrying the remedy and treated as re-openable rather than as a rung of the ladder; and where the editor is one anchor knows that returned without its wait flag, the report names that editor and that flag rather than reporting a reviewer who declined to save (DIFF-14) — `scripts/review/modes/edit.sh` (`emit_review`'s cause map, `editor_rc_no_host`), `scripts/lib/editor-flags.sh` (`anchor_editor_wait_flag`, `anchor_editor_blocking`), `scripts/lib/review-host.sh` (`anchor_host_rc_no_result`, `anchor_host_rc_no_pane`), `guides/review-fallback.md` ("Don't retry into the same wall"), `tests/review-edit.test.sh`; the one skill whose subject is always a changeset catches that refusal at the probe rather than launching into it — `skills/review/SKILL.md` Step 3; `--probe` reports the resolved mode and the tool that would run it without launching, plus whether an editor review would reach an editor at all (DIFF-17) — `scripts/review-diff.sh` (`resolve_tool`), `scripts/lib/review-editor.sh` (`anchor_editor_host`, `anchor_editor_available`), `tests/review-edit.test.sh`; availability takes the program and the host together in `diff` as in `edit`, so an installed viewer with no terminal to render it in reports unavailable rather than sending the caller to launch into `no-host` — `scripts/review-diff.sh` (`mode_available`), `tests/review-edit.test.sh`. Resolution runs on two axes: a configured mode is kept so its own report names the missing piece, a subject-picked one gives way only to a mode openable in full — program and host together, so with nowhere to open either the subject's mode is kept and its report names the editor rather than trading it for a viewer — and on the tool axis nothing substitutes, so `diff` reports revdiff whether or not it is installed (DIFF-11) — `scripts/review-diff.sh` (`usable_mode`, `diff_mode_openable`, `resolved_mode_source`), `tests/review-{diff,edit}.test.sh`. DIFF-18 is retired (2026-11-09): every `diff` review runs revdiff. Sorting the edits a reviewer makes with revdiff's `e` into fixes to keep and questions to answer-and-remove is the model's, and the removal is verified before the re-review (UX-08) — `guides/reviewer-edits.md`, the `changes-requested` bullets of all five review-consuming skills. An ungraded review takes a fallback ladder rather than a "you saw it, approve?" question — the draft's path, the editor rung where DIFF-17 says it is reachable, and a chat read of the artifact or a file-by-file changeset walk as the floor (DIFF-20) — `guides/review-fallback.md`, the fallback sections of all five review-consuming skills. A git-range review takes caller-supplied header overrides, which is what keeps another author's CR from being labelled with the reviewer's own last commit (DIFF-19) — `scripts/review-diff.sh` (git-range `--title` / `--detail`), `tests/review-cr.test.sh`. An empty resolved range reports `no-verdict` with `raw.exitCode` `empty-range` and launches nothing, since a viewer quit on an empty diff is indistinguishable from an approved review (DIFF-21) — `scripts/review-diff.sh` (empty-range gate), `tests/review-diff.test.sh`. `--local` stages the caller's named paths so a new file reaches the diff, and stops on a path with nothing to stage, rather than sweeping in a co-resident session's work (DIFF-22) — `scripts/review-diff.sh` (`--path`), `scripts/lib/stage-paths.sh` (`anchor_stage_paths`), `tests/review-diff.test.sh`. A `--staged-path` review shows the index against HEAD, revdiff running with `--staged` (DIFF-33) — `scripts/review-diff.sh` (`diff_staged`), `scripts/review/tools/revdiff.sh`, `scripts/review/modes/edit.sh`, `tests/review-diff.test.sh`. A re-opened review compares against the draft the reviewer graded rather than the artifact the forge holds, so the second pass shows what the feedback changed (DIFF-23) — the `changes-requested` bullets of `skills/{prepare-review,issue,release}/SKILL.md`. The tool probe runs under the same `--skill` the launch uses, and the consumer names the tool it opens, so a review waiting in a window behind the terminal is not read as a step that never ran (DIFF-24) — the probe blocks of `skills/{prepare-review,issue,release}/SKILL.md`, which name the tool on a defaulted choice as well as a substituted one now that the probe reports which it was. **Partial**: `skills/commit/SKILL.md` does not probe at all, so the tool it opens goes unnamed. A review needing a terminal opens where the calling session can put one — a tmux popup, a zellij floating pane opened beside the calling pane and raised on that pane's own tab, an iTerm2 split of that session, a floating overlay on the calling agterm session, addressed by `AGTERM_SESSION_ID` over a live control socket — and the borrowed screen is returned when it closes, so the review cannot rest behind the window the user is watching; one dispatcher answers both the probe and the launch, so they cannot disagree (DIFF-25) — `scripts/lib/review-host.sh` (`anchor_host_available`, `anchor_host_run`), `scripts/lib/review-editor.sh` (`anchor_editor_host`), `tests/review-edit.test.sh`. That host is resolved from one ranked set independent of the mode, so `edit` and `diff` reach equally far; a host serving one mode alone says so rather than getting a selector of its own — the `gui` window answers only `edit` — and the set holds no host the harness could never select, a plugin's scripts being invoked with no controlling terminal (DIFF-25a) — `scripts/lib/review-host.sh` (`anchor_review_hosts`, `anchor_review_host_select`), `scripts/review/hosts/{tmux,zellij,gui,iterm2,agterm}.sh` (the `gui` window's own availability reading `scripts/lib/editor-flags.sh`), `tests/review-edit.test.sh`, `tests/review-host.test.sh`. A program the user names in `ANCHOR_HOST_RUNNER` takes the place of the shipped set in both modes, and the no-host report in each mode links to the guide section documenting the hosts and it (DIFF-25b) — `scripts/lib/review-host.sh` (`anchor_review_host_select`, `anchor_host_run`, `anchor_review_hosts_doc`), `scripts/review/modes/edit.sh` (`editor_launch`), `scripts/review/modes/diff.sh` (the `no-host` gate), `guides/configuring.md` "Supported hosts", `tests/review-edit.test.sh`. The agterm overlay opens on the calling session without selecting it, marks that session's sidebar row `blocked` from the caller's pane while the review is open, and clears the mark itself when it closes, a refused write leaving the review to run (DIFF-25c) — `scripts/review/hosts/agterm.sh` (`agterm_status`, `review_host_run`), `tests/review-host.test.sh`. The zellij pane opens beside the calling pane and raises the floating panes on that pane's own tab without selecting it, with no waiting mark since zellij offers none (DIFF-25c) — `scripts/review/hosts/zellij.sh` (`zellij_pane_show`, `review_host_run`), `tests/review-host.test.sh`. The split carries the directory and the environment the command was resolved against, since a split is not run through a login shell and starts on the terminal's own: a second lookup over there fails on a tool that is installed, and refs resolved against the repo under review draw a different repo's diff from wherever the pane stands (DIFF-26) — `scripts/lib/review-host.sh` (`anchor_host_launch_script`), `tests/review-host.test.sh`. The diff viewer is driven directly rather than through the revdiff plugin's launcher, and an absent viewer, unhostable session, or pane closed before it reported reports `no-verdict` with `raw.exitCode` `absent`, `no-host`, `no-pane`, or `pane-closed` (DIFF-27, DIFF-14) — `scripts/review/modes/diff.sh` (`emit_review`), `scripts/review/tools/revdiff.sh`, `tests/review-diff.test.sh`. An open review is waited on for as long as the reviewer takes, ended early only by the host closing without a result, and never by elapsed time; the result is read once more after the host is seen gone, since quitting the tool writes the status and closes the pane in the same breath and the liveness probe answers for a moment already past (DIFF-28) — `scripts/lib/review-host.sh` (`anchor_host_await`, `anchor_host_read_rc`, `anchor_host_probe_seconds`), `scripts/review/hosts/iterm2.sh` (`iterm2_pane_alive`), `tests/review-host.test.sh`. The split carries the calling session's rendered tab label behind a 👀, attempted rather than required, so the tab the user navigates by keeps its label while the focused review pane holds it and says a review is waiting there (DIFF-29) — `scripts/review/hosts/iterm2.sh` (`review_host_run`'s launch AppleScript). The pane is selected once it is open, since a scripted split is created without being selected and leaves the reviewer typing into the session that is waiting on them (DIFF-30) — `scripts/review/hosts/iterm2.sh` (`select newSession` in the launch AppleScript). Comments an `approved` verdict carries are reported without gating the operation, and one asking for follow-up work to be filed rather than fixed now is carried out (DIFF-31) — the approved-verdict handling of `skills/{commit,prepare-review,issue,release}/SKILL.md`. Feedback given in chat while a review is open halts the flow with the review left in place, and the review that closes is followed by a second one over both sets of feedback, whatever it returned (DIFF-32) — `guides/running-a-review.md`, linked from the launch step of `skills/{commit,prepare-review,issue,release,review}/SKILL.md`. A review opened under `--skill` leads its header with `opened by` and `next` rows naming that skill and what approving hands it, ahead of the caller's own rows, in both modes (DIFF-34) — `scripts/review-diff.sh` (`review_next_step`), `scripts/review/modes/diff.sh` (the plain-text header revdiff shows), `tests/review-diff.test.sh` An ungraded review opens and closes its reply with an error banner, and publishes only through an `Unreviewed` choice that names the remote action, never on a bare "ok" (DIFF-20a) — `guides/review-fallback.md` ("Mark the reply as a failed review"), `guides/running-a-review.md`, `skills/{commit,review}/SKILL.md`. Notes to preload and untracked files reach revdiff, the reviewer's returned set lands in `REVIEW_RETURNED`, a review that resolved to `edit` refuses them (exit 64), and a note on an unchanged line comes back with its file and line (DIFF-35) — `scripts/review-diff.sh` (`--annotations`, `--untracked`, the mode check before the adapter), `scripts/review/modes/diff.sh`, `scripts/review/tools/revdiff.sh` (`diff_tool_comments`), `tests/review-diff.test.sh`. A `changes-requested` `--local` review in a tool that preloads notes keeps the changeset as it closed and its comments (`REVIEW_STATE`); the re-review opens on what changed after it, with one note per comment, on its first site and naming the rest under *Also at:*, numbered in revdiff's path-then-line order, under *You asked:* and a table of them heading `(context).md` ahead of the Review box (`reply-head.md`), the off-diff replies at its end (`reply.md`), seeding refuses a comment left unanswered, and a reply returned as seeded or deleted is read rather than taken as feedback (DIFF-37) — `scripts/review-reply.sh`, `scripts/review-diff.sh` (`--reply`, `review_state_save`), `scripts/lib/stage-paths.sh` (`anchor_review_snapshot`), `scripts/review/modes/diff.sh` (the reply filter), `scripts/review/tools/revdiff.sh` (`diff_tool_before`, `diff_tool_comments`), `guides/running-a-review.md` ("Re-reviewing a changeset is a reply"), `skills/commit/SKILL.md`, `tests/review-reply.test.sh`. **Gaps (2026-10-01):** DIFF-03 (2026-10-29): `edit` mode keeps each editor's invocation (Helix `-w`, Vim `-c`) inline in `scripts/review/modes/edit.sh` (`editor_open_args`, `editor_chords`), with no per-tool adapter; DIFF-09: `raw` drops the comment header (`scripts/review/tools/revdiff.sh` `diff_tool_comments`); DIFF-20: still `--tool editor` **2026-11-09:** the verdict set includes `rejected`, and an `approve` beside other feedback returns `changes-requested` with `approveIntent` (DIFF-04, 42, 45) — `scripts/review/modes/diff.sh` (`emit_review`), `guides/running-a-review.md` verdict table, `tests/review-diff.test.sh`. Vim and Neovim bind `ZZ` to `:wq`, so an unchanged draft approves (DIFF-44) — `scripts/review/modes/edit.sh` (`editor_open_args`), `tests/review-edit.test.sh`. Every consumer probes with its launch's skill, `--title`, and `--detail CR=`, so `attention.requested` names the CR or draft (DIFF-24, 47) — the probe blocks of `skills/{commit,prepare-review,issue,release,review,resolve-feedback}/SKILL.md`, `tests/announce.test.sh`. The compiled-default editor is read with every git config source cleared, so a no-op `core.editor` can't hide it (DIFF-16) — `scripts/lib/review-editor.sh` (`anchor_editor_compiled_default`), `tests/review-edit.test.sh`. |
| CONFIG-01..21 (+15a, 15b) | 23 | 15 Covered, 8 Partial (#179) | **2026-11-19:** each `diff` Review box keeps its hints under its own key, `anchor.diff.hints`, `anchor.review-read.hints`, or `anchor.items.hints`, with `anchor.hints` over them all, and a dismissal comes back as `REVIEW_HIDE_HINTS=<that slug>` (CONFIG-21) — `scripts/lib/hints.sh` (`anchor_hints_on`), `scripts/lib/verdict.sh`, `scripts/review-diff.sh` (`review_hints_slug`), `scripts/review/modes/diff.sh`, `guides/running-a-review.md`, `guides/configuring.md`, `tests/review-diff.test.sh`. **2026-11-16:** a note on the Review box's own text, off its choices, comes back as `REVIEW_HIDE_HINTS=diff` rather than as a comment or a choice, and the box's last line says so (CONFIG-21) — `scripts/lib/verdict.sh` (`anchor_verdict_lines`' `hints` rows, the box's last line), `scripts/review/tools/revdiff.sh` (`diff_tool_comments`), `scripts/review/modes/diff.sh` (`hide_hints`), `guides/running-a-review.md`, `tests/review-diff.test.sh`. `anchor.hints=false` drops the tool's keys from every review context and keeps what quitting does, `anchor.diff.hints` / `anchor.edit.hints` overriding it per mode (CONFIG-21) — `scripts/lib/hints.sh` (`anchor_hints_on`), `scripts/review/tools/revdiff.sh`, `scripts/{batch-edit,review-round}.sh`, `scripts/review/modes/edit.sh` (`editor_context`), `tests/{review-diff,review-edit,review-round}.test.sh`. `anchor.*` key handling, including the per-skill after-push watch gate (CONFIG-06), the review **mode**, which has no key at all — the subject settles it, `edit` where the review is one file with no prior version to compare against and `diff` everywhere else, a git range included since it names a base by construction — and which is still settled against what can actually open rather than assumed present (CONFIG-15 — `scripts/review-diff.sh` (`subject_default_mode`, `resolve_mode`, `usable_mode`), `guides/configuring.md` "A mode per subject", `tests/review-{edit,diff}.test.sh`). What *is* configurable is the editor, `anchor.edit.tool` over git's chain; every `diff` review resolves to revdiff with no key read, an `anchor.diff.tool` (or, with it unset, a `diff.tool`) naming another viewer printing one line that it is ignored before revdiff opens, a key naming revdiff printing nothing, and the superseded single key reported as doing nothing rather than silently obeyed or ignored (CONFIG-15a — `scripts/review-diff.sh` (`resolve_tool`, `report_ignored_viewer_key`, `report_superseded_key`), `scripts/lib/review-editor.sh` (`anchor_editor_configured`), `guides/configuring.md` "`anchor.diff.tool`", "Supported hosts", `tests/review-diff.test.sh`, `tests/review-edit.test.sh`). The probe is answered from the same subject the launch will carry, and the consumers pass it, so a pre-launch question and the launch cannot name different tools (CONFIG-15b — `scripts/review-diff.sh` (`subject_flag`, `subject_left`), the probe blocks of `skills/{prepare-review,issue,release}/SKILL.md`, `tests/review-edit.test.sh`), and a verbosity dial per artifact — CR (CONFIG-07..10), commit message body (CONFIG-11), issue body (CONFIG-12), release notes (CONFIG-13) — each abbreviating sections rather than removing them, with the cross-artifact invariants, the clamp, and the audience-widens-as-the-default-descends ordering in CONFIG-14 — `guides/configuring.md` (Defaults table), `guides/cr-verbosity.md`, `templates/{cr-description,commit-message,issue-description}.md` ("At lower verbosity"), `scripts/pipeline-after-push.sh` (`config_bool`), commit/prepare-review/issue/release config steps, `tests/config-defaults.test.sh` (the documented defaults agree across SPEC, guide, skills, templates). Keys are named `anchor.<qualifier>.<setting>` throughout — the qualifier saying what a setting applies to, the setting saying what is set, an unqualified `anchor.<setting>` the base — with most-specific-qualifier precedence — forge, then artifact type, then the base — resolved per setting (CONFIG-16, 17) — `scripts/lib/anchor-config.sh`, `guides/configuring.md` "How a key is named", `tests/anchor-config.test.sh`. The qualifier precedes the setting on every key and the reverse is not accepted, since `git config` reads the last dot-separated segment as the key name — which is what keeps a dotted qualifier, a specific host should one be wanted, addable without moving the keys that exist (CONFIG-18) — read off how git stores the key in `tests/anchor-config.test.sh` rather than asserted. A key set under a superseded camelCase name is reported with the key that replaced it and is not acted on; nothing is carried, because `mrRules` / `prRules` overrode the CR rules alone where `anchor.gitlab.*` / `anchor.github.*` qualify every artifact bound for that forge, so a mechanical carry would widen the setting (CONFIG-19) — `scripts/lib/anchor-config.sh` (`anchor_config_renames`, `anchor_config_warnings`), `guides/configuring.md` "Renamed keys". git holds a subsection case-sensitively where it folds the section and the setting, so a qualifier differing from a known one only by case is inert and is reported with the spelling that would be read (CONFIG-20) — `scripts/lib/anchor-config.sh` (`anchor_config_warnings`) **Gaps (2026-10-01):** CONFIG-01, CONFIG-20: `commit` and `release` match the whole key case-insensitively; CONFIG-03: `commit` skips the `Refs:` trailer on a trivial commit (needs decision); CONFIG-05 (2026-10-29): `commit` and `issue` read only `anchor.<artifact>.rules`, not the forge override; CONFIG-15b: `skills/review/SKILL.md` probes with no subject where its launch carries a range; CONFIG-16: nothing reads the base `anchor.<setting>` (needs decision); CONFIG-17: forge keys apply to CRs only (needs decision); CONFIG-19: `issue` and `release` do not report superseded keys **2026-11-09:** every diff review runs revdiff whatever the keys name (#169), which CONFIG-15a states. |
| FORGE-01..14 | 14 | 12 Covered, 2 Partial (#179) | An edit to an existing CR, issue, or milestone saves the item under `.git/anchor/backups/` first and writes only when the saved item's url is the one presented: the CR description write inside `prepare-review.sh --write` (`CR_BACKUP_PATH`), and every other edit through `scripts/forge-backup.sh`, which the issue skill's update, a batch's publish, and the cookbook's edit sections call (FORGE-13) — `scripts/{forge-backup,prepare-review}.sh`, `scripts/lib/backup.sh`, `skills/issue/SKILL.md`, `guides/{batch-review,forge-cookbook}.md`, `tests/{forge-backup,prepare-review}.test.sh`. Template composition, body-file, markdown, auth — `templates/`, `guides/{forge-cookbook,markdown-gotchas}.md`; template resolution across the forge's own inheritance with a deterministic per-level pick and the `anchor.cr.templateRepo` backstop (FORGE-06..09) — `scripts/prepare-review.sh`, `tests/prepare-review.test.sh`. A composed draft carries no placeholder the template left for the author, found by matching the template's own placeholders against the draft so text the drafter wrote can't trip it (FORGE-10) — `scripts/template-check.sh`, `skills/prepare-review/SKILL.md` output checklist, `tests/template-check.test.sh`; every checkbox is listed for the drafter to settle against evidence, ticked, unticked, or dropped and named when nothing settles it, with the state found in the template or the existing description never carried over (FORGE-11, 12) — `templates/cr-description.md` "Honoring a project's forge template", `skills/prepare-review/SKILL.md` "Honor an existing forge template" **Gaps (2026-10-01):** FORGE-01: issue templates are read from the local checkout only, and GitLab's `issues_template` default is unread; FORGE-03 (2026-10-29): the GitLab CR create passes the body inline (`--description "$(cat …)"`) rather than by file (`scripts/prepare-review.sh` `--open`) **2026-11-09:** `review-status.sh record`, `mark-ready.sh`, and `/anchor:prepare-review`'s label and milestone edit save the CR first, silently (FORGE-13) — `scripts/lib/backup.sh` (`anchor_backup_cr`), `skills/prepare-review/SKILL.md` "Label it and set the milestone", `tests/{review-status,mark-ready,prepare-review}.test.sh`. **2026-11-13:** a backup that succeeds is reported by no one: `forge-backup.sh` takes `--expect-url`, matches the saved item itself, and prints `BACKUP_SAVED=1` with no path, and `prepare-review.sh --write`, `mark-ready.sh`, and `review-status.sh record` no longer print `CR_BACKUP_PATH`; the path appears only in the `BACKUP_ERROR=` refusal (FORGE-13) — `tests/{forge-backup,mark-ready,review-status,prepare-review}.test.sh`. **2026-12-01:** a local image a CR description or issue body embeds uploads with the write: `gh --attach` (2.99.0+) on GitHub, into the user-attachments store drag-and-drop uses, and the uploads API on GitLab; a reference naming no file, an older gh, or a failed upload writes nothing (FORGE-14) — `scripts/lib/attachments.sh`, `scripts/{prepare-review,host-images}.sh`, `skills/{prepare-review,issue}/SKILL.md`, `rules/use-forge-clis.md`, `tests/{prepare-review,host-images}.test.sh`. |
| EVENTS-01..19 | 19 | 17 Covered, 2 Partial (#179) | Announcements to sibling plugins — one line per fact the plugin caused, the `codes.bridgeai.anchor/` prefix taken from `name:` so a producer cannot typo its own and cannot announce on a sibling's behalf (EVENTS-01, 02) — `scripts/announce.sh`, `plugin.yml` (`events.publishes`), `tests/announce.test.sh`. The body is built by `jq` rather than interpolated, which is what keeps a value carrying a quote, a backslash, or a newline on one line, and the publisher exits 0 on every path including a missing `jq`, so an announcement cannot turn an operation that succeeded into a tool call that failed (EVENTS-03, 04) — `tests/announce.test.sh` (the round-trip, newline, and no-jq cases). A declared key and the source that emits it have to name each other, which is what keeps a manifest that drives documentation from going stale silently (EVENTS-05) — `tests/announce.test.sh` (the drift trap). A fact a script causes announces from that script, after the operation lands, so a run whose skill stops early still announced the push or the CR (EVENTS-06, 07) — `scripts/prepare-review.sh`, `scripts/commit.sh`, `tests/commit.test.sh`; and `cr.created`/`cr.updated` are exclusive, decided by `CR_CREATED` (EVENTS-08) — `skills/prepare-review/SKILL.md` ("Announce what this run did"). A commit announces after the push, and its address names the project as well as the sha, built from `origin` across the remote shapes a clone can carry and with credentials in that remote dropped rather than announced (EVENTS-09, 10) — `scripts/lib/forge-url.sh`, `tests/forge-url.test.sh`. The draft flag is read at the moment it is cleared and `cr.ready` fires only where it moved, from the one helper both the self-review handoff and the merge gate call (EVENTS-11, 12) — `scripts/mark-ready.sh`, `skills/review/SKILL.md` Step 5, `skills/merge/SKILL.md` gate 1a, `tests/mark-ready.test.sh`. `cr.merged` carries the forge's own merge time and landed sha, read back rather than assembled from what the run knows, and covers the merges anchor performed rather than one the forge completes on its own afterwards (EVENTS-13, 14) — `scripts/merge.sh`, `tests/merge.test.sh`. `release.created` waits on the forge reporting the release and reads its address and tag back from there, since on the CI-owned models the workflow derives the version; a model that publishes no forge release announces nothing (EVENTS-15, 16) — `skills/release/SKILL.md` Step 6 ("Announce it"). `issue.created` fires on a create only (EVENTS-17) — `skills/issue/SKILL.md` "Write it". `pipeline.watched` comes from a foreground `--probe` before every background watch, which also answers the after-push gates so a skipped watch announces and launches nothing, and every skill's watch launch is paired with a probe carrying its arguments (EVENTS-18) — `scripts/{pipeline-status,pipeline-after-push}.sh` (`--probe`), `guides/watching-a-pipeline.md`, `tests/pipeline-{status,after-push}.test.sh`, `tests/announce.test.sh` (the probe trap). `pipeline.updated` fires on each change of the watched state and once on the first failed job of a pipeline still in flight, landing in the watch's output file (EVENTS-19) — `scripts/pipeline-status.sh` (`announce_change`, `announce_first_failure`), `tests/pipeline-status.test.sh` **Gaps (2026-10-01):** EVENTS-15: the release read-back defaults to the latest release, so a red run can announce the previous one; EVENTS-16: the no-release rule lists models rather than checking for the tag's release |
| RULE-01..06 (+04a) | 7 | All Covered | SessionStart-injected rules — `hooks/emit-rules.sh`, `rules/*.md`; each rule's leading `trigger: always_on` frontmatter, there for harnesses that load `rules/` natively, is omitted from the injected text (RULE-01) — `tests/emit-rules.test.sh`; a raw release publish is denied by a `PreToolUse` hook on Bash whose reason opens `[anchor:route-release]` and names `/anchor:release` and its publish script, while that script, reads, and non-release workflows pass; a raw CR create or description write (`gh pr create`, `glab mr create`, a body/description flag on `gh pr edit` / `glab mr update`, and the REST and GraphQL forms) is denied as `[anchor:route-cr]` naming `/anchor:prepare-review` and `scripts/prepare-review.sh`, while title, label, milestone, base, reviewer, and draft-flag edits pass; a `\`-continued call is read as one command, a quoted heredoc's body is skipped as text, and the no-jq path reads the command out of the JSON (RULE-06) — `hooks/route-to-skill.sh`, `tests/route-to-skill.test.sh`; RULE-04 routes CR creation through `prepare-review`. The CR-creation URL a push prints is ruled out alongside the bare `create` it stands in for, since it reaches the same web form with the drafting moved onto the user (RULE-04a) — `rules/use-forge-clis.md`, `skills/commit/SKILL.md` Step 6 `scripts/commit.sh` reads the squash gate again where an amend runs and refuses with exit 69 when it closed (RULE-05) |
| UX-01..05 (+01a, 02a, 02b, 06, 06a, 07, 08, 09, 10, 11, 12, 13, 14) | 18 | All Covered | **2026-11-16:** a question among the review feedback is answered in the message that echoes the feedback, before any fix, and the answers are posted again in the message that opens the next review, each question marked ❓ there and on its reply in the re-review (UX-14, DIFF-37) — `guides/execute-quietly.md` ("Answer the questions first"), `guides/running-a-review.md` (the reply round's step 3), `scripts/review-reply.sh` (the ❓ on an `answered` reply), `tests/review-reply.test.sh`. **2026-11-16:** notes that land in one place go out as one revdiff note carrying both, since a second preload there replaces the first, and a review round refuses to seed two items in one place, naming both (UX-09) — `scripts/lib/item-review.sh` (`anchor_items_notes_md`), `scripts/review-round.sh` (`seed`'s placed set), `tests/review-reply.test.sh`, `tests/review-round.test.sh`. **2026-11-13:** each seeded note opens with 🤖 (the agent describing) or 💡 (an action it suggests), revdiff's own marker is always turned off (`--annotation-marker=`, which every supported revdiff has; a `--help` probe for it missed on Windows), and a returned answer loses its 🤖 (UX-13): `scripts/lib/change-notes.sh`, `scripts/review-reply.sh`, `scripts/batch-edit.sh`, `scripts/review-round.sh`, `scripts/review/tools/revdiff.sh`, `scripts/review/modes/diff.sh`, `guides/review-notes.md`, `tests/{change-notes,review-reply,batch-edit,review-round,review-diff}.test.sh`. Reasoning about a change the agent made reaches the user as notes on its lines, and the permanent record keeps only what stays true (UX-12) — `docs/README.md` (tenet), `guides/review-notes.md`, `skills/{commit,review}/SKILL.md`. The probe reports the host a review opens in, and the manifest opens with where that is (UX-11) — `scripts/review-diff.sh` (`REVIEW_HOST`), `guides/running-a-review.md`, `tests/review-edit.test.sh`. A reply in a file with no change since the last review is answered in `(context).md` with the lines it concerns quoted, and the file stays out of the review (UX-10) — `scripts/review-reply.sh` (`changed_file`, `excerpt`), `guides/running-a-review.md`, `tests/review-reply.test.sh`. Narration, orchestration, decision prompts, artifact visibility, recon-supplied values — cross-cutting, each `skills/*/SKILL.md`, `guides/execute-quietly.md`. A skill that creates its own task list names each task by the work it tracks, with no step number, since the list covers only some of the skill's numbered steps (UX-02a) — the task-tracking blocks of `skills/{merge,release,resolve-feedback,review}/SKILL.md`. A skill reads the tool listing before it calls a task tool, so a session without the task tools loads the skill with no tool error (UX-02b) — `guides/task-tracking.md`, the task-tracking blocks of `skills/{commit,merge,pipeline,release,resolve-feedback,review}/SKILL.md`, `tests/task-tracking.test.sh`. A step that did not complete is reported in terms the user can see rather than in the vocabulary of anchor's own guidance, so a reply names the editor that closed rather than the position the guidance puts it in (UX-01a) — `guides/review-fallback.md` ("Say what happened, not where you are in this guide"). A review launch carries a manifest of what is under review — the CR in its forge's short form (the repo and branch without one), the size, the tool, and what approving sets off, the commit's CR read by the squash gate (`CR_REF`, `CR_URL`) — since the tool draws one file at a time and never shows the set (UX-07) — `guides/execute-quietly.md` ("show what is going under review"), the launch blocks of `skills/{commit,prepare-review,issue,release,review}/SKILL.md`, `scripts/squash-check.sh`, `tests/squash-check.test.sh`. A mode or a tool anchor settled on rather than the user gets the key that would choose it named in the same message, for that half only, so the hint sits next to what the user didn't pick and retires once they pick one (UX-07) — `scripts/review-diff.sh` (`REVIEW_MODE_SOURCE`, `REVIEW_TOOL_SOURCE`), `scripts/lib/review-editor.sh` (`anchor_editor_source`), `guides/execute-quietly.md` ("when anchor picked the tool"), the probe blocks of `skills/{prepare-review,issue,release}/SKILL.md`, `tests/review-edit.test.sh`. Prescribed commands use a shape and a path the caller can grant, paired with the allow rule that covers them and scoped to a stated set of shells and platforms, while anchor's own scripts stay free to honor `$TMPDIR` (UX-06, 06a) — `guides/temp-paths.md`, `rules/use-forge-clis.md`, `guides/forge-cookbook.md`, `skills/{commit,issue,resolve-feedback}/SKILL.md`, `scripts/lib/tmpfile.sh`, `tests/tmp-path-guidance.test.sh` (ubuntu/macOS/Windows matrix) A seeded note sits on the line it concerns, the changed line or the line the reviewer asked on, and goes on a whole file only when it concerns that file or the issue, CR, or thread a batch item stands for, and into `(context).md` only when it concerns the changeset as a whole, each reached by `]` through revdiff's stop-at-annotations rather than moved (UX-09) — `scripts/review/tools/revdiff.sh` (`diff_tool_command`), `guides/running-a-review.md` ("Put each note where the reader is already looking"), `skills/review/SKILL.md` Step 5, `guides/batch-review.md`. **2026-11-09:** `prepare-review`, `issue`, and `backlog` create no task list, so under an orchestrator they never compete with it (UX-02). The configuration hint keys on `REVIEW_TOOL_SOURCE=default` alone (UX-07) — `guides/running-a-review.md` probe table, `guides/execute-quietly.md`. A change note on a file the review doesn't change is quoted in `(context).md` (UX-10) — `scripts/lib/change-notes.sh` (`anchor_change_notes_place`), `scripts/review/tools/revdiff.sh` (`revdiff_header`), `tests/change-notes.test.sh` |
| CONFIRM-01..18 | 18 | All Covered | A chat question approving a draft carries the draft as the publishing option's `preview` and goes out alone, never batched with the draft's Write; every site that asks one cites the guide (CONFIRM-18) — `guides/asking-for-approval.md`, `guides/review-fallback.md`, `skills/{issue,prepare-review,commit,resolve-feedback}/SKILL.md`, `tests/approval-gate.test.sh`. The Review status section is written without an approval gate, and only through anchor's scripts so an allow rule can name the write (CONFIRM-17) — `scripts/review-status.sh` (`record`), `scripts/prepare-review.sh` (`--write`). A batch across repos names each item's repo below its kind, read from its url, and `start` refuses a path that leaves it out or names another (CONFIRM-16) — `scripts/batch-edit.sh` (`start`), `tests/batch-edit.test.sh`. A batch and a review round open their tables by saying who opened the review and why, what each verdict does, and that the table is the guide rather than an item; a round's also names the repo and links the CR (CONFIRM-15) — `scripts/review-round.sh` (`seed`), `scripts/batch-edit.sh` (`start`), `tests/{batch-edit,review-round}.test.sh`. A batch and a review round read their tables through one set of rules, so a deleted row drops and an edited or annotated row changes in both (CONFIRM-14) — `scripts/lib/item-review.sh` (`ANCHOR_ITEMS_JQ`), `scripts/{batch-edit,review-round}.sh` (`read`), `tests/{batch-edit,review-round}.test.sh`. Approval of the exact text before anything publishes under the user's name — commit message (`skills/commit/SKILL.md` Step 5), CR description (`skills/prepare-review/SKILL.md` Step 4), issue body (`skills/issue/SKILL.md`), thread replies (`skills/resolve-feedback/SKILL.md` 3c), release notes (`skills/release/SKILL.md`); CONFIRM-03 is the plan-is-not-prose distinction the reply gate rests on. A diff-mode review prints the drafted message verbatim with its manifest, and on the fallback walk, since revdiff shows it in a `(context).md` file the reviewer has to open (CONFIRM-07) — `guides/execute-quietly.md`, `skills/commit/SKILL.md` Step 5. revdiff shows the header as `(context).md` at the root of the tree, written beside the repo's files and listed in `info/exclude` so git never stages it, and a note on it comes back as a comment targeting the message; a batch or round shows its own table there, and notes on it stay on the table; a review holding that file alone opens with `REVDIFF_NO_TREE`, so revdiff's markdown outline of its headings never stands in for the tree (CONFIRM-08, DIFF-36) — `scripts/review/tools/revdiff.sh` (`diff_tool_before`, `diff_tool_command`, `diff_tool_comments`), `scripts/review-round.sh` (`seed`), `tests/review-diff.test.sh`, `tests/review-round.test.sh`. `resolve-feedback` commits each round of fixes through one commit review and `commit.sh --reviewed-index` (CONFIRM-09) — `skills/resolve-feedback/SKILL.md` 3b, `scripts/review-diff.sh` (`review_next_step`). Edits to two or more targets are approved as one batch in revdiff, one file per item with a `(context).md` table grouped by kind and review-only notes, each item's outcome read back by the script, and nothing published from a review that didn't complete (CONFIRM-10..13) — `scripts/batch-edit.sh`, `guides/batch-review.md`, `skills/issue/SKILL.md` "Several issues at once", `skills/resolve-feedback/SKILL.md` 3c, `tests/batch-edit.test.sh`. An approved `edit` review that changed the text is written over the draft file the skill publishes from, so the CR, commit, issue, or release carries the edit (CONFIRM-06) — `scripts/review/modes/edit.sh` (`editor_write_back`), `tests/review-edit.test.sh`. **2026-11-09:** an `approve` left with notes on the draft returns `changes-requested` with `approveIntent`, and the caller applies the notes and re-reviews only what changed (CONFIRM-08) — `scripts/review/modes/diff.sh` (`emit_review`), `guides/running-a-review.md`, `tests/review-diff.test.sh`. |
| SANITIZE-01..11 | 11 | All Missing (#153) | Removing what should not reach a destination before the CONFIRM gate sees it. Motivated by [pwsh-gitlab#167](https://github.com/chris-peterson/pwsh-gitlab/pull/167), whose Validation section carried `gitlab.getty.cloud` into a public github.com PR description anchor drafted. Nothing implements these: detection wants `scripts/sanitize-check.sh` (deterministic, per SANITIZE-03), the replacement half wants a step in each drafting skill ahead of its approval gate, the `deny`/`allow` keys want the CONFIG-16 shape, and SANITIZE-11's second net wants a quality added to `templates/review-qualities.md` |

## Open / Needs Decision

Every Partial row is tracked in #179, and the SANITIZE rows in #153.

- **DIFF-20 (Partial)** — the ungraded-review ladder's editor rung invokes `review-diff.sh … --tool editor`, which names a tool within a mode rather than the mode. The re-open case that reaches the rung carries a non-empty left side, so it resolves to `diff`, finds no such tool, and returns `no-verdict`. `--mode edit` is the invocation the requirement describes.
- **Needs decision (Partial)** — TARGET-05 (substring fallback or ask, given TARGET-10's reason for exact matching), REVIEW-12 (confirm GitLab's draft-notes batch on the target instances), RELEASE-03c (widen the files read, or name them in the spec), CI-10 (fold every GitLab pipeline per sha, or specify the newest), CONFIG-03 (`Refs:` on a trivial commit), CONFIG-16 (implement the base `anchor.<setting>` or narrow the spec), CONFIG-17 (forge keys for every artifact or CRs only; CONFIG-19's rationale depends on the answer).

## Audit history

### 2026-12-08 — A user's host runner gets the launch script (DIFF-25b amended)

STATUS.md updated: no new IDs; DIFF-25b stays Covered. `ANCHOR_HOST_RUNNER` was
handed the tool's bare command and, as a second argument the guide never
mentioned, the after-command that asks for a verdict in the pane (DIFF-49,
DIFF-51). A runner written to the guide ran the first and dropped the second, so
a review closed without a choice came back `no-verdict` where a shipped host
would have asked. The runner now gets one `sh` command string that runs the same
launch script the shipped hosts run, after-command and sentinel included, and the
status is read from the sentinel (`anchor_host_runner_run`); a runner that exits
nonzero having run nothing reports no-pane. The suites' stub runners now run that
script as a pane would, with stub tools doing what the stub runners used to.
`scripts/lib/review-host.sh`, `guides/configuring.md`,
`tests/{review-host,review-diff,review-edit,review-reply,pathspec-punctuation}.test.sh`.
Only the changed ID was read against the code in this refresh.

### 2026-12-07 — Ambient rules carry `trigger: always_on` frontmatter (RULE-01 amended)

STATUS.md updated: no new IDs, 411 total; RULE-01 amended. Antigravity loads
`rules/*.md` natively and skips a rule with no `trigger:` field, so each rule
now opens with `trigger: always_on` frontmatter, and `hooks/emit-rules.sh`
drops a leading frontmatter block so the text Claude Code's `SessionStart` hook
injects is unchanged — `tests/emit-rules.test.sh`.

### 2026-12-05 — A zellij host (DIFF-25, DIFF-25a, DIFF-25c)

STATUS.md updated: no new IDs; DIFF-25 and DIFF-25a evidence names the zellij
floating-pane host, ranked after tmux. A session inside zellij matched no
shipped host, so a review there had nowhere to open short of an
`ANCHOR_HOST_RUNNER` of the user's own. The pane opens beside the calling pane
and its tab's floating panes are raised, so the review does not follow the
user's focus to another tab (DIFF-25c's first half); zellij offers no status a
script can set on a tab, so there is no waiting mark. From WSL under a zellij
on Windows the host calls `zellij.exe`, the one name WSL runs a Windows program
by, and the pane runs the launch script through `wsl.exe`; a native Windows
shell is passed over. A pane keeps the session name it started with, so before
opening the pane the host finds its session through a title written to the
pane's terminal and put back after (`zellij_session_resolve`); with no terminal
the given name stands while a running session has it, and a name none has
reports no-pane rather than hanging. `scripts/review/hosts/zellij.sh`,
`tests/review-host.test.sh`. Only the changed IDs were read against the code
in this refresh.

### 2026-12-05 — Deny a raw CR create or description write and route it to prepare-review (RULE-06 amended)

STATUS.md updated: no new IDs, 411 total; RULE-06 amended. In beacon#58 a
session rewrote a PR description with a raw `gh pr edit --body-file` for a
change that existed only as uncommitted edits, and the PR merged describing code
it didn't carry; `prepare-review` stops on that state, and only the ambient rule
stood in the way. The `PreToolUse` guard now denies a raw CR create or
description write as `[anchor:route-cr]`, naming `/anchor:prepare-review`, whose
script does both writes. Title, label, milestone, base, reviewer, and draft-flag
edits still pass, since batch edits and `/anchor:stack` make them and
`prepare-review.sh` writes none of them. Three gaps in the guard closed with it:
a `\`-continued `gh api` call lost its fields at the line break, the no-jq
fallback never matched a command (it scanned the raw JSON, where no command
position precedes one), and prose naming a command inside a quoted heredoc was
denied as a call. Every call in a command is read, not only the first, so a
read or a label edit ahead of a write no longer lets it through. This is the
second rule of #142's deny set.

### 2026-12-03 — Merge a stack as one (MERGE-20..23)

STATUS.md updated: +4 IDs (MERGE-20..23, Covered), 407 → 411, 363 → 367 Covered.
`/anchor:merge` read one CR, so a stack landed one merge at a time, with the
user retargeting each next CR (or trusting the forge to) and finding out only
at the next merge whether it still applied. `scripts/merge-stack.sh plan` reads
the stack holding the checked-out branch and every CR's gates, and decides
whether the stack can land with no rebase, no conflict, and the configured
method; `land` merges it, through GitHub's atomic stack merge or one CR at a
time. A squash, a GitHub rebase merge, GitLab's semi-linear method, and a
GitHub base requiring up-to-date PRs all rewrite the branches above between
merges, so they land only atomically, and on GitLab not as a stack at all.

### 2026-12-01 — Upload screenshots with the write on GitHub (FORGE-14)

STATUS.md updated: +1 ID (FORGE-14, Covered), 406 → 407, 362 → 363 Covered.
`/anchor:prepare-review` uploaded GitLab screenshots through the API but sent
the user to the browser to drag GitHub ones in. `gh` 2.99.0's `--attach` uploads
to the same user-attachments store, so `prepare-review.sh` now passes it on
GitHub and uploads through the API on GitLab, inside `--open` and `--write`, and
`scripts/host-images.sh` does the same for an issue body. Only FORGE-14 was read
against the code in this refresh.

### 2026-12-01 — Review an issue before asking to file it (ISSUES-15, CONFIRM-18; ISSUES-02 amended)

STATUS.md updated: +2 IDs (ISSUES-15, CONFIRM-18, Covered), 404 → 406, 360 →
362 Covered. An issue was filed off a chat "Yes (write)" its author answered
without seeing the body: the agent sent the question in the same batch of tool
calls as the Write that saved the draft, and the question dialog can cover the
text above it anyway. `/anchor:issue` now opens the draft in a review tool first,
as `prepare-review` and `release` do, and every chat question approving a draft
follows `guides/asking-for-approval.md`. The same session drafted acceptance
criteria nobody gave it, so ISSUES-02 now forbids that. Only the changed IDs were
read against the source.

### 2026-11-29 — Link a stacked PR when opening it (PREPARE-27)

STATUS.md updated: +1 ID (PREPARE-27, Covered), 404 total, 360 Covered.
`/anchor:prepare-review` chained a stacked PR's target and stopped, so GitHub
showed no stack until someone ran `/anchor:stack link` or linked it in the web
UI. The skill now runs `stack.sh link` after `--open` on GitHub when the branch
is stacked, and acts on its result: the stack number into the closing report,
a `Link` question on `CONFIRM_OTHERS`, the install command for a missing
gh-stack extension, silence on a host without stacks, and one line for any
other refusal, with the PR left open. The link's own cases stay covered by
`tests/stack.test.sh`.

### 2026-11-25 — Announce a pipeline watch and its changes (EVENTS-18, 19)

STATUS.md updated: +2 IDs (EVENTS-18, 19, Covered), 403 total, 359 Covered.
Every skill that pushes, merges, or waits on CI watches a pipeline, but a
sibling plugin had no way to know a watch was running or how it was going.
`pipeline-status.sh --probe` and `pipeline-after-push.sh --probe` are a
foreground step before each background launch: one read, then
`pipeline.watched`. The announcement can't come from the watch itself, because
a background call's output reaches no hook until it ends. The watch announces
`pipeline.updated` on each state change, and once early when a job fails while
the pipeline is still running. Those lines reach a subscriber through the
finished task's output file. The after-push probe also answers the config and
already-reported gates, so a skipped watch no longer launches a background call
just to report that it skipped.

### 2026-11-23 — Summarize each issue, and say nothing about what wasn't found (BACKLOG-11, 12; BACKLOG-05, 06 amended)

STATUS.md updated: +2 IDs (BACKLOG-11, 12, Covered), 401 total, 357 Covered;
BACKLOG-05, 06 amended. The survey listed issues by title alone and ended by
offering to run `gh issue view` on the recommended one, so finding out what an
issue asked took another turn. It also closed by saying no issue was stale, no
commit already did the work, and there were no edits to propose: three lines
about nothing. `scripts/backlog.sh` now asks the issue list for each
description and writes them to a `DETAILS=` file, so the table summarizes each
ask and the next step summarizes the recommended one. The file holds the top
20 ranked issues (`--details` changes it) and 1500 characters of each, since
the agent reads all of it into context and a backlog can run to thousands of
issues. The skill reports only what it found.

### 2026-11-23 — Count what is in flight before picking what's next (BACKLOG-07..10; BACKLOG-03..06 amended)

STATUS.md updated: +4 IDs (BACKLOG-07..10, Covered), 399 total, 355 Covered;
BACKLOG-03, 04, 05, 06 amended. The survey ranked issues alone, so an issue
with an open CR against it ranked beside ones nobody had started, and the
recommended next pick was often a fresh issue while a draft nobody had
reviewed sat idle. Crossing issues with CRs was left to the skill, which did it
on some runs and skipped it on others. `scripts/backlog.sh` now does it on every
run: it ties each issue to its CR or branch, reads each CR's draft flag and
`/anchor:review` record, ranks work in flight first, picks the next step, and
flags stale issues. The skill keeps the judgment: which issue the repo already
answers, and which edits are worth proposing. Those edits go to `/anchor:issue`
as one batch, so the survey still writes nothing. Closes #163 and covers the
out-of-date half of #178. #178's mode prompt and milestone grouping are still
open.

### 2026-11-19 — Reword the Review box, and confirm a batch in its pane (DIFF-40, 42, 51; CONFIG-21; DIFF-46 retired)

STATUS.md updated: +1 ID (DIFF-51, Covered), DIFF-46 retired, 395 total, 351
Covered; DIFF-40, DIFF-42, CONFIG-21 amended. The Review box said how to
choose by leaving a note saying `approve`, which the pane's own Approve /
Reject box had made a detour, and a batch answered item by item closed as a
revision, so nothing published unless the reviewer also knew to leave an
`approve` note. The box now lists keys in three sections (moving, noting,
done), the `ZZ` and `ZQ` rows carrying the choices, and says nothing about
what follows the step, and a review of items always confirms in its pane with the answers
counted. A round's read pass had never shown its own box: the tool's header
replaced the table the round wrote, which `--own-context` now keeps. Each box
dismisses its hints under its own key, so hiding one leaves the others.

### 2026-11-18 — Show each round only what is new (REVIEW-24, 41; DIFF-50)

STATUS.md updated: +2 IDs (REVIEW-41, DIFF-50, both Covered), 395 total;
349 → 351 Covered; REVIEW-20, 22, 24, 27, 32 amended. From round 2 on, the
whole pass diffed from the review's base, so it was mostly fixes an earlier
round's commit review had approved, and the reviewer re-read them to find the
two lines the round changed. A round is now the items pass and its commit
review; the `Round` question moves ahead of the commit, and finishing makes
that commit review the one look at the whole change, beside its message, at no
extra pass. The end-of-review report drops its recap of the rounds.

### 2026-11-18 — Run the agents on a head's first review (REVIEW-38a)

STATUS.md updated: +1 ID (REVIEW-38a, Covered), 393 total; 348 → 349 Covered;
REVIEW-38 amended to except it. `review-round.sh start` records each head a
first round starts on in `<git-common-dir>/anchor/review-requests` and prints
`ROUND_FIRST_REQUEST`; the skill launches the agents unasked when it is `1`.

### 2026-11-16 — Answer the reviewer's questions (REVIEW-40)

STATUS.md updated: +1 ID (REVIEW-40, Covered), 392 total; 347 → 348 Covered. A
note with a question in it comes back from `review-round.sh read` and `batch-edit.sh read`
in `questions` rather than as a finding or feedback, the skill answers each
before going on, and `seed --answers` puts the answers in the next pass's
`(context).md`.

### 2026-11-16 — Key the Review status section by sha (REVIEW-31 amended)

STATUS.md updated: no IDs added. The section is a JSON object a commit to a line,
keyed by sha with the patch-id in each entry; a section from 2.0.1 or earlier is
read and rewritten.

### 2026-11-16 — Show only the suggestions on someone else's CR (REVIEW-22 amended)

STATUS.md updated: no new IDs; REVIEW-22 amended. Parking the drafts into 💡
notes on the CR diff showed the reviewer the change they had just read, and a
note on a line the CR didn't touch was one revdiff could skip past, so the
suggestions went unseen. The worktree round's items pass now diffs from the CR
head, as a self-review's does: the drafts as code, each with its 💡 note, and no
whole pass — `scripts/review-round.sh` (`seed`, `revert`),
`skills/review/SKILL.md` Steps 4–6, `tests/review-round.test.sh`.

### 2026-11-16 — Take a named path literally (COMMIT-04 amended)

STATUS.md updated: no new IDs; COMMIT-04 amended. Every helper scoped git to the
caller's paths with the short pathspec form `:/<path>`, and git reads the
characters after that `:` as magic signatures, reserving ASCII punctuation, so a
path starting with `_`, `-`, or `!` was fatal (exit 128) in
`commit-preflight.sh`, the `--local` review, and `commit.sh`. The helpers now
build `:(top,literal)<path>`, which also stops a bracketed name matching as a
glob — `scripts/lib/{stage-paths,change-notes,item-review}.sh`,
`scripts/review-reply.sh`, `tests/pathspec-punctuation.test.sh`.

### 2026-11-16 — Review-loop fixes from testing (UX-14; UX-09, DIFF-40, CONFIG-21, DIFF-25 amended)

STATUS.md updated: +1 ID (UX-14, Covered), 390 → 391; UX-09, DIFF-40, CONFIG-21, and DIFF-25 amended. A reply round put a
reply to a whole-file note in the same place as another reply, and revdiff,
which keeps one note per file-and-line and lets a preload replace what sits
there, showed only the second; the table still pointed at the first. The
preload writer now merges notes that share a place, and a review round, which
reads each item back from its own note and would have read the lost one as
dropped, refuses the collision instead. Separately, a review opened from a
linked worktree named the worktree's directory as the repo; the header and the
`edit` buffer now take the name from `origin`, else the main checkout. A note on
the Review box's own text now hides the hints instead of reading as feedback on
the message, and an iTerm2 review pane split with Cmd+D opens a shell rather
than a second review that shared the first one's result file. Answers to the
reviewer's questions now come first, and again before the next review, where
they had been landing after the fixes, in the scrollback. Only the new and
amended IDs were read against the code in this refresh.

### 2026-11-13 — Deny a raw release publish and route it to the skill (RULE-06, RELEASE-20)

STATUS.md updated: +2 IDs (RULE-06, RELEASE-20), both Covered, 388 → 390. A
session in the middle of `/anchor:release` dispatched the release workflow with
a raw `gh workflow run`, reading the dispatch confirmation off the user's
approval of the notes commit; auto mode denied the call, and the session handed
the same command to the user to run with `!`, which would have skipped the
confirmation and the watch. The dispatch was an inline command in the skill, so
nothing told it apart from an ad-hoc one. Both publish paths now run through
`scripts/release-publish.sh`, and a `PreToolUse` hook denies the raw
`release create`, release-workflow dispatch, and their API writes with a reason
naming `/anchor:release`. This is the first rule of #142's deny set.

### 2026-11-13 — A commit's review is not a review round; review only on request; comments the author can act on; mark each note by kind (REVIEW-38, REVIEW-39, UX-13; COMMIT-25, REVIEW-08, 09, 12, 20, 22, 28, 31..33, 35, MERGE-19 amended)

STATUS.md updated: +3 IDs (REVIEW-38, REVIEW-39, UX-13), all Covered, 385 → 388. 2.0's `/anchor:commit`
recorded its review as a full `agent-assisted` round, so `/anchor:review` skipped
commits the agents never examined. A commit review is now a `committed` mark
beside the rounds, and the review asks how to run, naming those approvals and
when they were made. Rounds gain a time and an `agents-only` kind, and nothing
token-heavy runs without a yes asked in the invocation. On someone else's CR the
diff is always what ships: drafts are parked into 💡 notes and the whole pass is
gone. Comments post only where they ask for a change or a clarification on a
line, the summary is the user's own overall comment, and the comments are
approved as a batch review rather than printed and confirmed in chat. Every round and
commit mark now carries `v`, the anchor version that wrote it, so the
unversioned rounds earlier versions wrote, which can't be told from commit
approvals, are read as unreviewed and counted (`REVIEW_STATUS_UNVERSIONED`). A finding is now critical or a small fix, phrased *suggest X so that Y*,
and each seeded note opens with 🤖 (the agent describing) or 💡 (an action it
suggests), with revdiff's own marker turned off.

### 2026-11-11 — An amend skill (AMEND-01..06)

STATUS.md updated: +6 IDs, all Covered, 379 → 385. `/anchor:amend`
([#64](https://github.com/chris-peterson/anchor/issues/64)) is
`/anchor:commit` with the amend already chosen: it reads the commit skill and
runs that flow, so the squash gate, the tests, the review, and the force-push
question come from the same scripts and the same prose. No script changed:
`commit.sh --mode amend` already re-reads the gate where it rewrites.

### 2026-11-11 — Ask for the verdict in the review's pane (DIFF-49; DIFF-42 amended)

STATUS.md updated: +1 ID, Covered, 378 → 379. The launch script takes an
after-command it runs in the same pane once the tool exits, given the tool's
status, rerunning the tool while it exits 0 (`anchor_host_after`). For revdiff
that is `scripts/review/verdict-ask.sh`, which asks only where
`diff_tool_untouched` finds no note or only the preloaded ones returned as
seeded, and writes `approve` or `reject` for `diff.sh` to read as the Review
box choice, Esc going back into the review. The review's keys bind `Z` to quit,
and the box takes `Z` and `Q`, so `ZZ` and `ZQ` match an `edit` review's
chords. An `edit` review's reject
status is 1, so `:cq` rejects as it aborts a git commit, and an editor exiting
otherwise non-zero halts as before (DIFF-14, DIFF-44 amended). DIFF-42's chat question now follows the pane's, for a
close the pane couldn't read (`tests/review-diff.test.sh`,
`tests/review-host.test.sh`).

### 2026-11-11 — Link a stack as one GitHub stack (STACK-07, STACK-08; STACK-06 amended)

STATUS.md updated: +2 IDs, both Covered, 376 → 378. GitHub holds stacked PRs
as their own object, which chained targets don't create. `stack.sh show` reads
each PR's `stack` over GraphQL for a one-line, well-targeted stack of two or
more and reports `NATIVE_STACK` (`linked`, `unlinked`, or `no-gh-stack` when
`gh stack --version` fails), and omits it on a host whose schema has no stacks
(STACK-07). `stack.sh link` refuses GitLab, a failed fetch, a single CR, a
fork, a mis-targeted CR, a host without stacks, and a missing extension; exits
66 with `CONFIRM_OTHERS` before taking in someone else's PR; runs
`gh stack link --base <default> <numbers>`; and reads the stack back to report
`NATIVE_STACK_NUMBER`, or `LINK=unchanged` for a linked stack (STACK-08) —
`tests/stack.test.sh`.

### 2026-11-10 — Name the issue tracking each gap (#144)

STATUS.md updated: no status changes. Every Partial row now names #179, which
carries the 33 Partial gaps into 3.0, and the SANITIZE rows name #153, moved to
2.1. A spec-req pass over the requirements added since the 2.0 reconcile
(PREPARE-04, 24..26, REVIEW-37, COMMIT-26..29, READY, REBASE, STACK, DIFF-13)
found one conflict: PREPARE-26 gave "retargeting an open CR is the forge's to
do" as its reason, where STACK-04 retargets one. PREPARE-26 now names
`/anchor:stack on` as the way to move the CR, and `prepare-review.sh`'s refusal
says so (`tests/prepare-review.test.sh`).

### 2026-11-10 — A stack skill (STACK-01..06)

STATUS.md updated: +6 IDs, all Covered, 370 → 376. `/anchor:stack` shows a
stack of CRs as a tree with each one's state, cuts the next branch on top of
the current one, moves a branch onto another CR (retargeting its CR, then
rebasing through `/anchor:rebase`), and reviews the stack bottom up. It shares
`scripts/lib/stack.sh` with the rebase, and flags the CR a stacked branch opened
against the default branch, whose diff repeats every commit below it.

### 2026-11-10 — A rebase skill (REBASE-01..08, PREPARE-04 amended)

STATUS.md updated: +8 IDs, all Covered, 362 → 370. `/anchor:rebase` carries
the rebase `prepare-review` ran inline, and `prepare-review` now chains into it.
It cascades a stack bottom-up, and runs every git step, the force-push
included, inside `scripts/rebase.sh`. The push is leased on the commit the
script read, since its fetch would otherwise make a bare `--force-with-lease`
accept whatever it brought in. `/anchor:merge` routes a CR that is behind or
conflicts to it (MERGE-05).

### 2026-11-09 — Stacked CRs, and a ready skill (PREPARE-24..26, REVIEW-37, COMMIT-28, COMMIT-29, READY-01..05)

STATUS.md updated: +11 IDs, all Covered, 351 → 362. A branch stacked on another
open CR is measured against that CR's branch by `prepare-review` and by a no-CR
`/anchor:review` (the stacked half of
[#34](https://github.com/chris-peterson/anchor/issues/34)), a never-pushed
branch counts as unpushed only what no origin ref holds, and `/anchor:ready`
takes a draft CR out of draft on its own. A branch whose upstream is another
branch's pushes under its own name
([#165](https://github.com/chris-peterson/anchor/issues/165)).

### 2026-11-09 — Commit without pushing, and gate a force-push on a new commit (COMMIT-26, COMMIT-27)

STATUS.md updated: +2 IDs (COMMIT-26, COMMIT-27, both Covered), 349 → 351;
COMMIT-11 and COMMIT-18 amended. `commit.sh --no-push` commits and reports
`PUSHED=held`, and `--force-with-lease` outside an amend needs
`--rewritten-history` ([#170](https://github.com/chris-peterson/anchor/issues/170),
from the session in [#133](https://github.com/chris-peterson/anchor/issues/133)).

### 2026-11-09 — Write an approved edit back to the draft file (DIFF-13 amended; CONFIRM-06 Partial → Covered)

STATUS.md updated: no IDs added, 349 total; 304 → 305 Covered, 34 → 33 Partial. An approved `edit` review that changed the text writes it over the artifact file the caller named (`files_right`, `message_file`), an approval given in `diff` after a switch included, and every other outcome leaves the file byte for byte as drafted; a failed write is `no-verdict` `write-failed` (`scripts/review/modes/edit.sh` `editor_write_back`, `tests/review-edit.test.sh`). The four authoring skills write from the draft file without copying out of `editedFields`. Only DIFF-13 and CONFIRM-06 were read against the code in this refresh.

### 2026-11-09 — Every diff review runs revdiff (#169)

STATUS.md updated: -1 ID (DIFF-18 retired), 350 → 349, 305 → 304 Covered. Every `diff` review resolves to revdiff with no key read, an `anchor.diff.tool` or `diff.tool` naming another viewer gets one line saying it is ignored, and a missing or too-old revdiff stops the review before it opens. CONFIG-15a, DIFF-11, DIFF-20, DIFF-33, DIFF-35, DIFF-39, DIFF-48, UX-07, and UX-08 reworded, all still Covered. `scripts/review/tools/difftool.sh`, `scripts/lib/review-difftool.sh`, and `tests/review-difftool.test.sh` are removed; #171 decides whether a difftool returns. Only the changed IDs were read against the code in this refresh.

### 2026-11-09 — Coverage refresh (spec-status)

STATUS.md updated: 3 Contradicts → Covered (REVIEW-27, DIFF-04, CONFIG-15a, by rewording the spec to the code); 9 Covered → Partial from a full forward pass, 6 of them then fixed (REVIEW-17, CONFIRM-08, UX-10, DIFF-44, DIFF-47 back to Covered; FORGE-13 still Partial), with FEEDBACK-02, COMMIT-05, DIFF-16 new Partials; 4 Partial → Covered (UX-02, UX-07, DIFF-24, CONFIG-15); then FEEDBACK-02, COMMIT-05, FORGE-13, DIFF-16 fixed and Covered; 298 → 305 Covered.

### 2026-11-06 — Write a CR description only to this branch's CR, after backing it up (PREPARE-23, FORGE-13)

STATUS.md updated: +2 IDs (PREPARE-23, FORGE-13, both Covered), 348 → 350. A `--write --cr <n>` for a number guessed before `--open` returned overwrote another author's MR; the write now checks the CR's source branch and saves the description it replaces, and `scripts/forge-backup.sh` saves an issue, CR, or milestone before any other edit. Only PREPARE-23 and FORGE-13 were read against the code in this refresh.

### 2026-11-05 — Write the description and its Review status in one script call (PREPARE-20, CONFIRM-17 amended)

STATUS.md updated: no IDs added, 348 total. `scripts/prepare-review.sh --write` puts the section back on a copy of the approved draft and writes it, replacing `review-status.sh carry` and the skill's raw `gh pr edit` / `glab api` PUT. Only PREPARE-20 and CONFIRM-17 were read against the code in this refresh.

### 2026-11-05 — Coverage refresh (spec-status)

STATUS.md updated: +1 ID (DIFF-48, Covered), 348 total; UX-09 and REVIEW-20 amended. Only the changed IDs were read against the code in this refresh.

### 2026-11-02 — Review a branch before its CR opens (REVIEW-36, PREPARE-22; REVIEW-02, PREPARE-20, COMMIT-25 amended)

STATUS.md updated: +2 IDs (REVIEW-36, PREPARE-22, both Covered), 345 → 347. Only REVIEW-02, 36, PREPARE-20, 22 and COMMIT-25 were read against the code in this refresh.

### 2026-11-02 — Read the change while the agents examine it (REVIEW-35; REVIEW-20, 23, 31..33, MERGE-19 amended)

STATUS.md updated: +1 ID (REVIEW-35, Covered), 344 → 345; REVIEW-05 Partial → Covered, its gap closed by the first round's read pass; the Coverage line's total corrected to the table's sum (it read one Covered short). Only REVIEW-05, 20, 23, 31..33, 35 and MERGE-19 were read against the code in this refresh.

### 2026-10-29 — Coverage refresh (spec-status)

STATUS.md updated: 7 statuses moved (REVIEW-05, REVIEW-06, DIFF-03, CONFIG-05, FORGE-03 Covered → Partial; REVIEW-27 Covered → Contradicts; DIFF-04, CONFIG-15a Partial → Contradicts), 3 needs-decision flagged, plugin version 1.15.2 → 1.18.1.

### 2026-10-28 — Keep a revdiff edit, and relaunch a review in the editor (DIFF-45, DIFF-46)

STATUS.md updated: +2 IDs (DIFF-45, DIFF-46, Covered), 339 → 341.

A `--files` review in revdiff runs in a scratch repo, and an edit made there
with `e` was deleted with it. `scripts/review/tools/revdiff.sh`
(`diff_tool_edited`) writes it over the draft and returns it as `editedFields`,
and `scripts/review/modes/diff.sh` reads an Accept of an edited draft as
`changes-requested`. A review carrying a draft offers "Relaunch in <editor>" in
its Verdict section (`scripts/lib/verdict.sh`), which starts the review over in
`edit` mode with the other notes in the buffer (`diff_relaunch`)
(`tests/review-diff.test.sh`). Only the new IDs were read against the code in
this refresh.

### 2026-10-28 — Record each commit's review rounds on the CR (REVIEW-31..33, COMMIT-25, MERGE-19, PREPARE-20, CONFIRM-17)

STATUS.md updated: +7 IDs (REVIEW-31, REVIEW-32, REVIEW-33, COMMIT-25,
MERGE-19, PREPARE-20, CONFIRM-17, Covered), 332 → 339.

The round ledger lived in the session, so a review of one new commit on top of
others left nothing saying which of the others had never been reviewed. The
user's own CR now carries a Review status section (`scripts/lib/review-status.sh`)
that `scripts/review-status.sh record` updates after a finished self-review round
and after `/anchor:commit` pushes a reviewed commit. `scripts/review-cr.sh`
reports the unreviewed commits so a self-review starts from the oldest one,
`scripts/merge-gates.sh` asks before landing any, and `scripts/prepare-review.sh`
sets the section aside while the description is redrafted. A push of existing
commits (`/anchor:commit` push-existing) records nothing. Only the new IDs were
read against the code in this refresh.

### 2026-10-28 — Name a reviewed file for the object it edits (DIFF-13a, DIFF-43)

STATUS.md updated: no new IDs, 332 held; DIFF-13a and DIFF-43 amended.

A `--files` review in revdiff showed the draft's temp name
(`cr-desc-draft.a1B2c3.md`), so nothing on screen said which CR or issue was
being edited. `scripts/review-diff.sh --files` takes `--name <ref>`, which names
the file in revdiff and the `edit` buffer; `scripts/prepare-review.sh` reports
`CR_REFERENCE`, and the prepare-review, issue, and release launch blocks pass
it (`tests/review-diff.test.sh`, `tests/review-edit.test.sh`,
`tests/prepare-review.test.sh`). A difftool review still opens the temp paths.

### 2026-10-28 — Decide each item before reviewing the whole change (REVIEW-19, 20, 24)

STATUS.md updated: no new IDs, 332 held; REVIEW-19, REVIEW-20, REVIEW-24 amended.

A round opened one revdiff view from the merge base, so on a large CR each
item's note sat inside the CR's whole diff and a fix was hard to tell from the
change it commented on. The round now opens twice: an items pass from the CR
head holding only the drafts, then a whole pass from the merge base with the
kept fixes in it (`scripts/review-round.sh` `seed --pass`, `ROUND_FROM`).
Every item's fix is drafted so the items pass has a hunk to decide; a dropped
draft is reverted. A line note in a file the pass doesn't change goes to the
table rather than being refused, `read` folds a reviewer's own edit into the
recorded tree so the next pass seeds over it, and `finish` records both passes'
answers, a drop in the whole pass overriding a keep
(`tests/review-round.test.sh` "two passes"). Another round is recommended when
the round kept a critical fix. Only the changed IDs were read against the code
in this refresh.

### 2026-10-27 — Choose the verdict in the review (DIFF-42..44, CONFIRM-16)

STATUS.md updated: +4 IDs (DIFF-42, DIFF-43, DIFF-44, CONFIRM-16, Covered), 328 → 332;
DIFF-14 and DIFF-39 amended for edit mode's reject (exit 2) and switch (exit 3);
DIFF-40, CONFIG-21, CONFIRM-12, 13, 15 and the verdict table amended,
`rejected` added to the contract.

revdiff exits 0 for `q` with no notes and for `Q`, which discards them, and its
owner declined a distinct abort status (umputun/revdiff#412), so a quit can't
say whether the reviewer approved. The verdict is now a note on the context
file's Verdict section (`scripts/lib/verdict.sh`), read by
`scripts/review/tools/revdiff.sh`; a review that chose nothing is asked about,
and `Q` is unbound. A `--files` review leaves revdiff's compare mode, which
refuses `--only` and `--annotations`, for a scratch repo, so it gets the context
file too. A batch across repos names each item's repo in its path
(`scripts/batch-edit.sh`). Only these three and the amended IDs were read
against the code in this refresh.

### 2026-10-23 — Notes on the agent's own changes (UX-12, COMMIT-23, COMMIT-24, REVIEW-30, DIFF-41)

A commit's review carries the agent's notes on the hunks a reader would ask
about, and a review round hands its kept items' reasons to that review, so the
commit message and CR description keep only what stays true. A first commit is
reviewed against the empty tree. Only these five were read against the code in
this refresh.

### 2026-10-22 — Say how to work a review, and switch an edit to a diff (DIFF-38..40, REVIEW-27, CONFIG-21)

STATUS.md updated: +3 IDs (DIFF-39, DIFF-40, CONFIG-21, Covered), 320 → 323;
DIFF-38 and REVIEW-27 amended.

A size stack heads each row with a context line rather than an `@@` heading, and
a review with one size draws its counts with no label
(`scripts/lib/size-stack.sh`). A first review round draws the CR's size alone,
coloured, since its fixes are still proposals (`scripts/review-round.sh`
`seed`). What quitting does is boxed wherever a review states it: revdiff's
`(context).md`, a review round's and a batch's table, and an editor buffer
(`scripts/lib/callout.sh`). Each puts the keys the review tool maps in that box
(`scripts/lib/hints.sh`), and `anchor.hints` turns them off. An editor quit with
status 2 hands the draft to the viewer (`scripts/review/modes/edit.sh`
`editor_annotate`). Only DIFF-38..40, REVIEW-27 and CONFIG-21 were read against
the code in this refresh.

### 2026-10-22 — Colour only the pass under review in a size stack (DIFF-38, REVIEW-27)

STATUS.md updated: no new IDs, 320 held; DIFF-38 and REVIEW-27 amended.

Every row of a stack was coloured alike, so the pass under review didn't stand
out from the history under it. `anchor_size_stack current` keeps the first row's
`@@` heading and `+`/`-` bars and draws each later row as uncoloured context
lines with signed counts, each under its own heading line (`scripts/lib/size-stack.sh`).
A reply review's `(context).md` (`scripts/review/tools/revdiff.sh`) and a review
round's table (`scripts/review-round.sh` `seed`) pass it; the offer of another
round (`sizes`) has no current pass and stays coloured throughout. Only DIFF-38
and REVIEW-27 were read against the code in this refresh.

### 2026-10-22 — Draw every review's size as bars, newest pass first (DIFF-38, REVIEW-27)

STATUS.md updated: no new IDs, 320 held; DIFF-38 and REVIEW-27 amended.

A first review gave its size as numbers and a reply review as bars, so the two
didn't read alike. Every review's size is now the same stack: one `change` row
on the first review (`scripts/review/tools/revdiff.sh` `revdiff_size`), and on a
reply `this round` on top, `after review N` below it, and `original change` at
the bottom (`scripts/review-diff.sh`). Review rounds take the same order
(`scripts/review-round.sh` `size_rows`, `seed`). Only DIFF-38 and REVIEW-27 were
read against the code in this refresh.

### 2026-10-22 — Catch a placeholder cut at its token's own parenthesis (PREPARE-10a1)

STATUS.md updated: no new IDs, 320 held; PREPARE-10a1 amended.

A bare `anchor:` placeholder ends at the first `)`, so a token like
`anchor_items_anchor() {` was cut to `anchor_items_anchor(`, still resolved to
one line, and `--expand` left ` {)` in #155's description. `--check` and
`--expand` now report it as `unbracketed` (`scripts/deep-links.sh`
`run_resolution`, `tests/deep-links.test.sh`). Only PREPARE-10a1 was read
against the code in this refresh.

### 2026-10-21 — Stack each pass's size as bars (DIFF-38, REVIEW-27)

STATUS.md updated: +1 ID (DIFF-38, Covered), 319 → 320; REVIEW-27 amended.

A reply review's context file gave the whole change's size alone, and review
rounds reported each round as a percent of the CR in the next-round question,
which had to be read and compared in the head. Both now draw the whole change
and each pass as bars on one scale (`scripts/lib/size-stack.sh`). A reply's
state carries the snapshots of the reviews before it (`earlier`), so every pass
since the first has a row; a round's ledger records the CR's own size so
`review-round.sh sizes` can draw it. Only DIFF-38 and REVIEW-27 were read
against the code in this refresh.

### 2026-10-21 — Show a lone context file without the tree (DIFF-36)

STATUS.md updated: no new IDs, 319 held; DIFF-36 amended.

revdiff replaces the file tree with an outline of headings when the review holds
one unchanged markdown file, and a reply round with nothing changed and every
answer in `(context).md` is that review: the reply's headings read as files.
The adapter sets `REVDIFF_NO_TREE` when the context file is all the tree would
hold (`scripts/review/tools/revdiff.sh` `diff_tool_command`,
`tests/review-reply.test.sh`). Only DIFF-36 was read against the code in this
refresh.

### 2026-10-21 — Keep notes on the code they concern (UX-09)

STATUS.md updated: no new IDs, 319 held; UX-09 amended.

The first workaround for revdiff's `]` skipping notes outside hunks moved every
off-hunk note onto the nearest changed line no other note held. In a demo round
that put a note about line 7, already on screen in the first hunk, on a change 23
lines away, and left a note about line 18 where `]` skips it once both changes
were taken. A note near a change now stays put, a whole-file note moves onto its
file's first change, and a note far from every change goes to `(context).md`
with an excerpt, answered on its row (`anchor_items_onto_hunks`,
`scripts/review-round.sh` `seed`/`read`, `scripts/review-reply.sh`). Only UX-09
was read against the code in this refresh.

### 2026-10-21 — Answer on the note, and reach every note with ] (REVIEW-21, CONFIRM-12, UX-09)

STATUS.md updated: no new IDs, 319 held; REVIEW-21, CONFIRM-12, UX-09 amended.

Dropping an item meant opening `(context).md` with `e` and deleting its row, and
deleting the note alone was asked about. A note is now the answer: deleting it,
or replacing it with `drop`, `ignore`, `leave`, or `no`, drops the item; `ok`,
`yes`, `apply`, or 👍 keeps it; anything else changes it. The answer is read
where the note sat, so one that lost its `#N` header still counts. A batch reads
the same words (`scripts/lib/item-review.sh` `answer`). Notes outside a hunk move
onto the nearest free changed line, since revdiff's `]` steps only through hunks
(`anchor_items_onto_hunks`). Only the changed IDs were read against the code in
this refresh.

### 2026-10-21 — Judge the review's candidates before they reach the reader (REVIEW-19, 20, 24, 28, 29)

STATUS.md updated: +2 IDs (REVIEW-28, REVIEW-29, Covered), 317 → 319;
REVIEW-19, REVIEW-20 amended.

A review that once returned a couple of findings was returning dozens: four
independent lenses fed every candidate into a note at every site it touched,
with three severities, no check that a candidate was confirmed, no memory of
what the user had dropped, and fixes that drew findings the next round. The
candidates now pass one judgment against a two-tier bar (critical or
suggestion) with a risk score and no quota; an item gets one note; only a
critical item's local fix is applied; a dropped item is settled for later
rounds; and the next-round offer defaults to stopping. Only the changed IDs
were read against the code in this refresh.

### 2026-10-21 — Say where the review opened, and open a batch of new items (UX-11, DIFF-21)

STATUS.md updated: +1 ID (UX-11, Covered), 316 → 317; DIFF-21 amended.

A batch of two issue comments and a new issue returned `empty-range` and never
opened: every item was a new file, and the empty-range check read tracked
changes only. Under `--untracked` a new file other than `(context).md` now
counts (`scripts/review-diff.sh` `range_empty`, `tests/review-diff.test.sh`).

A review in an iTerm2 split sits beside the session rather than over it, so a
user coming back to the session's pane had nothing there pointing at it. The
probe now reports `REVIEW_HOST`, and the manifest opens with where the review
is. Only the new ID was read against the code in this refresh.

### 2026-10-21 — The next-round question carries its own context (REVIEW-24)

STATUS.md updated: no new IDs, 316 held; REVIEW-24 amended.

The offer of another round read "Run round 2 on #23, scoped to the round 1
commit (7abe057)", with the trend as a markdown table the prompt showed as raw
pipes. A user answering after time on another tab had to scroll back to learn
the repo, the CR, and what round 1 had done. The offer now names all three and
what another round would do, and gives the trend a line per round. Only
REVIEW-24 was read against the code in this refresh.

### 2026-10-21 — A reply in an unchanged file is quoted (UX-10)

STATUS.md updated: +1 ID (UX-10, Covered), 315 → 316.

A reply round opened every file that held an answer, changed or not, and revdiff
shows a file with no diff in full: a question answered without a change put the
whole file back in front of the reviewer with the reply partway down. Only the
new ID was read against the code in this refresh.

### 2026-10-21 — A review table says what the review is (CONFIRM-15, REVIEW-27)

STATUS.md updated: +1 ID (CONFIRM-15, Covered), 314 → 315; REVIEW-27 amended.

A round's `(context).md` opened on "Round 1 on sextant #23" and the item table,
so a reviewer coming back to a tab they had left could not tell what repo it
was, what opened the review, what the file was, or what quitting would do. The
round's table now opens with what `/anchor:review` found, what quitting leads
to (a commit to approve, or posts drafted for approval), and the repo, branch,
and CR; a batch's table says what opened it and that it is the guide. REVIEW-27
numbers a round only from the second on. Only the changed IDs were read against
the code in this refresh.

### 2026-10-21 — The review launch ends the turn (DIFF-02)

STATUS.md updated: no new IDs, 314 held; DIFF-02 amended.

A session asked `/anchor:commit`'s branch question after launching the review.
The reviewer left comments and closed revdiff, but the background call's
completion queued behind the open `AskUserQuestion`, so the verdict reached the
session only after the user dismissed the question. DIFF-02 now requires the
launch to end the turn, with every question settled before it
(`guides/running-a-review.md`, "Launch in the background"). Every skill that
launches a review already asks its questions before the launch or after the
verdict; only DIFF-02 was read against the code in this refresh.

### 2026-10-20 — Notes on the line they concern (UX-09)

STATUS.md updated: +1 ID (UX-09, Covered), 313 → 314. Only the new ID was
read against the code in this refresh.

### 2026-10-20 — Re-review a changeset as a reply (DIFF-37)

STATUS.md updated: +1 ID (DIFF-37, Covered), 312 → 313. Only the new ID was
read against the code in this refresh.

### 2026-10-19 — Milestones in a batch, one item review for batches and rounds, the header in the tree (ISSUES-13, 14, CONFIRM-08, 14, DIFF-36)

STATUS.md updated: +4 IDs (ISSUES-13, ISSUES-14, CONFIRM-14, DIFF-36, Covered), 308 → 312.
CONFIRM-08 now rests on notes on `(context).md`: the `(description)` block it
cited is written by a revdiff fork, and released revdiff never writes one.
DIFF-13 reworded: a commit message's buffer is git's `COMMIT_EDITMSG` and the
context below the scissors is a comment in the artifact's format
(`scripts/review/modes/edit.sh`, `tests/review-edit.test.sh`).
ISSUES-13 and ISSUES-14 cite the cookbook's "Milestone create and edit", which
reaches this branch with the cookbook change. Only the new IDs were read against
the code in this refresh.

### 2026-10-16 — Review a batch of edits in revdiff (CONFIRM-10..13)

STATUS.md updated: +4 IDs (CONFIRM-10..13, Covered), 304 → 308. Only the new IDs
were read against the code in this refresh.

### 2026-10-16 — Closing keywords in CR descriptions (PREPARE-19)

STATUS.md updated: +1 ID (PREPARE-19, Covered), 303 → 304. Only the new ID was
read against the code in this refresh.

### 2026-10-15 — Review in rounds, decided in revdiff (REVIEW-05, 07, 16, 17, 19..27, DIFF-35)

STATUS.md updated: +8 IDs (REVIEW-20..27, DIFF-35, Covered), 295 → 303. The
requirement for posting self-review findings as threads was removed and the IDs
after it moved down one, so REVIEW-19 onward name the round-based flow; audit
entries below this one use the earlier numbering. REVIEW-05 returns to Covered,
since `/anchor:review` stops without revdiff rather than walking a chat floor.
Only the changed IDs were read against the code in this refresh.

### 2026-10-14 — Reconciliation rebased onto 1.18.1

STATUS.md updated: the 2026-10-01 reconciliation (280 IDs) merged with the IDs
main added since (COMMIT-10a, REVIEW-20, DIFF-13a, 20a, 25b, 25c, 34, FORGE-10..12,
UX-02a, 02b, CONFIRM-07..09), 280 → 295. The header on main read 294 while its
rows summed to 297; the counts here are summed from the rows. CONFIRM-01 and
CONFIRM-02 return to Covered, since `resolve-feedback` now commits each round
through one commit review (CONFIRM-09).

### 2026-10-12 — Show the text before it publishes (CONFIRM-06..09, COMMIT-10a, COMMIT-13)

STATUS.md updated: +4 IDs (CONFIRM-07, CONFIRM-08, CONFIRM-09, COMMIT-10a, Covered), 290 → 294; COMMIT-13 reworded to show the amended message; CONFIRM-06 moved to Partial on #148. Only the changed IDs were read against the code in this refresh.

### 2026-10-09 — agterm reviews open in place, and say what opened them (DIFF-13a, DIFF-25c, DIFF-34)

STATUS.md updated: +3 IDs (DIFF-13a, DIFF-25c, DIFF-34, Covered), 284 → 287. Only the changed IDs
were read against the code in this refresh.

### 2026-10-06 — Collated review findings (REVIEW-20)

STATUS.md updated: +1 ID (REVIEW-20, Covered), 283 → 284. Only the changed IDs
were read against the code in this refresh.

### 2026-10-05 — An agterm host, and a host of the user's own (DIFF-25, DIFF-25a, DIFF-25b)

STATUS.md updated: +1 ID (DIFF-25b, Covered), 282 → 283; DIFF-25 and DIFF-25a
evidence names the agterm overlay host. Only the changed IDs were read against
the code in this refresh.

### 2026-10-01 — Wrong-answer bugs (CI-01, MERGE-03, 07, 09, RELEASE-03, 03b, DIFF-16, 18, REVIEW-08)

STATUS.md updated: 9 Partial → Covered; 222 → 231 Covered, 47 → 38 Partial.

Each was a helper reporting a confident answer the facts didn't support: "no
pipeline" for a read that failed (#46), "mergeable" for a PR GitHub blocks on a
failing check, `bump-commit` for a one-line `on: release`, a configured editor
for git's compiled default, an approval for a difftool review whose edits git
had discarded. A failed read is now `unreachable`, terminal, and blocks the
merge; checked live against GitHub with a bad token. The forge preflight #46
also proposes is not part of this.

### 2026-10-01 — Commit what was reviewed (COMMIT-04, 04b, 04d, 05, 14, RULE-05, DIFF-22)

STATUS.md updated: 7 Partial → Covered; 215 → 222 Covered, 54 → 47 Partial.

COMMIT-04d now applies to the flow's first staging: the review restages the
flow's own fixes, and COMMIT-04e stops anything staged after it. COMMIT-04e
gains the hook clause: the scratch-index commit let a `pre-commit` hook's
`git add` land in the commit unreviewed (#79), so a commit whose tree differs
from the one built is kept local with exit 71.

### 2026-10-01 — Contradictions resolved (TARGET-07, TARGET-09, COMMIT-17, PREPARE-10b, PREPARE-14, RELEASE-04, DIFF-11, DIFF-17)

STATUS.md updated: 2 IDs retired (COMMIT-17, PREPARE-10b), 282 → 280; 5 Contradicts → Covered (TARGET-07, PREPARE-14, RELEASE-04, DIFF-11, DIFF-17), 1 Partial → Covered (TARGET-09); no Contradicts remain.

The five were spec text that had fallen behind the code, and each was reworded to
what the code does. COMMIT-17 guarded a hook match on a heredoc'd message body,
which the file-based commit removed; PREPARE-10b fixed when placeholders expand,
which is a detail of opening the CR, and PREPARE-10 now states the outcome.
TARGET-09 closed in code: `scripts/deep-links.sh` takes `--repo` and
`scripts/mark-ready.sh` refuses an empty one.

### 2026-10-01 — Coverage refresh (spec-status)

STATUS.md updated: 45 Covered → Partial, 5 Covered → Contradicts (COMMIT-17, PREPARE-10b, PREPARE-14, DIFF-11, DIFF-17); 259 → 209 Covered, 10 → 55 Partial, 2 → 7 Contradicts; 5 needs-decision flagged. Every ID was read against the code in a full spec-sync; each row's gaps are under its Notes.

### 2026-10-01 — Commit what was reviewed (COMMIT-04e)

STATUS.md updated: +1 ID (COMMIT-04e, Covered), 281 → 282; DIFF-33's evidence
names the difftool limit as the verdict read from the working tree. Only the
changed IDs were read against the code in this refresh.

### 2026-09-30 — Partly staged commits (COMMIT-04d, DIFF-33)

STATUS.md updated: +2 IDs (COMMIT-04d, DIFF-33, Covered), 279 → 281; COMMIT-04b's
evidence now names the scratch-index commit; plugin version 1.14.0 → 1.15.2.
Only the changed IDs were read against the code in this refresh.

### 2026-09-29 — Merge through two helpers (MERGE-18)

STATUS.md updated: +1 ID (MERGE-18, Covered), 278 → 279.

A merge is terse and repeatable when its facts come from scripts: every run
makes the same two calls and shows the user the gate table and the prompts, not
the commands behind them. `scripts/merge-gates.sh` reads the CR, the checkout,
the gates, and the method; `scripts/merge.sh` merges guarded on the head SHA,
announces, and cleans up. The skill's three confirmations go through
`AskUserQuestion`.

### 2026-09-28 — Superseded pipeline watches and abbreviated shas (CI-15, CI-16)

STATUS.md updated: +2 IDs (CI-15, CI-16, Covered), 276 → 278.

The v1.15.0 release ran two watches on one commit: the one `/anchor:commit`
started on the notes push, and the one on the dispatched Release run. The
second was given `--sha 5a5a0b3` and reported `none` for a run that had
passed, because GitHub's `head_sha` filter matches the full sha only. CI-16
resolves the sha first. CI-15 settles which watch speaks: the newer pipeline,
with the older watch stopped. The watch procedure the skills each restated
moved into `guides/watching-a-pipeline.md` with it.

### 2026-09-28 — Chat feedback while a review is open (DIFF-32)

STATUS.md updated: +1 ID (DIFF-32, Covered), 275 → 276.

A review runs as a background call, so the user can still type in chat while it
is on screen, and nothing said what that feedback does to the open review.
Closing the review from the chat side risks losing what the reviewer has written
in it, so DIFF-32 leaves it open, halts, and asks for a second review once both
sets of feedback are applied. The review loop the five skills each restated
(probe, background launch, verdict mapping) moved into
`guides/running-a-review.md` with it, so the skills keep only their own
arguments, manifest, and what `approved` leads to.

### 2026-09-23 — Sanitizing what publishes, and one key shape (SANITIZE, CONFIG-16..20)

STATUS.md updated: +16 IDs (SANITIZE-01..11 Missing, CONFIG-16..20 Covered),
259 → 275.

A `/anchor:prepare-review` run put `gitlab.getty.cloud` in the Validation section
of [pwsh-gitlab#167](https://github.com/chris-peterson/pwsh-gitlab/pull/167), a
public GitHub PR. The hostname came from session context rather than from the
diff, which is the shape of the problem: the system drafts from whatever the
session holds, and a session working one repo routinely holds another's
hostnames, paths, and credentials. SANITIZE puts detection ahead of the CONFIRM
gate so the text the user approves is the text that publishes — deterministic
findings in a script, the replacement in the skill, shape-preserving placeholders
rather than prose, and a question where the replacement is not clear.

Writing the `deny` / `allow` keys exposed that there was nowhere in the key space
to say *at this destination*, the qualifier being a camelCase prefix on some
settings and a subsection on others. CONFIG-16..20 settle it on one rule and
carry the old names forward; the term is *qualifier* rather than *scope* because
`git config --show-scope` already means the local / global / system layer.
SANITIZE stays Missing — nothing detects yet.

The rework breaks existing configuration rather than shimming it. The `mr` / `pr`
keys are what settled that: they overrode the CR rules alone, where a forge
qualifier now covers every artifact published to that forge, so carrying one to
the other would apply a rule written for CR descriptions to commits and release
notes as well. A rename that does not preserve meaning is not one to perform on
the user's behalf, so every superseded name is reported and left alone.

### 2026-09-16 — Full spec-sync, and an approving reviewer's comment can direct the follow-up (DIFF-31)

STATUS.md updated: +1 ID (DIFF-31, Covered), 258 → 259; 9 Covered → Partial
(TARGET-03, TARGET-06, COMMIT-04b, RELEASE-03b, UX-02, DIFF-20, CONFIG-15,
CONFIG-15a, CONFIG-15b), 2 Covered → Contradicts (TARGET-07, RELEASE-04);
plugin version 1.12.0 → 1.14.0.

The header count had been reading 4 short of both the category table and the
spec's own inventory; the table and the spec agreed, so the header was the one
that moved.

DIFF-08 settled what a `changes-requested` verdict's comments mean and left the
approved case unstated, so a reviewer who signed off and asked for an issue got
their remark printed. The four skills that read the contract now carry it out.

### 2026-09-03 — The approval says where it lands (ISSUES-12)

STATUS.md updated: +1 ID (ISSUES-12, Covered), 252 → 253.

The drafted issue reached the user headed by `Labels: bug · Milestone: 1.14`,
which is the least of what they need to decide: a repo name never appeared, and
an issue filed against a resolved target repo looked identical to one filed
against the cwd. The presentation now opens with the destination as a link — the
project's issue list on a create, the issue itself on an update — and the title
sits above the metadata rather than under it.

### 2026-09-02 — The lifecycle facts a sibling can act on (EVENTS-01..17)

STATUS.md updated: +17 IDs (EVENTS-01..17, all Covered), −2 IDs
(MERGE-16, RELEASE-20 removed), 237 → 252.

The plugin already announced two facts and the category covering them did not
exist, so the contract behind them lived only in `scripts/announce.sh`'s header
and the manifest block it validates against. EVENTS now states it, and the key
set grew from the two CR-creation facts to the seven a consumer needs to follow
a change from filed to shipped: `issue.created`, `commit.pushed`, `cr.ready`,
`cr.merged`, and `release.created` join them.

Three of the five changed something beyond declaring a key.

`commit.pushed` needed an address, and nothing in the plugin derived one from
`origin` — `deep-links.sh` builds line anchors from a CR URL it is handed.
`scripts/lib/forge-url.sh` is that resolver, over the remote shapes a clone can
carry, and it drops credentials from a remote cloned with a token in it rather
than announcing them.

`cr.ready` names a transition, which meant finding every path that clears a draft
flag. There were two, reached from opposite directions: the self-review handoff
in `/anchor:review`, where the author is done and wants eyes on the change, and
`/anchor:merge`'s draft gate, where they are landing one that never left draft.
Both now call `scripts/mark-ready.sh`, which reads the flag itself — it flips
live, and a run announcing a transition that had already happened would report
one that did not.

`cr.merged` and `release.created` read their fields back from the forge rather
than from what the run knows. A merge time assembled locally records when anchor
heard rather than when the merge happened, and on the CI-owned release models the
workflow derives the version, so the release this run recommended is not
necessarily the one that published.

MERGE-16 and RELEASE-20 are gone with them. Each required a `tack` CLI call —
`tack done` plus `tack deliverable` after a merge, `tack link add` after a
release — which is the same fact `cr.merged` and `release.created` now carry, on
a path that does not name the consumer. `anchor` calls nothing of tack's and
declares no dependency on it; a plugin that wants the facts subscribes. The
capability the two requirements described is covered by EVENTS-13..16, and the
composition runs through the shared session rather than through either plugin's
CLI.

### 2026-08-31 — The review's second axis is a tool, and it is called one (CONFIG-15a, PREPARE-10a1, 13a)

STATUS.md updated: +2 IDs (PREPARE-10a1, 13a, both Covered), 235 → 237.

The half of a review the user picks was named `backend` in the report keys, in
the config keys, in the adapter directory, and in the prose around all three —
while every sentence explaining it reached for the word *tool*, because that is
what it is. `REVIEW_BACKEND` named `hx`; `anchor.diff.backend` named `revdiff`.
The keys now say `REVIEW_TOOL` and `anchor.{edit,diff}.tool`, the adapters live
under `scripts/review/tools/`, and the contract field is `tool`. The keys were
unreleased, so nothing carries the old spelling forward. The probe reports the
two answers together and the two sources after them, rather than interleaving
each axis with where it came from.

Two defects in the placeholder work surfaced while drafting this change's own
description with it. `stray_anchors` matched `anchor:` anywhere in the draft, so
a sentence naming `/anchor:prepare-review` was reported as broken placeholder
markup — a check finding fault in prose the author meant (PREPARE-10a1). And
`CURRENT_DESC_PATH` was an empty *string* wherever no CR was open, which the CR
opening last made the usual case; the review wrapper takes a pair of paths, so
the description review exited on a usage error instead of opening (PREPARE-13a).
The baseline is an empty file now, the way `release-recon.sh` has always supplied
the notes baseline.

A third surfaced the same way, pointing this description's own Review guide at a
regex line: `awk -v tok=` processes escapes in the assignment, so a token
carrying a backslash arrived with it stripped, matched nothing, and reported as
`unchanged` — the one diagnosis that sends the author hunting for a line already
in front of them. The token reaches the matcher through the environment now
(PREPARE-10).

### 2026-08-31 — The CR opens after the description is approved (PREPARE-03, 10a, 10b, 15a)

STATUS.md updated: +3 IDs (PREPARE-10a, 10b, 15a, all Covered; PREPARE-03,
10 and 15 rewritten), 232 → 235.

`prepare-review` opened the draft CR during recon because the Review guide's
deep links need the CR's URL, and the anchor cannot be computed before the CR
exists. That ordering cost twice: the author watched a `--fill` description —
the commit body — land under their name minutes before the real one replaced it,
and any later sweep over the links needed them in the loop again.

Placeholders break the dependency. A bullet's destination names a path and a
distinctive token from the target line, and resolving that token to a line needs
only `<base>...HEAD` — no URL. So the description is complete and checkable
before the forge holds anything, the author reviews it, and only then does
`--open` create the draft carrying their approved text. Expansion into anchors
follows, against the URL that just came back, with no further approval to ask
for: the text they signed off on is unchanged and the links were resolved before
they read it.

Removing the hand-read line number is the second half, and the one the issue was
filed for (#40). The prefix was already derived and exact; the `R<n>` appended to
it was read off the diff, and a wrong one still resolves — the forge scrolls to a
line the bullet is not describing, which nothing about the rendered link reveals.
Seven of thirteen links in one description had drifted. PREPARE-10a is the rule
that keeps resolution from reintroducing the same failure quietly: several
matching lines, or none, halts with the candidates rather than taking the first
or reducing to a file-level link.

PREPARE-15 becomes the placeholder check, which needs no CR and so runs before
the review; PREPARE-15a keeps `--verify` as the backstop for descriptions that
predate the convention, and closes the hole all four of its checks shared — each
questioned an anchor's *number* and took its *shape* as given, so
`…#<hash>#L743`, the shape a reflex `#L<n>` produces, returned zero suspects.

### 2026-08-31 — git's difftool becomes a backend, graded on what the reviewer wrote (DIFF-18, UX-08)

STATUS.md updated: +1 ID (UX-08, Covered), 231 → 232; DIFF-18 rewritten.

DIFF-18 kept git's difftool off the menu because it speaks no contract: a
changeset on screen with no verdict behind it ends in "you saw it, approve?".
That reasoning only covers a difftool used for *reading*. A reviewer can write
through one — `--dir-diff` symlinks the working-tree side — and a write is an act
where reading is not, which is the same signal the editor mode had just been
rebuilt on. So the tool now opens, `diff.tool` is honored as the mirror of
`edit` falling through to `core.editor`, and the verdict is read from the files:
anchor snapshots them before launching, and each one the reviewer changed comes
back carrying the diff of what they wrote.

That removes the marker convention the idea seemed to need. A reviewer types a
fix into the code, or a question in whatever comment syntax the file already
uses, or a `TODO:` — all one signal, and UX-08 makes reading it the model's job:
keep the fixes, answer the questions, and take their comment lines out before
committing, verified against the touched files rather than trusted, since a
question left behind reaches the default branch.

### 2026-08-31 — Mode and backend are two axes, and one adapter per mode (CONFIG-15, CONFIG-15a, CONFIG-15b, DIFF-03, DIFF-11, DIFF-17)

STATUS.md updated: +1 ID (CONFIG-15b, Covered), 230 → 231; CONFIG-15 and
CONFIG-15a rewritten, DIFF-03, DIFF-11 and DIFF-17 amended.

`anchor.reviewBackend` took `editor` or `revdiff`, which are not the same kind of
thing: one names the shape a review takes, the other a program. The conflation
cost two things. There was nowhere to say *which* viewer, so a second diff tool
had no key to be selected by. And the editor's own name had to ride a parallel
set of report fields — `REVIEW_EDITOR`, `REVIEW_EDITOR_SOURCE`,
`REVIEW_EDITOR_AVAILABLE` — restating on a second axis what `REVIEW_BACKEND`
already answered for viewers.

The two questions are now asked separately, and only one of them is the user's.
The **mode** has no key: which shape fits is a property of the review, so the
subject answers it and a key could only ask for the shape that does not fit. The
**tool** is where preference belongs, one symmetric key per mode —
`anchor.edit.backend` above git's chain, `anchor.diff.backend` above revdiff. The
probe reports one mode axis and one backend axis, so `REVIEW_BACKEND` names `hx`
in edit mode and `revdiff` in diff mode rather than naming an adapter, and the
editor-only keys are gone. Substitution follows the split: a mode gives way to a
mode, a viewer to a viewer, and neither crosses. The superseded key is reported
as doing nothing, naming the two that replaced it.

The adapters follow the same seam. `review/<mode>.sh` owns what every tool in
that mode needs alike — finding the binary, putting a terminal up, seeding the
header, shaping the result — and `review/tools/<tool>.sh` owns only that
tool's invocation, output parsing, and exit-status mapping. A second viewer is a
file beside revdiff's rather than a second copy of the mode.

### 2026-08-31 — The subject picks the backend, not the skill (CONFIG-15, CONFIG-15a)

STATUS.md updated: +1 ID (CONFIG-15a, Covered), 229 → 230; CONFIG-15 amended.

The default was a list of skill names: `prepare-review`, `issue` and `release`
got the editor, everything else the diff viewer. That answered for the artifact
a skill usually drafts rather than the review in front of it, and the same skill
draws both shapes — `/anchor:issue` files a body from nothing and also revises
one that exists, and a description re-opened after `changes-requested` is a
revision of the draft the reviewer already graded. One question replaces the
list: has this review got a diff to show? A single file with no prior version has
none, and the viewer would mark every line of it as added; anything else has real
hunks, which is what per-hunk annotation is for. A git range always names a base,
so it lands on the viewer without a special case.

CONFIG-15a follows from where the answer now comes from. The pre-launch probe
resolved from the skill name alone, which was enough while the skill decided; a
subject-driven default makes a bare probe answer for a review nobody is about to
open, so the consumers pass the mode and both paths.

### 2026-08-31 — The save is the verdict (DIFF-14)

STATUS.md updated: no new IDs, 229 held; DIFF-14 amended.

Emptying the buffer was the only way to stop a flow from inside the editor, and
the gesture is both awkward to perform and easy to perform by accident — the
abort a reviewer reached for most often was the one they never meant. Quitting,
meanwhile, approved: an editor left open behind another window and closed hours
later graded the draft as read. The save now answers for both. It costs the same
keystroke as a quit, it is an act rather than the absence of one, and it is read
from the buffer rather than from how the editor left — so a draft saved into a
pane that was then closed is still the reviewer's answer, where the exit status
alone had thrown it away.

### 2026-08-31 — The backlog gets its own skill name and prefix (BACKLOG-01..06)

STATUS.md updated: no new IDs, 229 held; the survey's six moved from
ISSUES-07..12 to BACKLOG-01..06 and the triage five from ISSUES-13..17 to
ISSUES-07..11. **The old numbers are reused, not retired** — an ISSUES-09 cited
in an entry below this one is the ranking rule, not the milestone rule.

`/anchor:issues` sat one letter from `/anchor:issue`, so the skill that reads and
the skill that writes were told apart by a plural. The survey is `/anchor:backlog`
now, and SPEC.md splits along the same line: ISSUES is what authoring one issue
does, BACKLOG is the backlog it lands in — survey today, and whatever grooming
and sequencing land there next.

### 2026-08-30 — An editor that never answered says so (DIFF-14)

STATUS.md updated: no new IDs, 229 held; DIFF-14 amended.

Closing the review pane rather than quitting the editor reported "the editor
exited 125" — a status the editor never returned, since it was still running
when its terminal went away. 125 also stood for two other causes, so the number
could not have been read even by someone who knew what it meant. The three now
come back named (`pane-closed`, `no-pane`, `no-host`), and a pane taken down
mid-edit is reported as re-openable: the tool works, the draft is intact, and
walking the fallback ladder there would hand the user a chat walkthrough of
something their editor was about to show them. The diff viewer had the same gap
one file over — its own `absent` / `no-host` were named, but a closed pane
reached it as the split runner's number — so both adapters answer alike.

### 2026-08-30 — The editor rung a terminal host picks, and the key that would pick it (DIFF-13, DIFF-16, DIFF-24, UX-07)

STATUS.md updated: no new IDs, 229 held; DIFF-13, DIFF-16, DIFF-24 and UX-07
amended.

DIFF-16 put a blocking VS Code above git's compiled default because `vi` needed
a terminal nothing was putting up. Two days later DIFF-25 gave anchor a terminal
to put up — a tmux popup, a split of the calling iTerm2 session, labelled and
focused — and the ordering was never revisited, so a user who configured nothing
got a GUI window behind their terminal on a machine where `git commit` opens an
editor in the pane they are already looking at. The rung now turns on whether a
terminal can be hosted, and the GUI editor is what answers when none can.

UX-07 grew the other half of that: the ladder is invisible from inside the tool
it lands on, so the launch names the key that would settle it — for the
defaulted half only, which retires the hint as soon as the user sets one.

DIFF-13's buffer takes the artifact's own extension. Three of the four artifacts
are markdown and the buffer carried no extension at all, so an editor opened
them as plain text with no way to reach its markdown preview.

### 2026-08-29 — Review-launch manifest and the push's CR link (spec-status)

STATUS.md updated: +2 IDs (UX-07, RULE-04a Covered), 227 → 229. UX-07 requires the launch message to carry a manifest of what is under review, which reverses the "don't announce the launch" line the five launch blocks carried: the tool shows one file at a time, so the set was the one thing nothing put in front of the reviewer. RULE-04a rules out the CR-creation URL a push prints, after a session offered it in place of `/anchor:prepare-review`.

### 2026-08-29 — Coverage refresh (spec-status)

STATUS.md updated: +1 ID (DIFF-30 Covered), 226 → 227; plugin version 1.9.0 → 1.9.1. DIFF-30 requires the split to take the input focus: iTerm2 creates a scripted split without selecting it, so the review drew in a pane the keyboard never reached. DIFF-26 gains the working directory, since the pane starts wherever iTerm2 stands and re-resolves the refs there.

### 2026-08-28 — Coverage refresh (spec-status)

STATUS.md updated: +1 ID (DIFF-29 Covered), 225 → 226; plugin version 1.8.0 → 1.9.0. DIFF-29 requires the split to carry the calling session's tab label, since the pane opens focused and a tab drawn from a session with no label of its own goes blank for the length of the review.

### 2026-08-27 — Coverage refresh (spec-status)

STATUS.md updated: +5 IDs (DIFF-24 Partial, DIFF-25..28 Covered), 220 → 225; plugin version 1.7.0 → 1.8.0. DIFF-24 requires the backend probe to run under the skill the launch uses and the consumer to name the tool it opens; `prepare-review` and `commit` do not yet meet it. DIFF-25..28 move both review backends onto one split runner: the review opens in a split of the calling session rather than a window, carries the caller's environment into it, drives revdiff directly instead of through that plugin's launcher, and waits on the reviewer without an elapsed-time cap.

### 2026-08-26 — Coverage refresh (spec-status)

STATUS.md updated: -1 ID (TARGET-08 retired, TARGET-09/10 renumbered to 08/09),
209 → 208. Worktree isolation left the plugin, so the requirement that a write
flow against a non-cwd repo run in a dedicated worktree has no subject.

### 2026-08-25 — Coverage refresh (spec-status)

STATUS.md updated: coverage unchanged (209 Covered); DIFF-16 amended.

The compiled-default rung is now read with a pinned `TERM` and with the
environment's own editors unset. git names no editor at all on a dumb terminal,
which is every CI step and every agent harness without a controlling TTY, so the
rung DIFF-16 added resolved to nothing exactly where it was meant to matter —
`scripts/lib/review-editor.sh` (`anchor_editor_resolve`),
`tests/review-edit.test.sh` (the resolve chain, run under both `TERM` states).

### 2026-08-25 — The editor takes the drafted documents (DIFF-23, DIFF-11, DIFF-16, DIFF-17, CONFIG-15)

STATUS.md updated: +1 ID (DIFF-23, Covered), 208 → 209; DIFF-11, DIFF-16,
DIFF-17 and CONFIG-15 amended.

`prepare-review`, `issue`, and `release` open one drafted document each, and
their `--files` pair is text against text — so the diff viewer marked every line
as added and asked the reviewer to comment their way to a rewrite of prose
neither side of which they had read. Their skill prose said as much: two of them
carried a sentence explaining that the review reads as all additions. Those three
now default to `editor`, where the buffer *is* the artifact; `commit` and
`review`, whose subject is a changeset, keep the viewer.

DIFF-16 grew the rungs that make that default reachable. The chain stopped after
`EDITOR`, so a session exporting `GIT_EDITOR=true` with no `core.editor` — the
common agent-harness shape — reported no editor on a machine where `git commit`
opens `vi`. DIFF-11 gained the other direction of substitution for the same
reason: a *defaulted* editor with nowhere to open gives way to an installed
viewer, while a *configured* one is kept and reports what is missing.

DIFF-23 came from the re-review path, where the left-hand side stayed the
description the forge holds, so a second pass showed the same comparison the
first one had already answered instead of what the feedback changed.

### 2026-08-24 — moor retired (spec-status)

STATUS.md updated: -1 ID (DIFF-10 retired), 209 → 208; plugin version 1.6.1 →
1.7.0. `scripts/review/moor.sh` and `scripts/lib/review-difftool.sh` are gone —
the `difftool` result shape existed only because moor's adapter reached moor
through `git difftool`, so DIFF-10 no longer has a producer. `revdiff` and
`editor` are the backends.
### 2026-08-24 — Target resolution decoupled from tack (spec-status)

STATUS.md updated: +2 IDs (TARGET-11, TARGET-12), TARGET-01/04/05 reworded, plugin version 1.6.1 → 1.7.0. Resolving a named target repo now runs through `gh` and `glab` rather than tack's repo db, so the capability no longer depends on a plugin the user may not have installed; tack remains an optional dependency for recording CRs and releases against a route.
### 2026-08-24 — Settable review qualities and self-review (spec-status)

STATUS.md updated: +6 IDs (REVIEW-03a, 15..19, all Covered), 209 → 215; plugin
version 1.6.1 → 1.7.0. REVIEW-03 split so that self-authorship selects a mode
instead of raising a confirmation, and REVIEW-08 now states the placement rule
the retired `templates/cr-review.md` carried.

### 2026-08-22 — CLI retired (spec-status)

STATUS.md updated: -16 IDs (CLI-01..16 retired), 225 → 209. `scripts/anchor`,
`commands/anchor.md`, and their tests are gone; the CLI category no longer has
an implementation to cover. (The prior header read 224 against a category
table that already summed to 225; this refresh corrects it.)

### 2026-08-20 — Prescribed paths a caller can grant (UX-06, UX-06a)

STATUS.md updated: +2 IDs (UX-06, UX-06a, both Covered), 222 → 224. The six
prescribed `mktemp` sites moved from `${TMPDIR:-/tmp}` to a literal `/tmp`,
which an `Edit(//tmp/**)` grant reaches on macOS where the template did not;
`scripts/lib/tmpfile.sh` keeps `$TMPDIR` and now states why the two differ.

### 2026-08-20 — Repeatable path staging (COMMIT-04c)

STATUS.md updated: +1 ID (COMMIT-04c, Covered), 221 → 222. COMMIT-04a was
narrowed to a path with no change at all, and the already-fully-staged case
moved to COMMIT-04c: `git add` is fatal on a path git has already staged as a
deletion or as a rename's old half, and both the commit and review flows stage
their path list twice by design.

### 2026-08-20 — Coverage refresh (spec-status)

STATUS.md updated: +6 IDs (ISSUES-13..17, PREPARE-18, all Covered), 215 → 221;
plugin version 1.6.0 → 1.6.1. The `issue` and `prepare-review` skills now read
the project's labels and open milestones and apply what fits, so an issue or a
CR arrives triaged rather than bare.

### 2026-08-17 — Coverage refresh (spec-status)

STATUS.md updated: +6 IDs (TARGET-10, DIFF-21, DIFF-22, COMMIT-04a, COMMIT-04b,
PREPARE-06a, all Covered), 209 → 215; plugin version 1.5.0 → 1.6.0. COMMIT-04
was reworded: staging names its paths rather than `git add -A`.

TARGET-10 and DIFF-21 came from a review that ran against the working-directory
repo because `--repo` trailed the mode flag. The staging IDs came from the same
tree: two sessions sharing it, where a whole-tree add put one session's files
into the other's review and commit.

### 2026-08-15 — Coverage refresh (spec-status)

STATUS.md updated: +16 IDs (CLI-01..16), 193 → 209; every other row unchanged.
The CLI category arrived with `scripts/anchor`, its slash shim, and the
freshness hook.

### 2026-08-15 — The difftool leaves the menu (DIFF-18, DIFF-10, DIFF-11)

STATUS.md updated: no ID count change, 193; DIFF-18 rewritten, DIFF-10 and
DIFF-11 amended.

Demoting the difftool to selectable-but-never-automatic (below) kept the option
open on the theory that someone might want it deliberately. Reviewing the
result: it is a disconnected experience — the diff opens in a window that
reports nothing back, so the flow lands in the fallback ladder anyway, having
first primed the user to say yes. That is the rubber stamp the verdict contract
exists to prevent, and leaving it selectable meant a config key could still
reach it. `scripts/review/git.sh` is gone and DIFF-18 now records the absence
rather than the adapter, so re-adding it argues against a requirement rather
than filling a gap.

The difftool does not disappear from the codebase: moor's adapter drives `git
difftool` to reach moor, so an absent or unconfigured moor still leaves one on
screen. That case is DIFF-10's, reworded from "the configured difftool" — which
no longer exists — to a launch that reaches one, and its result now names the
ladder rather than the direct question DIFF-20 forbids. It kept its old wording
("ask the user directly") a day past the pivot that outlawed it.

### 2026-08-13 — A fallback ladder instead of a difftool rung (DIFF-20, DIFF-11, DIFF-17, DIFF-18)

STATUS.md updated: +1 ID (DIFF-20, Covered), 192 → 193; DIFF-11, DIFF-17 and
DIFF-18 amended in place.

The bottom rung of the install ladder was measured against what it produces. A
difftool review shows the diff and then reports `no-verdict`, so the flow ends
in the same chat question an absent viewer would have asked — except the user
has now read something, and the natural next question is "you saw it, approve?".
That converts a tooling failure into an approval, which is the outcome the
verdict contract exists to prevent. So nothing degrades into `git` any more; it
joins `editor` as selectable-but-never-automatic, and DIFF-20 defines what
happens below a viewer instead.

The editor rung needs a probe it did not have. `--print-backend` treated the
editor backend as always available because it has no binary to look for, which
is true and useless: what decides the rung is whether a launch would *reach* an
editor — one resolvable per DIFF-16, and a host to open it in. Both halves moved
to `scripts/lib/review-editor.sh` so the probe and the adapter answer from the
same code, and the probe reports the result on its own axis.

`tests/review-edit.test.sh` was passing by coincidence of the environment: its
per-skill cases assert `backend == revdiff` while running against the ambient
PATH, and DIFF-11's resolution had made the host's installed set load-bearing.
On a machine with moor installed — every session has the plugin's own `bin/` on
PATH — it substituted moor and the cases failed; CI stayed green only because an
ubuntu runner has neither viewer. Pinned with a stub viewer dir and a no-op
`GIT_EDITOR`, alongside the `GIT_CONFIG_GLOBAL` pin that was already there.

### 2026-08-12 — Reviewing someone else's change request (REVIEW-01..14, DIFF-19)

STATUS.md updated: +15 IDs (REVIEW-01..14 and DIFF-19, all Covered), 177 → 192.
`anchor` covered the change lifecycle from the author's side only; a CR number
or URL from a teammate had no entry point, and findings landed in chat where the
author never saw them. The new category is the write half of a seam whose two
ends already existed — `deep-links.sh` builds line anchors for the authoring
side, `resolve-feedback` parses threads off a CR for the reading side.

Two requirements carry the design decisions the issue left open. REVIEW-05/06
make the diff presentation unfiltered and unskippable and treat an `incomplete`
verdict as a halt: a review that saw part of a change and signed off on all of
it is the rubber-stamp the step exists to prevent, and `reviewCompleteness:
null` says unmeasured rather than complete. REVIEW-13 keeps the forge verdict
out of the skill — leaving comments and recording an approval are separate acts,
and only the second is irreversible.

REVIEW-11 exists for the failure the issue named: a CR whose head moves
mid-review anchors every comment to a stale SHA. The head is pinned when the
diff is fetched and re-read before the first write, and a mismatch refuses
rather than re-anchoring by guess.

### 2026-08-12 — A `git` backend for the no-viewer fallback (DIFF-18)

STATUS.md updated: +1 ID (DIFF-18, Covered), 176 → 177. Degrading to git's
difftool ran through moor's adapter, which drives `git difftool` on its way to
reading moor's sidecar. That worked, but it made `moor` name two things — a
backend the user selects and the fallback nobody does — and it only worked while
git had a difftool to resolve: with `diff.tool` and `merge.tool` both unset, git
falls back to vimdiff, which waits on a terminal a CI job hasn't got, so the run
hung until the job was cancelled.

`scripts/review/git.sh` now owns that path. Where the configured backend's own
tool is the missing one, the dispatcher keeps that backend instead, so the report
names the absent tool rather than saying only that some difftool closed.

### 2026-08-12 — An editor review backend, selectable per artifact (DIFF-13..17, CONFIG-15)

STATUS.md updated: +6 IDs (DIFF-13..17 and CONFIG-15, all Covered), 170 → 176.
DIFF-16 and DIFF-17 exist for the backend's quiet failure mode: an editor that
never opened leaves the draft untouched, which is what an approval also looks
like.

### 2026-08-12 — A verbosity dial per artifact (CONFIG-11..14)

STATUS.md updated: +4 IDs (CONFIG-11..14, Covered), 166 → 170; plugin version
1.4.0 → 1.5.0. CONFIG-07's default moved 50 → 25 with no coverage change. The
header count also corrected: it read 162 against a category table that already
summed to 166.

### 2026-08-11 — Coverage refresh (spec-status)

STATUS.md updated: +1 ID (CMT-22, Covered), 161 → 162.

### 2026-08-10 — Coverage refresh (spec-status)

Coverage 160 → 161, plugin version 1.3.0 → 1.4.0. PREP-17 added: GitHub carries no
per-PR branch-deletion preference, so an opened PR reports the repo-wide setting
and the skill offers to turn it on rather than leaving the user to find the
surviving branch after the merge.

### 2026-08-06 — Ungraded comments, and an absent verdict halts (REV-08, REV-12)

Coverage 159 → 160. REV-12 added: a dispatcher that exits before printing
`REVIEW_VERDICT` leaves silence, which every consumer now reads as `no-verdict`
and verifies in chat rather than proceeding. REV-08 rewritten — moor stopped
grading comments (its `IM.OUT-02a`: "Comments carry no severity field"), so
`severitySource`, per-comment `action`, and `capabilities.gradedSeverity` are gone
from the adapters, the skills, the tests, and the docs; whether feedback blocks is
the verdict's answer alone. CMT-15 reworded off "fix-now comments" onto the
verdict. The docs-site playback frames in `plugin.yml` keep `action: fix-now`:
the marketplace session player dereferences `f.comment.action.replace(...)` with
no guard, so dropping the field throws and the frame stops rendering. Removing it
needs the player to tolerate its absence first — a change in the
`claude-marketplace` repo, not this one.

### 2026-08-06 — Approval before publishing (CONFIRM-01..06)

Last audit 2026-08-05 → 2026-08-06, plugin version 1.2.0 → 1.3.0; coverage 153 →
159. `resolve-feedback` holding reply bodies for the author's approval was the
prompt, but the gate isn't a feedback concern: every artifact anchor writes —
commit message, CR description, issue body, reply, release notes — publishes
under the user's credentials in their name. New CONFIRM category rather than an
FDBK row, since FDBK-04 confirms dispositions and CONFIRM-03 is precisely that
approving a disposition is not approving the prose. All six were already
implemented across the five skills; this documents them.

### 2026-08-05 — CR description verbosity (CONF-07..10)

Coverage 149 → 153, plugin version unchanged at 1.2.0. Four IDs for the
`anchor.crVerbosity` dial. CONF-08 abbreviates prose and CONF-09 keeps section
presence with the template's conditions and `reviewBudgetMins`, so the dial
cannot cost coverage; the old CONF-09 (length-not-register) is now CONF-10.

### 2026-08-05 — Coverage refresh (spec-status)

Last audit 2026-08-03 → 2026-08-05, plugin version 1.1.2 → 1.2.0; coverage 140 →
149. Nine IDs added for the post-push pipeline report: PIPE-10..14, CMT-21,
PREP-16, FDBK-09, CONF-06.

### 2026-08-03 — Coverage refresh (spec-status)

Last audit 2026-07-28 → 2026-08-03, plugin version 1.0.1 → 1.1.2; coverage
unchanged at 140 across 13 categories. CMT-01/CMT-02 reworded and CMT-16 refilled
for the recon-before-tests reorder, which keeps CMT contiguous at 20.

### 2026-07-28 — Pipelines resolve by commit, not by ref (PIPE-07, PIPE-08)

`pipeline-status.sh` asked GitHub for `gh run list --branch <branch>` and GitLab
for `pipelines?ref=<branch>`, then matched the commit within that ref's runs. A
run fired by a published release carries the *tag* as its branch, so watching the
v1.1.0 release run under `--branch main` reported `none` for a run that was for
exactly that commit. Both lookups now filter by commit sha (PIPE-07), which the
release-event fixture in `tests/pipeline-status.test.sh` pins. Doing so surfaced
the neighbor question: a GitHub commit has one run per workflow, and taking the
most recent of five reported whichever finished last. The verdict is now a fold —
each workflow's latest attempt, then the least-settled and worst-off run speaks
for the commit — with `--workflow` to scope it to one, which is how `release`
watches the release run and not a workflow that shares its commit (PIPE-08). The
fold is `pipeline`'s answer, not every caller's: `merge`'s gate asks for the
commit's most recent run alone (`--single-run`, PIPE-09), leaving "did every
required check pass" to the forge's own merge check that step 1a already reads.
139 requirements across 13 categories.

### 2026-07-28 — TGT-01 closed for `pipeline`

TGT-01 Partial → Covered: `skills/pipeline/SKILL.md` now resolves a name argument
through `scripts/resolve-target.sh` and acts on `TARGET_VIA`, with the
session-touched substring match kept as the `cwd` fallback (TGT-05). `pipeline`
reads a work tree, so an empty `TARGET_LOCAL` stops rather than falling through to
the cwd repo. Every skill now shares the same resolution path.

### 2026-07-28 — Coverage refresh (spec-status)

TGT-01 Covered → Partial: `pipeline` resolves a name argument by session-touched
substring match only, skipping the tack repo-db lookup the requirement specifies
and the other seven skills perform. REL-01..20 verified against
`skills/release/SKILL.md`, `scripts/release-recon.sh`, and `skills/merge/SKILL.md`
(REL-19); all Covered.

### 2026-07-28 — Release skill added (REL)

Added the `release` skill (`REL-01..20`), the step after `merge`: it establishes
the repo's **release model** — who owns the version bump — then recommends a
semver bump, drafts user-facing notes, and publishes along that model's path.
`scripts/release-recon.sh` supplies the model plus the manifest, its generating
descriptor, the version history, the bump convention, and the shipping range in
one pass (REL-01, UX-05); `guides/release-models.md` carries the per-model
procedure and traps. The model detection reads the CI workflow's *trigger* block
rather than grepping for `release`, so a job named `release` isn't mistaken for a
trigger (REL-03) — the case `tests/release-recon.test.sh` pins along with the four
model verdicts. Where a workflow owns the bump, the skill publishes and never
hand-edits the manifest (REL-04); where it doesn't, the bookkeeping lands through
`/anchor:commit` (REL-17). `merge` names `release` as the next step but does not
cascade into it (REL-19) — publishing is a deliberate act, and several merges
commonly batch into one release. Requirement rows added by hand alongside the code
change. 136 requirements across 13 categories.

### 2026-07-27 — The CR description is reviewed in the tool

`prepare-review` presented the drafted description by running
`git diff --no-index` and then asking whether to write it — output that reaches the
model, not the user, who saw a collapsed stub and a confirmation prompt for prose
they had not read. PREP-13 now requires the in-tool review (the same shape
`/anchor:commit` uses for the commit message) before any write prompt, with PREP-14
covering the text-in-reply fallback when no backend is installed or no CR exists.
UX-04 states the underlying rule for every skill; UX-05 requires reading values the
recon block supplies rather than re-deriving them, which is what `FILE_LINKS`
(PREP-10, `scripts/deep-links.sh`) now does for deep-link anchors on both forges.
CMT-20 covers the same theme on the commit side: the test gate reads the runner's
exit status on the first invocation instead of its output, which had cost a second
full run of the suite. PREP-15 closes the half `FILE_LINKS` leaves open: the prefix
is derived and exact, while the `R<n>` the author reads off the diff is hand-work
that drifts silently, so `deep-links.sh --verify` reads each line part back against
the tree. 116 requirements across 12 categories.

### 2026-07-21 — Tool-agnostic review contract (REV)

Renamed RVEW → REV and rewrote it as a tool-agnostic review contract. A dispatcher
(`review-diff.sh`) resolves the diff range and selects the backend
(`anchor.reviewBackend`, default moor); a per-backend adapter
(`scripts/review/{moor,revdiff}.sh`) normalizes the tool's output to a four-value
verdict (`approved` / `changes-requested` / `incomplete` / `no-verdict`) plus
graded-or-inferred comments, nullable completeness, and a capabilities descriptor.
Adds revdiff as a second backend. The commit / prepare-review / issue review steps
read the normalized verdict. The shape borrows from SARIF, reviewdog, and the
forge review APIs. 111 requirements across 12 categories.

### 2026-07-17 — Merge skill added

Added the `merge` skill (`MRG-01..16`) — the terminal lifecycle step that lands an
approved CR: checks the ready/mergeable/pipeline/approvals/threads gates (waiting on
the pipeline via `pipeline-status.sh --watch`), merges with a commit-preserving merge
commit (`--no-ff`) unless the project/CR is configured otherwise, via `gh`/`glab`, then returns to the default
branch and deletes the merged branch. Canonical merge/approval/mergeable invocations
added to `guides/forge-cookbook.md`. Requirement rows added by hand alongside the code
change; run `/sextant:spec-status` for a full re-audit. 107 requirements across 12
categories.

### 2026-07-14 — 1.0 commit/review redesign (spec ahead of implementation)

Reworked the commit and review-request flow toward a 1.0 release. `/anchor:commit`
becomes review-first and commit-and-push: it reviews the pending changeset (working
tree vs `HEAD`) before committing, then commits and pushes in one step (CMT-14/15
rewritten, CMT-18/19 added); fix-now now edits the working tree and re-reviews
rather than amending a committed checkpoint. The `--preview` mode is retired, and
its requirement removed. `prepare-review` keeps its name but is reworked to operate only
on an already-pushed branch — it opens the draft CR but never pushes and imposes
no review gate (the pre-push review gate PREP-03/04 is retired); the push moved
into `/anchor:commit`. RULE-04 and the Skill concept updated to match.

The implementation landed on the `1.0` branch in the same pass: `/anchor:commit`
reviews then commits-and-pushes and `--preview` is gone, so the CMT, PREP, and
RULE rows are Covered again; version bumped to 1.0.0.

### 2026-07-11 — Issues skill added

Added the `issues` skill (`ISS-07..12`) and reframed `issue` as file-a-new-issue,
delegating duplicate discovery to `issues` (`ISS-03` rewritten). The former `ISSU`
category absorbed the new requirements to become a single `ISS — Issues` category
covering both skills. Requirement rows added/edited by hand alongside the code
change; run `/sextant:spec-status` for a full re-audit. 91 requirements across 11
categories.

### 2026-07-08 — Initial extraction

Spec bootstrapped from the implementation via
`/sextant:spec-req init from implementation`. 85 requirements across 11
categories, all Covered by the skill / rule / script they were derived from.

## How to use this file

When you implement a new requirement, change the row's status and add an
evidence pointer. When an audit reveals drift, update the row to **Partial**
or **Contradicts** with a one-line note.
