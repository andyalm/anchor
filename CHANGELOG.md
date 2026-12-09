# Changelog

## Unreleased

### Fixed

- **`/anchor:release` pulls before saying there's nothing to release.** In a clone that hadn't pulled since a CR merged on the forge, `/anchor:release` counted the commits since the last release from the local branch, found none, and reported the last release as current. It now fetches the remote first. When your default branch is behind and has no local changes, it fast-forwards and reads the range again. When the pull wouldn't be a clean fast-forward, it tells you how far behind you are and asks. If the remote can't be reached, it says so instead of reporting nothing to release.

## 2.2.1

### Added

- **Support for zellij.** From a session inside [zellij](https://zellij.dev) 0.44 or later, anything `anchor` opens in a terminal, a revdiff review or the editor for a draft, opens in a floating pane on the tab that session is in and closes when you quit the tool. Before, zellij matched none of the hosts, so a review fell back to chat unless you wrote an `ANCHOR_HOST_RUNNER` script of your own. It also works from WSL when zellij itself runs on Windows, as long as `WSLENV` names `ZELLIJ`, `ZELLIJ_SESSION_NAME`, and `ZELLIJ_PANE_ID`. An `ANCHOR_HOST_RUNNER` you already set still wins.

### Fixed

- **An `ANCHOR_HOST_RUNNER` script asks for a verdict like the built-in hosts do.** If you quit a revdiff review without choosing, the built-in hosts ask whether to approve or reject before the pane closes. A runner written to the documented contract never asked, so the review came back with no verdict. The same happened to the confirmation a batch review shows when it closes. anchor passed the question as a second argument that the docs never mentioned. Now the runner still gets one argument, and that command string includes the question, so a runner that runs the string it's given shows the question. If your runner also ran a second argument, remove that step, since there is no second argument now. anchor now reads the review's result itself instead of using the runner's exit status. A runner that exits nonzero without running anything is reported as a terminal that couldn't open.

## 2.2.0

### Added

- **`/anchor:merge` lands a whole stack.** Run on a CR that sits in a stack, it shows every CR's merge gates in one table and offers to merge the stack from the bottom up to the lowest CR something still holds, or the bottom CR alone. On GitHub with the gh-stack extension, a linked stack that can land whole goes in one all-or-nothing operation through `gh stack merge`; one that isn't linked is linked first only where the repo's merge method rules out landing it one CR at a time. Otherwise the CRs land one at a time, each next CR moved onto the default branch before the merge below deletes its base; that move can reset the CR's approvals, so a stack can stop there until it is approved again, and `/anchor:merge` says that's why. The stack is offered only where it lands without a rebase, a conflict, or a change to the repo's merge method: every branch has to sit on the current head of the one below, and each merge has to apply cleanly. A squash, a GitHub rebase merge, GitLab's semi-linear method, or a GitHub branch rule requiring up-to-date PRs would need each branch above rebased between merges, so on GitHub those stacks land only through the atomic merge, and on GitLab they aren't offered; `/anchor:merge` says why and offers the bottom CR alone.

- **Sibling plugins hear when anchor watches a pipeline and how it goes.** Before a pipeline watch starts, anchor announces `pipeline.watched` with the commit, the branch, any workflow or job it is scoped to, and the skill watching. While the watch runs, it announces `pipeline.updated` each time the pipeline's state changes, and once early when a job fails while the pipeline is still running, naming that job. The watch runs in the background, so a subscriber hears `pipeline.updated` from the finished watch's output, not live. A watch skipped by `anchor.watchPipelineAfterPush` or because the run was already reported announces nothing.

### Changed

- **A raw CR create or description rewrite is blocked and sent to `/anchor:prepare-review`.** If the agent runs `gh pr create` (or `gh pr new`), `glab mr create` (or `glab mr new`), `gh pr edit --body`, `glab mr update --description`, or the API calls that do the same, a hook stops the command and tells it to use the skill instead. That's how the skill's checks get applied: it stops if the branch has uncommitted or unpushed work, opens the CR as a draft, and writes the description only after you approve the text. Before, only the ambient rule asked for this, and a description could be rewritten to describe edits that were never committed. Changing a CR's title, labels, milestone, base branch, reviewers, or draft flag directly is not affected.
- **Screenshots reach a GitHub PR or issue without the browser.** A description that embedded a local image used to land on GitHub with broken images and a note to open the PR, drag each PNG into the editor, and re-save. Now the image uploads with the write, through `gh`'s `--attach`, to the same place a drag-and-drop puts it, so the link doesn't depend on any branch. `/anchor:prepare-review` and `/anchor:issue` do this on GitHub as they already did on GitLab. Only images in the text you approved upload, and a reference to a file that isn't an image or a video stops the write rather than publishing the file. It needs `gh` 2.99.0 or later; with an older `gh`, anchor says so and writes nothing.
- **`/anchor:prepare-review` links a stacked PR into its GitHub stack.** Opening a PR on top of another one used to chain the targets and stop there, so GitHub showed no stack view or stack number until you linked the PRs yourself, in the web UI or with `/anchor:stack link`. Now, when the branch is stacked, the PR it opens is linked into the stack. It asks first where a PR in the stack is someone else's, and names `gh extension install github/gh-stack` when the extension is missing. GitLab is unchanged, since chained targets are the stack there.
- **A stacked CR's description says only `Depends on #<num>`.** `/anchor:prepare-review` used to follow it with a sentence that the predecessor must merge first and that GitHub won't enforce the order (or, on GitLab, offered to append "not enforced by the forge"). That is a limitation of the forge, not something a reviewer needs, so it now tells you in the session instead and leaves the description to name the dependency.
- **`/anchor:backlog` puts work already in flight first.** Each issue is now checked against the open CRs and branches carrying it, and the table shows that CR or branch beside the issue. Issues with an open CR rank first, then issues with an active branch, then the rest by due date. Every open CR is read for whether it is still a draft and whether you have run `/anchor:review` on its latest commit. The recommended next step is the CR waiting on you (an unreviewed CR of yours, a reviewed draft to mark ready, or a teammate's CR you haven't reviewed) before any new issue. Before, an issue with a draft PR open against it ranked as if nobody had started it.
- **`/anchor:backlog` flags stale issues.** These are issues a merged CR closed that are still open, duplicates by title, issues past their due date, issues nobody has touched in 60 days (`--stale-days` changes the cutoff), and issues whose branch has gone quiet. It also names issues the code already satisfies, citing the file or commit. It proposes an edit for each and offers to hand the ones you choose to `/anchor:issue` as one batch, where you approve each before it's written. `/anchor:backlog` itself still writes nothing.
- **`/anchor:backlog` summarizes each issue.** The table has a Summary column saying what each issue asks for, taken from its description, for the top 20 issues (`--details` changes how many), and the recommended issue comes with a short summary of the problem and what done looks like. Before, you saw titles only and were offered `gh issue view` to find out more. The survey also no longer reports what it didn't find: no lines saying nothing is stale or there are no edits to propose.

### Fixed

- **A self-review no longer refuses a checkout `git status` calls clean.** `/anchor:review` on your own CR refuses to start a round while the checkout holds untracked files, so the round's commit holds only its fixes. It counted a directory whose every file is ignored as untracked, so a `.claude/` holding only `settings.local.json` stopped the review until you deleted your local settings. It now counts untracked files the way `git status` does. A file git doesn't ignore still stops the round, and the message still names it.
- **`/anchor:issue` opens the draft for review before asking whether to file it.** It used to show the draft in chat and ask *Yes (write) / No (copy only) / Edit*, opening your editor or revdiff only behind *Edit*. The question dialog can cover the text above it, and an agent could send the question in the same step as saving the draft, so an issue could be filed by someone who never saw its body. Now a new issue opens in your editor and an update opens in revdiff, with the labels and milestone shown in the review, and the issue is written only once you approve it there. Where no review can open, the question that offers to file it anyway shows the draft in the dialog itself. The same rule now covers every question that asks to publish a draft from chat: the fallback when a commit, CR description, or release-notes review can't run, a single thread reply in `/anchor:resolve-feedback`, and a message-only amend.
- **`/anchor:issue` asks for acceptance criteria instead of writing its own.** Given the why and an approach but no criteria, it could fill in criteria nobody stated, which read as the author's commitment. It now asks, and where you ask it to propose some, the review says they are its proposal.
- **Editing a GitHub milestone is no longer refused at its backup.** Before anchor edits a milestone, it saves a copy and checks that the copy is the milestone you approved. On GitHub that check compared the milestone's API address with its web page, so it never matched, and every milestone edit in an `/anchor:issue` batch stopped with a `BACKUP_ERROR`. The check now compares the web page. Issues, CRs, and GitLab milestones were unaffected.
- **Codex can retry a review when its sandbox blocks the pane.** Single and batch reviews request permission to open the same review outside the sandbox when the terminal host reports a denied launch. An editor or viewer that opens and exits with an error reports its own status.
- **`/anchor:release` finds a Codex plugin’s release version.** A versioned descriptor or `.codex-plugin/plugin.json` takes precedence over an auxiliary package manifest. When the plugin omits its version, release discovery continues to the next manifest.
- **The release guard blocks what it should, and only that.** A heredoc whose text merely mentioned a command, like a commit message or a doc saying "`gh workflow run` on a release workflow", was blocked as if it ran the command. A `gh api` release call split across lines with `\` got through, because the guard didn't see its fields on the next line. On a machine without `jq`, nothing was ever blocked. And a harmless call ahead of the real one in the same command, like `gh workflow run lint.yml; gh workflow run release.yml -f bump=minor`, let the second through. All four now behave like the single-line case, for the new CR guard too.

## 2.1.0

[What's new in 2.1](https://chris-peterson.github.io/anchor/#/whats-new-2.1) walks through the changes to review rounds and notes.

### Changed

- **`/anchor:review` ends in a final sign-off, and each round's commit review shows only that round.** The question after a round offered *Finish: whole change*, *Finish: just this round*, and *Another round*, which read as a question about something other than what the commit review would show, and its default opened the whole change. Now it asks only whether this is the last round, and each round's commit is reviewed on its own. After the last round, one sign-off question lets you pick any of: a last look at the whole change (a note there starts another round), refreshing the CR description, marking it ready, and requesting reviewers.
- **A batch confirms when you quit, with your answers counted.** In a batch edit, and the items pass of `/anchor:review`, answering an item (`skip`, or saying what to change) used to count as asking for the whole batch back, so quitting sent nothing unless you also knew to leave an `approve` note in `(context).md`. Now `q` always opens a Confirm box that counts what your answers decide (accept, edit, skip, new): `Z` or Enter confirms, `Q` stops with nothing published, and Esc goes back with your answers kept.
- **The Review box in a revdiff review is shorter.** It lists the keys in three groups (moving between changes, leaving notes, and finishing with `q`, `ZZ`, or `ZQ`), in place of the instructions to leave a note saying `approve`. The relaunch-in-your-editor choice is gone; `e` still edits a file in place. Dismissing the hints now hides them only for that kind of review, under its own key: `anchor.diff.hints`, `anchor.review-read.hints`, or `anchor.items.hints`.
- **`/anchor:review` runs the agents on a change's first review without asking.** The first time you review a given commit, the quality agents now start while you read, and anchor says so in one line, with the commit and how to stop them ("no agents"). Reviewing the same commit again asks, as before, since the agents have already examined it. A choice you make in the request, such as *I'll read it myself*, still wins.
- **Reviewing someone else's CR shows the suggested fixes as code.** After you read the change, the pass where you decide each item holds only the fixes the agent suggests, each with a 💡 note saying why, and none of the CR itself. Answer `skip` on a note to drop that fix. Before, that pass showed the CR's diff again with each suggestion described in words, and one on a line the CR didn't touch was easy to miss.
- **A self-review shows where it stands between rounds.** Before asking whether to go another round, and again at sign-off, `/anchor:review` draws a checklist of the rounds done, with each one's fixes and lines changed, and the step ahead.
- **Every reply in a re-review can be found.** A reply with no line in the diff is linked from the table in `(context).md` to its own heading, where it used to say *end of file*, and each reply is a sentence, since the diff beside it shows the rest. `/anchor:resolve-feedback`'s triage table links each thread to the thread on the forge.
- **Screenshot tables in a CR description fill every cell.** Where two cells would show the same image, the description repeats it rather than writing "same as above", so each row reads on its own.

### Fixed

- **A deep link to a generic signature resolves.** In a CR description's Review guide, a link pointing at a line like `private async Task<int> Authenticate()` published as the raw `<anchor:…>` text, because the `>` in `Task<int>` ended the match early. These links now resolve to the line, written as is or with the brackets escaped (`Task\<int\>`), and a link that can't be resolved stops the write with an error naming it instead of reaching the CR.
- **`/anchor:prepare-review` no longer says a dependency is unenforced before trying to enforce it.** On GitLab the description could say "the forge won't enforce the order" while the `/blocks` link set moments later did enforce it, seen on a predecessor in another project. The description now says so only on GitHub, which can't enforce it, or after GitLab refuses the link, and asks you before adding that sentence. A predecessor in another project is referenced as `<group>/<project>!<iid>`, since a bare `!<iid>` points at this project.
- **`/anchor:review`'s first pass shows its own instructions.** The pass where you read the change wrote a guide to it in `(context).md`, and revdiff's generic header replaced it before the review opened, so you saw the wrong instructions. The pass's own guide now stays.
- **A question you leave in a review is answered, not posted.** In `/anchor:review`, a note like `why not X?` on the agent's draft was read as a finding of your own, so on someone else's CR it was on its way to the author under your name. Now any note that asks something, with a `?` anywhere in it, is a question for the agent, whoever you meant it for: the agent checks the code or the facts and answers it before anything else, says so when it can't be sure, and says what the answer changed. The answers appear in chat and at the top of the next pass's `(context).md`. A question never posts, and a pass whose only notes were questions goes on as approved. Where only the author could know, the agent offers to ask them, as a comment you approve in the batch. Batch reviews in `/anchor:issue` and the other skills read questions the same way.
- **The review record in a CR description is readable.** The `<!-- anchor:review-status … -->` comment at the end of a CR description was one long line of JSON keyed by each commit's patch-id, a hash of its change that nothing else shows you. It now lists one commit per line, keyed by the commit's sha, and taking off the comment's first and last lines leaves plain JSON. Each entry still records the patch-id, so a rebase keeps a commit's reviews and an amend still starts them over. A record written by 2.0.1 or earlier is read as before and moves to the new shape the next time anchor writes it.
- **Arrow keys and clicks work in the verdict box on a stock Mac.** The box that asks for a verdict runs under the first `bash` on your PATH, and on a Mac without a newer bash installed that is macOS's own bash 3.2, which can't wait a fraction of a second for the rest of a key. Every arrow key and click read as Esc there, so Right then Enter went back into the review instead of rejecting. They now choose as they do under a newer bash; Esc alone takes a second to go back there.
- **`/anchor:commit` handles a file whose name starts with punctuation.** Committing a docsify `_sidebar.md`, or any path starting with `_`, `-`, `!`, or other punctuation, stopped at the first step with `fatal: Unimplemented pathspec magic`. These paths now stage, review, and commit like any other. A name with brackets, such as `app/[id]/page.tsx`, now matches only that file, where before git could read it as a pattern and match other files too.
- **A reply to a note on a whole file no longer goes missing in the re-review.** revdiff keeps one note per place, a file or a line in it, and when two of anchor's replies landed in the same place, the second replaced the first. That happened most often with a note you left on a whole file, which left the table in `(context).md` pointing at a reply that wasn't there. Replies that share a place now arrive as one note carrying both. In a `/anchor:review` round, where each finding is read back from its own note, two findings in one place are refused before the review opens, so a finding you never saw can't read back as one you dropped.
- **A review from a worktree names the repo, not the worktree.** The `repo:` line in a review's header, and the editor buffer name in an `edit` review, came from the checkout's directory, which in a linked worktree is named for the worktree, often after its branch. They now use the project name from `origin`, or the main checkout's directory when there is no `origin`. revdiff's own `project` line still shows the directory, since revdiff reads that itself.
- **A note on the Review box's instructions hides them.** In a revdiff review, a note such as "hide this" or "close" on the box's key list or instructions used to come back as feedback on your commit message. It now turns the hints off (`anchor.diff.hints false`), the agent says so in a line, and the note doesn't count as feedback or as a choice. The box's last line says so.
- **Cmd+D in a review pane opens a shell, not a second review.** iTerm2 gives a split the command of the pane it was split from, so Cmd+D in anchor's review pane started a second copy of the review. That copy wrote to the same result file as the first, so answering its verdict prompt closed the real review too. The review now runs only in the pane anchor opened for it, and splitting that pane gives you your login shell.
- **Your questions get answered first.** When a review comes back with a question among your notes, the agent now answers it in the same message that lists your feedback, before it starts on any fix, and posts the answers again just before the next review opens, so they aren't lost behind the work in between. Each repeated question is marked ❓, in chat and on its reply in the re-review, where a reply to a request still opens with `You asked:`.
- **`/anchor:review` can edit someone else's CR on macOS.** The review's worktree sat under `$TMPDIR`, behind macOS's `/var` symlink, where Claude Code 2.1.327 and later may refuse the agent's edits instead of asking. It now sits under `/tmp`.

## 2.0.1

### Fixed

- **A release can no longer be published around `/anchor:release`.** A session could run `gh workflow run <release workflow>`, `gh release create`, or `glab release create` directly, skipping the skill's confirmation and its watch of the release run, and when that call was blocked it would offer you the same command to run yourself. anchor now blocks those commands and points the session to `/anchor:release`. The skill publishes through its own script, and it asks you to confirm the publish as a separate question, after the notes have landed.
- **`/anchor:commit` no longer counts as a full review.** In 2.0.0, approving a commit in `/anchor:commit` recorded it on the CR as reviewed with the quality agents, so `/anchor:review` skipped it and `/anchor:merge` treated it as reviewed. A commit you approve now gets its own mark: approved at commit, by you, at that time. It stays unreviewed until you review it. Each entry in the CR's review record now carries the anchor version that wrote it, so the rounds 2.0.0 and earlier recorded, which can't be told from commit approvals, are read as unreviewed: `/anchor:review` includes those commits and says why.
- **A re-review shows one note per answer.** When anchor answered one of your notes with changes in several places, the re-review put the answer on the first line and a "Part of #1; the reply is on its first note" stub at each of the others, so revdiff's annotation list showed the same `#1` several times, which read as notes left over from earlier rounds. Each answer is now one note, ending with `Also at:` and the other lines, and the table in `(context).md` lists them all. The answers are numbered in the order revdiff lists them, so the annotation list counts up from `#1`, and the table now sits at the top of `(context).md`, under a one-line instruction and above the Review box, so its numbers are in view when the file opens.
- **`/anchor:prepare-review` commits your uncommitted work instead of stopping.** On a branch that already had commits, uncommitted changes stopped it with "commit them first, then re-run". It now runs `/anchor:commit` on the changes this session made, as it already did on a branch with nothing committed, then drafts the description. Changes another session made still stop it.
- **No more "backed up" lines after an edit.** Before overwriting a CR, issue, or milestone, anchor still saves it under `.git/anchor/backups/`, but it no longer tells you after every edit that it did, or where the copy is. You hear about a backup only when a write is refused, or when you ask to undo one ([Backups](https://chris-peterson.github.io/anchor/#/guides/backups)).

### Changed

- **`/anchor:review` runs its agents only when you say so.** The change opens in revdiff at once, as before, and while you read it the review asks whether to run the quality agents alongside, run them in place of your read, or skip them. When you already approved some of the commits in `/anchor:commit`, the question says how many and when, and recommends the agents alone when you approved all of them. Another round, or reopening the whole change after you asked for changes, is also a question, and the round offer says it runs the agents again. The CR's review record now notes how each round was made and when.
- **Reviewing someone else's CR shows what ships, not what the agent would change.** The diff you decide items in is the CR as its author wrote it. Each fix the agent suggests is a 💡 note on the line it's about, saying in words what it would change; its code appears in the comments you approve before anything posts. The whole-change pass is gone, since nobody would merge the CR with your fixes in it. Each pass's `(context).md` now opens by saying which you're looking at: the change as written, the agent's drafts alone, or the change as it will land.
- **The box that asks for a verdict is quicker to answer.** When you quit revdiff with `q` and nothing of your own, the box now asks "Approve this change?" and starts on Approve, so Enter approves as `Z` does. You can also click a button; dragging off it before you let go chooses nothing. Anything typed before the box appears is still thrown away except the second key of a chord, so pressing `q` and then Enter in one motion doesn't approve. The box no longer stays in the pane's scrollback after it closes.
- **Fewer findings, each worth acting on.** A finding is either worth halting a deploy over, or a small fix that's easy to make now: a typo, documentation that contradicts the code, an inconsistent name. A preference, or a change as easy to make later, isn't raised. Each reads the way a reviewer comments on a forge: *suggest X so that Y*. You can edit `templates/review-qualities.md` to set your own bar.
- **Each of anchor's notes says what it is.** A note opening with 🤖 is anchor describing its change or answering you; one opening with 💡 is a suggestion for you to keep or drop. revdiff's own 💬 marker is turned off for anchor's reviews, so the note's first character is the marker. [Reading a diff](https://chris-peterson.github.io/anchor/#/guides/reading-a-diff) has the table.
- **Fewer, sharper comments on someone else's CR.** A comment posts only when it asks for a change or a clarification on a line of the diff. `/anchor:review` no longer writes a summary comment, and a finding with no line to sit on is no longer folded into one; it says the finding won't post instead. An overall comment is yours to write, in `comments/overall.md` in the comments batch; nothing posts there unless you write it.
- **A batch of edits across repos groups by project.** Each item's file now sits under its repo, then its kind (`anchor/issues/8.md`), so revdiff's file tree shows one folder per project instead of one per kind with each repo's name cut off inside it.
- **Review comments are approved in a batch, every time.** The comments open in revdiff as a batch review, one file per comment holding its exact text, where you edit, drop, or ask for a redraft of each. `/anchor:review` no longer prints them in the terminal and then asks whether to post them all or one at a time.
- **A missing or too-old revdiff points to its install page.** The review that stops for it used to name a Homebrew command, which doesn't help on Windows or most Linux setups; it now names [revdiff's install page](https://github.com/umputun/revdiff#installation), which covers Homebrew, `.deb` and `.rpm` packages, `go install`, and WSL on Windows. The docs and the 2.0.0 notes say the same.
- **A new guide shows where anchor's backups live and how to restore one.** [Backups](https://chris-peterson.github.io/anchor/#/guides/backups) names the file each write saves under `.git/anchor/backups/`, which one is the state before the last write, and the `gh` and `glab` commands that put a description, issue, or its fields back. It also warns that restoring an older CR description rolls back its Review status record.
- **A new guide explains batch edits from the reviewer's side.** [Batch Editing](https://chris-peterson.github.io/anchor/#/guides/batch-editing) covers when a batch opens, what each item's file and `(context).md` show, how to keep, edit, redraft, or drop an item, and how the batch is approved and published. The docs home page states it as a tenet (`#/?id=tenet-batch`).
- **A new guide explains what a diff shows you.** [Reading a diff](https://chris-peterson.github.io/anchor/#/guides/reading-a-diff) covers the `(context).md` file at the top of every revdiff review, the notes anchor leaves on the lines, and how to give the verdict, and Getting started points to it before the first `/anchor:commit`. The 2.0.0 notes below now lead with the same three under **What's new**.

## 2.0.0

### Breaking

- **Every diff review needs revdiff 1.14 or later, whatever `diff.tool` or `anchor.diff.tool` names.** Reviewing a commit, a CR description against its last version, an issue update, release notes, or a batch of edits opens revdiff, and so does `/anchor:review`. A review is built on revdiff's `(context).md`, its preloaded notes, and the `approve` or `reject` note in its Review box, and a viewer without those has no verdict to give. If you set `diff.tool` or `anchor.diff.tool` to another viewer (meld, vimdiff, a custom `difftool.<name>.cmd`), the key is ignored, the review says so in one line, and revdiff opens. Without revdiff, or with one older than 1.14, a diff review stops before it opens, points to revdiff's install page, and publishes nothing. **To keep reviewing, install or upgrade revdiff from [its install page](https://github.com/umputun/revdiff#installation); on Windows, run it under WSL.** Editor reviews are unchanged.

### What's new

- **A `(context).md` at the top of every revdiff review.** It holds the change's title, the repo and base commit, its size, and the Review box where you give the verdict. git never sees it, and it's removed when the review closes.
- **Notes already on the lines, from anchor.** What it weighed, a constraint the code doesn't show, or an area to pay close attention to. Edit one to correct it or comment, and the edit goes back to the agent. Deleting one does nothing, so you can clear notes as you step through. They're ephemeral: they expire along with the review round, and none of their text goes into the code or the commit message.
- **`q` no longer approves.** With nothing to say, `ZZ` approves and `ZQ` rejects, in revdiff as in Helix or Vim, or leave a single `approve` or `reject` note in `(context).md`. Quitting with `q` and nothing of your own asks Approve, Reject, or Go back in the same pane, with focus on Go back. `Q` does nothing.

[Reading a diff](https://chris-peterson.github.io/anchor/#/guides/reading-a-diff) walks through all three.

### Added

- **`/anchor:amend` folds your changes into the last commit.** It's `/anchor:commit` with the amend already chosen, so it doesn't ask whether to squash or make a new commit. Tests still run, the change is still reviewed, and a force-push is still its own question. When HEAD can't be amended (it's out for review, or it isn't yours), it says so and offers a new commit instead. It redrafts the message to cover both changes, or keeps HEAD's when that still fits. With nothing staged, it fixes HEAD's message.
- **`/anchor:stack` keeps a stack of CRs in order.** With no argument it draws every stack holding your CRs or the current branch as a tree, bottom CR first, with each CR's draft flag, failing checks, requested changes, and conflicts, and marks the bottom CR when it can merge now. A CR opened against the default branch though it's built on another CR is drawn under that CR and flagged, since its diff repeats every commit below it. `/anchor:stack <next piece of work>` starts a branch for it on top of the current one. `/anchor:stack on !150` points your CR at that CR's branch and rebases onto it, asking first when the CR is someone else's. `/anchor:stack review` reviews the stack one CR at a time, from the bottom up.
- **`/anchor:stack link` makes a stack of PRs one GitHub stack.** PRs that target each other are ordered for git, but GitHub shows its stack view and a stack number only for PRs linked as a stack. `/anchor:stack` says when yours aren't, and `/anchor:stack link` links them, bottom to top, through the [gh-stack](https://gh.io/stacks) extension (`gh extension install github/gh-stack`). It asks first when a PR in the stack is someone else's, and refuses a stack that forks or holds a PR targeting the wrong branch.
- **`/anchor:rebase` catches a branch up to the branch it merges into.** It fast-forwards your local default branch to origin's, rebases onto the CR's target (or the CR your branch is stacked on, or the default branch), resolves the conflicts, and force-pushes, leased on the commit it read so a push someone made since is refused rather than overwritten. On a stacked branch it offers to cascade: the lowest branch onto the default branch, then each one above onto the rebased one below. It asks before force-pushing over a CR marked ready, and before rewriting a branch under someone else's CR, after which it gives you a message for that CR's owner to copy. A branch with commits you haven't pushed is rebased but not pushed, leaving that to `/anchor:commit`, and one already up to date is reported as such. Every git step runs in one script, so a rebase and its force-push ask for no permission beyond the script's. `/anchor:prepare-review` runs it when your branch is behind, and `/anchor:merge` points at it when a CR is behind or conflicts.
- **`/anchor:ready` takes a draft CR out of draft.** Run it on a branch with a draft CR, or name one, and it clears the draft flag, requests the reviewers you name, and reports where the CR's pipeline stands. It asks first when your checkout has uncommitted changes or commits the CR doesn't have yet.
- **Stacked CRs target the branch they're built on.** When your branch is cut from another branch that has an open CR, `/anchor:prepare-review` names that CR and asks whether to stack on it. Stacked, the new CR targets the other branch, so its diff holds only your commits, and the other CR is recorded as the one to merge first. Name a base yourself with `/anchor:prepare-review --onto <branch>`. An open CR's own target is always its base, so the rebase prompt, the diff, and the deep links follow it. `/anchor:review` on a branch with no CR reviews only the commits past the CR it's stacked on, and counts its unreviewed commits from there too.

### Changed

- **Reviews end with the same keys everywhere, and quitting revdiff without a verdict asks for one right there.** When you press `q` on a review with no note of your own, a box appears in the middle of the same pane with Approve, Reject, and Go back, so you answer before you've moved on instead of finding a question waiting in chat. Go back reopens the review in the same pane. Focus starts on Go back, and anything you typed before the box appeared is thrown away except the second key of a chord, so pressing `q` twice or hitting Enter never approves. `ZZ` approves and `ZQ` rejects, as in a Helix or Vim review: anchor binds revdiff's `Z` to quit for the review, and the second key answers the box. The arrow keys and Enter work too. The box takes revdiff's colors from your theme. Esc goes back into the review.
- **`/anchor:prepare-review` writes the description through one anchor script.** `prepare-review.sh --write` puts the Review status record back on a copy of the description you approved and writes it to the CR, so the file you reviewed stays as you left it and an allow rule for the script covers the write. A round recorded on the CR while you were drafting is kept.
- **Every review note stays where it was written, and `]` stops at each one.** anchor needs revdiff 1.14 or later, and runs it with stop-at-annotations, so `]` and `[` stop at a note on a whole file or an unchanged line as well as at each change. A note on a whole file stays on the file, and a note on a line away from every change stays on that line, where before they were moved onto a change or into `(context).md`. Only a note in a file the review doesn't change still goes in `(context).md`, since showing it in the diff would open the whole file. On an older revdiff, a review stops before it opens and names the version to upgrade from, and revdiff's install page.
- **A review announces when it opens and when it's done.** The review probe announces `attention.requested`, naming what's under review (the CR, the drafted document, or the repo) and the skill asking, and the review announces `attention.released` when it ends, however it ends. beacon uses them to lead the tab with 👀 and name the review on its status line. A split whose tab already carries 👀 keeps the label as it is instead of adding a second one.
- **`/anchor:review` works in rounds you decide in revdiff.** It examines the CR, drafts a fix for each finding, and opens revdiff twice. First on the drafts alone, from the CR's head, with a note on each and a `(context).md` table of them in the file tree, so you decide each one without the rest of the CR around it; a draft you drop comes back out. Then on the whole change with the fixes you kept in it, to judge it as it will land. Keep a note to keep the finding, edit it or annotate its row to change it, delete its row to drop it, and add notes of your own. On someone else's CR, kept fixes post as suggestions (one run of lines) or threads, after you approve the exact text, and the edits happen in a temporary worktree so your checkout is untouched. On your own CR, each round lands as one commit through `/anchor:commit`, and you're offered another round over that commit. The quality-and-severity summary and its walk are gone.
- **Edits to several issues or threads are approved in revdiff, not in chat.** When `/anchor:issue` drafts edits to two or more issues, or `/anchor:resolve-feedback` drafts two or more replies, each one opens as a file showing its current text against the proposed text, with a `(context).md` table linking each one on the web, grouped under milestones, issues, change requests, and replies, and a note where an edit needs context the diff doesn't show. Leave an item alone to send it, edit its file to send your own text, leave a note to have it redrafted, or delete its row to drop it. An issue's title, labels, milestone, and state sit in a header above its body, so one diff shows every change.
- **Every revdiff review opens with a `(context).md` at the top of the file tree.** It holds what the `i` popup does in the same list as the files: the commit message, how to accept or reject the review, the repo and branch, and the change's size (files, lines added, lines removed). Leave a note on it to send the commit message back. git never sees the file, and it's removed when the review closes. Reviews of a commit range now carry the size too, in the popup as well.
- **Re-reviewing a commit shows what changed since your last look, with an answer to each note.** When a revdiff review of a pending commit comes back with notes, the next one opens on only what changed after you closed it. Each of your notes is answered in the diff on the line it was about, opening with "You asked:" and marked answered, done as asked, or done differently, and `(context).md` opens with a table of all of them. Leave a reply as it is or delete it once you've read it; edit it or add a note to push back. Its size block stacks each pass as bars on one scale, newest first, down to the change your first review saw, so you can see how much each answer moved it. Only the pass you're reviewing is coloured; the earlier ones sit below it in plain text, their bars in a light shade. The first review draws its size the same way.
- **Editor reviews set their context apart as comments.** A commit message opens as `COMMIT_EDITMSG` with git's own scissors line, so your editor's gitcommit mode greys the context and colours the diff below it. A CR description, issue body, or release notes keeps its context in an HTML comment under the scissors line.
- **A description, issue body, or release notes under review is named for what it edits.** revdiff's file tree and your editor's status line show `anchor#155.md` (or `anchor!12.md` for a GitLab MR, `anchor@1.2.3.md` for release notes) rather than a temp name like `cr-desc-draft.a1B2c3.md`, and the review's heading names it with its title (`anchor#155: <title>`) rather than the kind of document. A CR or issue not filed yet keeps the `<repo>@<branch>` name.
- **A release plan's milestones go in the same batch as its issues.** When `/anchor:issue` plans a release, the milestones it creates and the title, due date, or description of the ones already open are items in the batch, each with its own file. They publish before the issues, so an issue can name a milestone the batch just created, and a due date that GitHub stores a day off is reported rather than left wrong.
- **`/anchor:review` counts its rounds.** Each round says which pass it is and records how many items it made or proposed, what your notes kept, changed, dropped, or added (and how much you wrote), and how many lines it changed. Each round's `(context).md` and the offer of another round draw every round so far, newest first, over the CR as bars on one scale (in `(context).md`, only the current round coloured), and the offer of another round recommends stopping unless the last one fixed something important, so a review that's down to polish is easy to spot.
- **Your CR keeps count of how often each commit has been reviewed.** Its description ends with a Review status comment the forge doesn't render, so it stays out of your prose: each commit, its review rounds, who reviewed it, the latest result, and the decisions a review recorded on it (each finding you dropped, so no later review raises it again). A finished `/anchor:review` round adds a round to every commit it covered, and `/anchor:commit` adds one to the commit it pushes. A teammate's review counts too, once your CR has the comment and is out of draft. A rebase keeps a commit's count; an amend that changes it starts over. `/anchor:review` then offers to start at the oldest commit nobody has reviewed. When every commit has been reviewed, it asks whether to re-review the whole change (the default) or hand it off. `/anchor:merge` lists any unreviewed commits and asks before landing them. Redrafting the description with `/anchor:prepare-review` keeps the comment.
- **A revdiff review can relaunch in your editor.** Where the review carries a draft, the Review box offers **Relaunch in `<editor>`** beside `approve` and `reject`. Choosing it starts the review over in your editor, where what you save is the draft, with any notes you left shown below it. It's the way back from `ZD`.
- **`/anchor:review` starts with open feedback.** On your own CR with unresolved threads, it offers `/anchor:resolve-feedback` before a new pass. On someone else's, it checks each open thread against the latest head first and doesn't raise them again as new findings.
- **A CR with unrelated changes says so.** When the changes on a branch don't depend on each other, `/anchor:prepare-review` opens the Review guide with a line naming them and gives each its own group, so a reviewer can take one at a time.
- **Reviews check the docs.** A new review quality, Documentation, flags a README, guide, or usage example the change leaves wrong, and, where the repo keeps a changelog, a change it doesn't record the way its recent entries do. Drop it from `templates/review-qualities.md` if you don't want it.
- **Reviews flag less.** The default review qualities ask only for findings with a cost: a bug, an exposure, behavior the description doesn't match, or a decision that's expensive to reverse. Style preferences and nits are out unless you add them to the template. A review with nothing to say ends in one line.
- **Self-review findings no longer post as threads on your own CR.** File them with `/anchor:issue` instead; `/anchor:review` offers to for each finding you mark that way.
- **CR descriptions close the issues they resolve.** `/anchor:prepare-review` references each one with `Closes #<n>`, so merging the CR closes the issue.
- **Each tenet on the docs home page has its own link** (`#/?id=tenet-confirm`, `tenet-review`, `tenet-attribution`), so you can point someone at one directly. The "What's new in 1.x" page is gone; this changelog covers the same history.
- **A commit's review explains the change on its lines.** Before `/anchor:commit` opens revdiff, it leaves a short note on each hunk you'd stop to ask about: what it weighed, a constraint the code doesn't show, a spot it wants you to check. Edit one to correct it or comment, and the edit goes back to the agent; deleting one does nothing, so you can clear notes as you step through. The notes are ephemeral: they expire along with the review round, and none of their text goes into the code or the commit message. On your own CR, `/anchor:review` hands each kept finding's reason to that review, so the reasons you read in the round come back on the lines that land. A difftool or editor review opens without the notes, and they're listed in chat instead. The notes go in with the review's own launch, so placing them isn't a step you watch run before it.
- **The reply that opens a review is shorter.** It says where the review opened (a split, a popup, an overlay) and gives four rows: the CR as `repo#12` or `repo!12`, linked; the size; the tool; and what approving does next. How to answer is in the review itself.
- **A revdiff review's `(context).md` leads with what the change is and how big.** The title comes first, then the repo, the base commit as `@` and its link, and the change's size. The instructions follow in one **Review** box set off by blank lines: `[` and `]` for the previous and next change, `a` and `A` to annotate a line or a file, how to finish (a single note saying `approve` or `reject`), what each choice does, and how to hide the hints (tell the agent "hide hints", or set `anchor.hints` to `false`), which shrinks the box to the choices. A review round's and a batch's table carry the same box, with how to answer each item in it, and an editor review names the keys that switch to revdiff. The size bars are a third of the width for a change up to 100 lines, two thirds under 1000, and full width beyond, rescaled each round. The commit body and, on a re-review, the reply table follow. No line is spent on a table rule or an empty fence.
- **A review of one drafted file opens with `(context).md` too.** A CR description, issue body, or release notes reviewed in revdiff opens in a scratch repo beside a `(context).md` carrying its title, size, and Review box, the same as a commit's review. Your checkout is untouched, and the scratch repo is removed when the review closes.
- **A batch across repos names each item's repo in its path**, as `issues/<repo>/<number>.md`, so two repos' issues with the same number can't be mistaken for each other.
- **A note on `(context).md` keeps its line.** It comes back with the text it sat on, so a note about the keys or the size is read as a note about the review, not as a change to the commit message.

### Fixed

- **`/anchor:commit` pushes a branch created from `origin/main`.** A branch started with `git switch -c <branch> origin/main` tracks `origin/main`, and the push after an approved review was refused. It now pushes the branch under its own name and points its upstream there, with no git setting needed.
- **`/anchor:commit` doesn't amend another branch's commit.** On a new branch cut from another pushed branch, its first commit is a new commit rather than an amend of that branch's tip, and the commits it reviews and pushes are only the ones not on the remote yet.
- **What you save in an editor review is what gets published.** When you edit a CR description, commit message, issue body, or release notes in your editor and save, the draft file the skill publishes from now holds your text. Before, a paragraph you deleted could still reach the CR, commit, issue, or release, because the skill wrote from the draft as it stood before the review. Closing without saving, emptying the draft, rejecting it, or an editor that fails leaves the draft as it was.
- **`/anchor:commit` can commit without pushing.** Ask to look at the commit before it goes out, or to push later, and it commits and stops there. Run `/anchor:commit` again with nothing staged to review the commit and push it.
- **A force-push from `/anchor:commit` is its own question.** Approving the review approves the change; when the push after it would rewrite the branch, the agent asks separately, naming the branch and why its history moved. `commit.sh` refuses `--force-with-lease` on a new commit or a push of existing commits unless `--rewritten-history` says the branch was rewritten, so a new commit can't become a force-push because a rebase was pending.
- **`/anchor:prepare-review` writes a description only to the CR your branch backs.** A description write sent with another CR's number, such as one guessed before the new CR's number came back, replaced that CR's description whenever you had edit access to it. The write now checks the CR's source branch and refuses one that isn't your checkout's, and the skill opens the CR, expands its links, and writes its description one step at a time. Before writing, it saves the description the CR held to `.git/anchor/backups/`, so a write can be put back.
- **Editing an issue, CR, or milestone saves it first.** `/anchor:issue` updates and batch edits save the item as the forge holds it (title, body, labels, milestone, state) to `.git/anchor/backups/`, and check it's the item you approved, so an edit can be undone: ask the agent to put it back. Marking a CR ready and writing its Review status save it the same way.
- **An edit made with `e` in revdiff is kept.** In a review of a CR description, issue body, or release notes, what you save becomes the draft, and it comes back for approval as edited. It used to be thrown away when the review closed.
- **An editor review ends with a chord.** In Helix or Vim, `ZZ` approves the draft, `ZQ` (Vim's own quit-and-discard) rejects it, and `ZD` saves it and reopens it in revdiff to annotate. Helix takes them from a config `anchor` writes beside the draft, merged over your own, so the rest of your setup is untouched. Switching to revdiff is now exit code 3 (it was 2), and exit code 1 rejects, so Vim's and Helix's own `:cq` rejects too, as it aborts a git commit. An editor that crashes also exits 1, and reads as a rejection: nothing is published. Quitting without saving (`:q!`) no longer stops the flow silently: the agent asks whether to accept, reject, or reopen, and anything you type instead is read as the change you want.
- **You choose a revdiff review's verdict in `(context).md`.** Quitting with `q` and nothing to say used to approve, so a reviewer quitting to get out approved the change, and in a batch sent every item. `(context).md`, and a batch's or review round's table, now has a Review box: leave a single note saying `approve` or `reject`, then quit with `q`. An `approve` anywhere counts. If you approve and also leave other notes (anything but a plain `ok`, `lgtm`, or 👍), the agent applies them and opens a review of only what they changed for you to approve. In a batch or review round, your notes on items ride with the approval, and the `approve` goes in `(context).md`, since a word on an item answers that item. Other notes go back for a revision you review again. Quit with no note of your own, or choose both, and the agent asks which you meant. `Q`, which threw your notes away and also read as approval, does nothing in an anchor review.
- **The first commit to a repo can be reviewed.** `/anchor:commit` failed with `fatal: ambiguous argument 'HEAD'` on a branch with no commits. It now reviews the change against an empty tree, and doesn't offer a squash.
- **A Review-guide link whose token holds a parenthesis is caught before the CR is written.** Written without angle brackets, the link ended at the token's own `)`, still resolved, and left the rest of the token as stray text after the link. `/anchor:prepare-review` now reports it and asks for the angle-bracket form.
- **You see the commit message before you approve it in a diff viewer.** Some diff tools show the commit message beside the diff and some don't, so anchor repeats it in the reply that opens the review.
- **Writing on the message in revdiff no longer approves the original.** A changed message block comes back as feedback on the message, and nothing is committed until you approve a revision.
- **A squash commits the message you reviewed.** The combined message is written before the review opens instead of after it.
- **A message-only amend shows the new message.** It's printed in full, and one question approves both the text and the force-push.
- **`/anchor:resolve-feedback` reviews its fix commits.** Each round of feedback opens one diff and message review, the same one `/anchor:commit` runs, before its fixes are committed and pushed.

## 1.18.1

### Changed

- **Task lists name the work, not the step number.** `/anchor:review`, `/anchor:merge`, `/anchor:release`, and `/anchor:resolve-feedback` no longer show gaps like "Step 1, 3, 4" for steps they don't track.

### Fixed

- **A review that didn't run can't be approved by accident.** When the review tool fails, the reply opens and closes with an error banner saying nothing was published, and asks you to retry, stop, or publish explicitly without a review. A bare "ok" no longer commits or pushes.
- **Skills no longer print "No such tool available" on load** in sessions without the task tools. They skip task tracking instead.

## 1.18.0

### Changed

- **agterm reviews open without switching tabs.** A review now opens on the session that asked for it and waits there, instead of switching agterm to that tab while you're working in another. The session's sidebar row shows the blocked status until you visit it or the review closes.
- **A review says which step opened it and what approving does.** The review's header (revdiff's `i` popup, or the notes below the scissors line in your editor) now starts with the skill that opened it, such as `/anchor:commit`, and what happens when you approve, such as "commit this change and push it". revdiff's popup shows the header as plain aligned text, without stray `**` and `#` characters.
- **Editor reviews open on a named buffer.** The buffer is named for the repo, branch, and artifact (`anchor@add-retry.commit-message.txt`) instead of a random temp path, so your editor's status line says what you're reviewing. In helix, the status line shows that name rather than a temp path. Below the scissors line, the diff labels its sides `current` and `draft` instead of temp paths.

## 1.17.1

### Changed

- **`/anchor:prepare-review` re-checks every checkbox in your team's CR template instead of keeping the ticks it finds.** A box ticked in the template or in the CR's current description is no longer carried into the draft. Each claim about the change is checked against the diff, test runs, or the pipeline: ticked when true, unticked when false, and dropped when nothing can confirm it, with the dropped items listed so you can put one back.

## 1.17.0

### Changed

- **`/anchor:review` opens with a short summary instead of every finding.** Findings are ranked by severity and grouped by category, with your own comments first. You then decide what to do with each group (post or fix, show it, pick from it, or drop it), and only the findings you keep are shown in full before anything posts.

## 1.16.0

### Added

- **Reviews open in agterm.** From an [agterm](https://github.com/umputun/agterm) session, a review opens in a floating overlay on that session and closes when you quit the tool. It needs `agtermctl` on your `PATH`.
- **A review can open in a terminal `anchor` doesn't script.** Set `ANCHOR_HOST_RUNNER` to a program that runs a command in a terminal you can see. See [Where a review opens](https://chris-peterson.github.io/anchor/#/guides/configuring?id=review-hosts).

### Changed

- **`/anchor:commit` runs your `verify` skill as its test step** when one exists, so the suite runs once instead of twice.

### Fixed

- **A partly staged file commits as it is staged.** `/anchor:commit` used to fold the hunks you left unstaged into the commit. The review now shows what is staged, and the commit stops if that changes after you approve.

## 1.15.2

### Changed

- **`/anchor:merge` asks with a prompt you pick from.** Marking a draft ready, merging past open review threads, and the final merge confirmation are now choices you select, not a `yes` / `no` you type.
- **`/anchor:merge` runs two commands instead of a dozen.** One reads the CR, your checkout, every gate, and the merge method; the other merges, cleans up the branch, and pulls the result. The gate table and the confirmation are what you see.

### Fixed

- **A merge only lands the head you reviewed.** The merge passes the CR's head SHA to the forge on GitHub and GitLab, so a commit pushed after the gates were read makes the merge fail instead of landing unreviewed. On GitLab it also turns off the auto-merge `glab` enables while a pipeline is running.

## 1.15.1

### Changed

- **One pipeline report per line of work.** When a newer pipeline supersedes one `anchor` is still watching (a fix pushed to the same branch, a merge landing it, a release dispatched on it), `anchor` stops the older watch, says so, and reports only the newer pipeline.

### Fixed

- **A pipeline watch given a short sha finds its runs.** `--sha 5a5a0b3` used to report no pipeline for a commit whose runs had passed; the sha is now resolved to the full commit first, and one that names no commit fails with that value in the error.

## 1.15.0

### Added

- **The guides have an index of their own.** [Guides](https://chris-peterson.github.io/anchor/#/guides) says what the standing judgment behind each artifact is and which skills read it, grouped so a section is linkable on its own — the [prose guides](https://chris-peterson.github.io/anchor/#/guides?id=prose) that set the voice of every commit message, CR description, issue body, and set of release notes are one link to hand someone. The sidebar carries the whole set, including the two review guides it had been leaving out.
- **The docs site opens with [Getting started](https://chris-peterson.github.io/anchor/#/getting-started)**: how to sign each forge CLI in, the token scopes each one needs when a token is unavoidable, and the permission setting (`"defaultMode": "default"`) that makes every step wait for you.

### Changed

- **Feedback you type in chat while a review is open holds the flow until the review closes.** `anchor` acknowledges it and says the review is still open. Once you close the review, it applies both your chat feedback and what you left in the review, then opens a second review, even when the first came back approved.
- **A comment on an approving review that asks for follow-up work gets it done.** Approve with *file an issue for this* and `anchor` files it through `/anchor:issue`, instead of printing the comment and moving on.
- **Every `anchor.*` key now reads `anchor.<qualifier>.<setting>`.** The qualifier says what a setting applies to — an artifact type (`cr`, `commit`), a forge (`github`), a destination host (`github.com`), a skill, a review mode — the setting says what is set, and a bare `anchor.<setting>` is the base that applies where nothing narrower does. The qualifier used to be a camelCase prefix on some settings (`crVerbosity`) and a subsection on others (`anchor.edit.tool`), so which shape a key took was unpredictable and there was no room at all for a qualifier nobody had anticipated. `anchor.crVerbosity` is now `anchor.cr.verbosity`, `anchor.mrRules` / `anchor.prRules` are `anchor.gitlab.rules` / `anchor.github.rules`, and the rest are listed under [Renamed keys](https://chris-peterson.github.io/anchor/#/guides/configuring?id=key-migration). **This breaks existing configuration.** A key set under an old name no longer does anything; `anchor` reports it and names its replacement so you can move it. Nothing is carried over automatically — `mrRules` / `prRules` were overrides of the CR rules alone, where `anchor.gitlab.*` / `anchor.github.*` qualify every artifact going to that forge, so carrying them would apply a rule you wrote for CR descriptions to your commits and release notes too.
- **Settings can now be qualified by forge.** `anchor.github.rules` applies to everything bound for GitHub, not just CR descriptions — which is what the old `prRules` covered. Most-specific wins — forge, then artifact type, then the base — and each setting resolves on its own, so a forge-qualified verbosity leaves the rules key alone.

### Fixed

- **A mis-cased qualifier is reported rather than silently inert.** `git config` folds a section and a key but holds a subsection exactly as written, so `anchor.CR.verbosity` sets a key no read of `anchor.cr.verbosity` ever finds — it looks set and does nothing. `anchor` now names the key and the spelling that would be read. The old two-level names were folded whole, so this trap is new with the shape and worth knowing about.

## 1.14.0

### Added

- **`/anchor:merge` now waits on the pipeline the merge starts.** The gates read the branch's pipeline, which proves the change in isolation; the commit the merge writes to the default branch is the one that deploys, publishes, or releases it. That run is watched to a terminal state and reported without you asking, on the SHA the forge said it landed — so a squash or a pull that couldn't fast-forward still reports the right run. Turn it off with `git config anchor.merge.watchPipelineAfterPush false`, the same key the pushing skills use.

### Changed

- **`/anchor:merge` says less.** Its whole output is the repo and CR, the gate table, the merge confirmation, the result line, and the pipeline. The merge method reaches you as the confirmation prompt rather than a paragraph in front of it, a setting that left the default standing goes unmentioned, and an alarming-but-meaningless line from the forge CLI is no longer explained back to you.
- **A drafted issue now says where it is about to land.** `/anchor:issue` heads the approval with a link to the destination — the project's issue list when filing, the issue itself when updating — followed by the title and then the labels and milestone. Filing against a repo other than the one you're standing in is visible before you approve it, rather than after the URL comes back.
- **The docs site leads with what `anchor` will and won't do under your name.** The home page now states the three approval tenets up front — nothing publishes until you have read the exact words, a review that didn't happen is not an approval, and no AI attribution — each citing the requirement that holds it.

## 1.13.0

### Added

- **The rest of the lifecycle announces itself.** Filing an issue, pushing a commit, marking a change request ready, merging it, and publishing a release each print one machine-readable line naming what happened and where — alongside the CR lines that already did. A sibling plugin can now follow a change from filed to shipped without `anchor` knowing it exists, and a machine where nothing is listening pays nothing for it. What each key carries is on the [events page](https://chris-peterson.github.io/anchor/#/events).
- A pushed commit's line carries a link to the commit on the forge, so what a sibling records is something a person can open. Built from your `origin` whatever shape it has — HTTPS, SSH, `ssh://` with a port, a GitLab subgroup — and a token embedded in that remote is dropped rather than announced.

### Changed

- **The draft flag comes off the same way wherever you clear it.** `/anchor:review`'s self-review handoff and `/anchor:merge`'s draft gate both read the flag before touching it, so a change request a teammate marked ready in the meantime is reported as already ready instead of as something this run did.

### Removed

- **`anchor` no longer calls `tack`.** Merging ran `tack done` and `tack deliverable`, and releasing ran `tack link add` — steps that named one consumer inside `anchor`'s own flow and did nothing on a machine without it. Those two facts are `cr.merged` and `release.created` now, so a work tracker picks them up by listening rather than by being called. Nothing to configure, and `anchor` declares no dependency on tack.

## 1.12.0

### Added

- **Change requests announce themselves to the rest of the suite.** Opening a CR through `/anchor:prepare-review`, or changing one that already existed, now prints a single machine-readable line naming what happened and where. A sibling plugin can react to it without anchor knowing that plugin exists, and a machine where nothing is listening pays nothing for it. The format and the rules are the [plugin interop contract](https://github.com/chris-peterson/claude-marketplace/blob/main/authoring/plugin-contract.md).

### Fixed

- **Quitting a review records the verdict you gave.** About one review in fifteen came back `pane-closed` — "nothing was graded, re-run to review again" — with the verdict and every annotation sitting unread on disk. Quitting the viewer is what closes its pane, so an ordinary `q` writes the result and takes the pane down in the same breath; the wait polls the pane once every fifteen seconds, and a quit landing in that second was read as a review abandoned. The result is read once more before the wait gives up on it.

## 1.11.0

> [!WARNING]
> **One-time setup — name the review tool you want.** Which tool a review opens
> is now yours to set, one key per shape:
>
> ```bash
> git config --global anchor.edit.tool hx        # the editor an `edit` review opens
> git config --global anchor.diff.tool revdiff   # the viewer a `diff` review opens
> ```
>
> Set `anchor.diff.tool` even if `revdiff` is what you already had — nothing
> assumes it any more. Absent that key, a `diff` review falls through to git's own
> `diff.tool`, so a `diff.tool` you set long ago for `git difftool` is what opens;
> with neither set, the review tells you which key to set rather than opening
> anything.

### Changed

- **Diff reviews open wherever editor reviews already did.** A review that needs a terminal takes the first host it can reach — a tmux popup, or an iTerm2 split of the calling session — and both shapes of review reach the same set. A `diff` review could only ever open the iTerm2 split, so in tmux it reported `no-verdict` and left you reviewing in chat while an `edit` review in that same session opened a popup fine. Nothing to configure; the hosts are ranked and the session picks.
- **Name the viewer you want — `anchor` no longer picks one for you.** `anchor.diff.tool`, then git's own `diff.tool`. With neither set, a `diff` review tells you which key names a viewer instead of reaching for `revdiff` on your behalf, and a viewer you named but haven't installed is reported by name rather than quietly swapped for another. `revdiff` is still the recommendation, and it gets there the same way any other viewer does: because you named it. A tool you didn't choose returns a verdict recorded as yours, which is the one thing a review shouldn't manufacture.
- **A GUI editor missing its wait flag says so.** `code` without `--wait` returns the instant it hands the file over, so there is nothing to save — and the review used to report that as closing without saving, which is a decision you never made. It now names the editor and the flag it needs, and `anchor` reads `-W` on BBEdit and `-f` on gvim alongside the `--wait` and `-w` it already knew.
- **A review that didn't finish says what happened, in your terms.** An editor that closed unsaved, a viewer that isn't installed, a pane that went away — each is reported as itself, rather than by where `anchor`'s own guidance puts it. Leaving the editor without saving is also named as re-openable, since the draft is intact and saving is what approves it.
- A review reports whether it can open by asking both halves of the question. A viewer that's installed with no terminal to render it in now says so up front, where it used to report itself available and then fail with `no-host` a step later.
- The change request is opened at the end of `/anchor:prepare-review`, carrying the description you approved. It used to be opened first, because the Review guide's deep links anchor to a URL that doesn't exist until the CR does — so a merge request appeared under your name holding the commit body, and the real description replaced it a few minutes later. The links are now written as placeholders that resolve against the diff, which needs no URL, so the whole description is drafted, checked, and reviewed before anything reaches the forge. What lands is what you read.
- Review-guide deep links point at what you named, not at a line number you counted. A bullet's destination is the path plus a distinctive piece of the line you mean — `[scripts/deep-links.sh](anchor:scripts/deep-links.sh#--resolve)` — and `anchor` finds the line and builds the forge URL. A hand-read number still resolves, so a drifted link scrolls the reviewer to a line the bullet isn't describing and nothing about the rendered link says so; seven of the thirteen links in one description had gone that way, five onto blank lines. Nothing is guessed: a piece of text matching several changed lines lists them with their content so you can pick a longer one, and one matching none says whether it's a typo or a line this change didn't touch.
- Reviews open in your own `diff.tool` if you've set one, and what you edit in the tool is the review. A difftool has no way to leave an annotation, so anchor snapshots the files before opening it and compares them after: a fix you type into the code is already in your tree, a question you leave in the file's own comment syntax comes back as feedback to answer, and a `TODO:` is read the same way. No marker convention, nothing to strip — anchor sorts the fixes from the questions and takes the comment lines back out before committing. Quit without touching anything and the review is approved. `anchor.diff.tool` still names a viewer directly.
- A review has two axes now, and only one of them is yours to set. The **shape** — `edit`, where you're handed the draft and what you save is the artifact, or `diff`, where you're shown a changeset and comment on it — follows what's being reviewed, with no key, because which shape fits is a fact about the change rather than a taste. The **tool** that runs the shape is the part you pick: **`anchor.edit.tool`** for the editor (above `core.editor` and the rest of git's chain), **`anchor.diff.tool`** for the viewer, falling through to git's own `diff.tool`. `anchor.reviewBackend` held a shape and a tool in one slot, which left nowhere to name a second diff viewer; it no longer does anything, and says so once, naming the two keys that replaced it.
- Which review tool opens follows what you're reviewing, not which skill asked. The editor takes a single file with no prior version — a new issue body, a description on a CR that has none, release notes with an empty baseline — because there is nothing to diff and a viewer would mark every line as added. Everything else takes the diff viewer, a git range included, since a base to compare against is what per-hunk annotation is for. `/anchor:issue` now opens the editor to file a body and the diff viewer to revise one, and a description re-opened after review lands in the viewer, where what the feedback changed is legible.
- Saving is what approves a draft in the `editor` tool, and quitting without saving is what stops the flow. Emptying the buffer was the only abort before, which is an awkward gesture to reach for on purpose and an easy one to hit by accident; quitting, meanwhile, approved, so an editor left open behind another window and closed later graded the draft as read. Save it — unchanged if it already reads right — and what you saved is the artifact. Emptying it still aborts, and so does exiting non-zero (vim's `:cq`).
- A draft you saved survives the pane closing under it. The verdict is read from the buffer now rather than from how the editor left, so losing the terminal after a save no longer discards what you wrote; only a pane closed before any save reports `pane-closed`.
- The suggested terminal editor for reviews is [helix](https://github.com/helix-editor/helix) (`hx`).
- The backlog survey is `/anchor:backlog`. It sat one letter from `/anchor:issue`, so the skill that reads and the skill that writes were told apart by a plural — in a listing, in the docs sidebar, and in whatever you typed. The name now says what it surveys. Same behavior, same ranking; `/anchor:issues` no longer resolves.

### Fixed

- A review with nothing to edit points at the flag that fixes it. Asking for `edit` mode on a changeset reported the right problem and then named `anchor.<skill>.reviewMode` as the remedy — a key nothing reads, since the shape follows what's being reviewed. It names `--mode diff` now.
- A deep link the browser can't resolve is caught rather than passed. The link checker questioned an anchor's line number and took its shape as given, so `#<hash>#L743` — what appending a familiar `#L<n>` to an anchor that already ends in a hash produces — came back clean while dropping the reader at the top of the diff. Six links shipped that way in one description. The checker now rejects a line part in any shape the forge won't resolve, per forge, with a bare file-level link still passing.

## 1.10.0

### Changed

- With no editor configured, a review opens the one `git commit` opens — usually `vi`, in the pane `anchor` labels and focuses — rather than a VS Code window behind your terminal. `anchor` reached for a blocking VS Code first because a terminal editor needed a terminal nothing was putting up; it puts one up itself now. Where it can't (a plain SSH session, a CI step), VS Code is still what answers. Set `core.editor` to name your own and both rungs step aside.
- A review that opens something you didn't choose says so, and names the key that would choose it. Nothing about the resolution ladder is visible from inside the tool it lands on, so the launch message carries one line for the defaulted half — the backend, the editor, or both — and stops once you've set one.
- A drafted document opens in a buffer named for what it is: `.md` for a change-request description, issue body, or release notes, `.txt` for a commit message. The buffer carried no extension, so an editor opened markdown as plain text with its preview out of reach.

### Fixed

- A review that never got to answer says what happened instead of quoting an exit code. Closing the review pane rather than quitting the editor reported "the editor exited 125" — a status the editor never returned, since it was still running when its terminal went away, and one that stood for two other causes besides. The three are named now (`pane-closed`, `no-pane`, `no-host`), a closed pane comes with the remedy, and your draft is intact either way.
- A pane closed mid-review is offered again rather than walked through in chat. The tool works and the draft survives, so descending the fallback ladder there replaced an editor with a chat transcript of the same thing.

## 1.9.2

### Changed

- Opening a review tells you what is in it. The launch message now carries a table of the files under review and how much each moved — or, for a drafted issue, CR description, or release notes, the artifact and its sections — with the repo, the branch or change request, and the tool about to draw them. A diff viewer shows one file at a time and an editor shows one buffer, so the set was the one thing nothing put in front of you before you started grading it.
- The 1.6.0 and 1.6.1 changelog sections say what those releases do. Both were published from generated notes — three PR titles in one, a bare compare link in the other — so neither told you whether the release affected you. They are rewritten from the changes in their ranges, in the shape the rest of the changelog uses.

### Fixed

- The link a push prints is no longer offered as the way to open a change request. GitHub prints `Create a pull request for '<branch>'` on a new branch's push and GitLab a `merge_requests/new` URL; that form lands the CR non-draft, with the project template's checklist intact and no Review guide, and leaves the writing to you. `/anchor:prepare-review` is what `/anchor:commit` hands off to.
- A review pane takes the keyboard when it opens. iTerm2 creates a split made through AppleScript without selecting it, so the review drew beside a terminal that went on taking the keystrokes meant for it, and reading the diff started with finding the pane and clicking into it.
- A review pane runs in the repo the review is about. The pane starts in whatever directory iTerm2 hands it, so a review of a repo other than your working directory — `--repo`, or a `/anchor:*` run against a named project — re-resolved the git range over there and drew that repo's diff, or nothing at all where it happened to be clean.

### Other

- Contributors get `just check`, which runs the generators and shows what the projection job would commit — the recipe every sibling plugin already answers to.

## 1.9.1

### Fixed

- A review pane carries the tab label of the session it split from, behind a 👀 saying a review is waiting there. The pane opens focused and iTerm2 draws the tab from whichever session holds the focus, so a tab titled from session variables — the way `beacon` labels one — went blank for as long as the review was open.

## 1.9.0

### Changed

- Reviews open in a split of the terminal session you called `anchor` from, instead of a separate window. A GUI editor no longer opens a tab behind the terminal you are watching, and a skill waiting on a review names the tool it opened rather than appearing to have skipped the step. **`revdiff` reviews need a session `anchor` can split, which today means iTerm2** — anywhere else the review reports `no-verdict` naming what is missing, rather than dying inside the viewer.
- An open review waits as long as you take over it. The elapsed-time cap is gone: a cap generous enough not to interrupt guarded nothing, and what it reliably did was discard a draft mid-edit. The wait now ends early only when the pane closes without returning a result.

### Fixed

- `/anchor:prepare-review` stops when there is nothing to review. On the default branch with a clean tree and nothing ahead there is no branch to open a change request from, and the recon script now exits non-zero instead of reporting that as a state a caller can read past — so a chain of commit, prepare-review and release no longer runs the release with the change-request step silently dropped.
- The configuring guide's key reference is readable. Each `anchor.*` key is its own section now — the `git config` example as a code block, the explanation across the full width — because as a table the column carrying every explanation was sized to a fraction of the page, and on macOS overlay scrollbars made the overflow read as an absent column. The Defaults table stays as the index and links into them.

## 1.8.0

### Added

- `templates/review-qualities.md` states what `/anchor:review` looks for — correctness, style, security, simplicity out of the box — and is yours to edit. Each listed quality is read against the diff by its own agent, so adding one widens the review and dropping one narrows it, with no other change.
- `/anchor:review` on your own change request runs as a self-review: the findings become a working-tree fix list, nothing is posted, re-reviewing the fixed diff is a loop inside the run, and it ends by offering to mark the CR ready and request reviewers — the handoff no skill owned before.

### Changed

- `/anchor:release` recognizes a release workflow run by hand. A workflow whose only trigger is `workflow_dispatch` now reads as `dispatch-triggered` — CI owns the bump — instead of `bump-commit`, so the skill commits the notes and dispatches the workflow rather than hand-editing the version manifest and publishing nothing. It passes the level by the input name the workflow declares, and a workflow carrying `workflow_dispatch` alongside `release:` or a tag trigger keeps the model that trigger names.
- A repo that documents how it publishes outranks what `/anchor:release` infers from its CI triggers. Where `AGENTS.md` or `CONTRIBUTING.md` states a publish path, the skill reads it, follows it, and says in one line that it did; a repo documenting nothing behaves exactly as before.
- Review backends now default per skill. `/anchor:prepare-review`, `/anchor:issue`, and `/anchor:release` review one drafted document, so they open it in your editor and take whatever you save as the artifact; `/anchor:commit` and `/anchor:review` review a changeset and keep `revdiff`. Set `anchor.reviewBackend`, or `anchor.<skill>.reviewBackend`, to name one tool for everything as before.
- The editor a review opens resolves past git's own chain: with no `core.editor`, `VISUAL`, or `EDITOR` set, `anchor` reaches for a blocking VS Code on your `PATH` (`code --wait`) and then git's compiled default. A session exporting `GIT_EDITOR=true` — the common agent-harness shape — no longer means no editor at all.
- A review re-opened after `changes-requested` compares against the draft you graded, not the description the forge holds, so the second pass shows what your feedback changed.
- The build tooling moves to shipyard v2. A projection job commits `plugin.json`, `hooks.json`, and `suite.describe` to the branch on every push, so a committed artifact matches its source at all times instead of only after a release; `scripts/shipyard` and the `just check` / `plugin-json` / `describe` recipes are gone, and seeing the projection locally is `just generate`. Releases are dispatched with a bump level rather than triggered by publishing a tag.

### Removed

- The `moor` review backend. `anchor.reviewBackend=moor` now fails as an unknown backend — set `revdiff` or `editor`, or unset the key for the per-skill default. A commit message edited inside the review tool goes with it; the `editor` backend still returns one. Nothing produces the `incomplete` verdict any more, since per-hunk review tracking was moor's.
- The `difftool` result shape (`backend: "difftool"`, DIFF-10). It existed because moor's adapter reached moor through `git difftool`, so a plain difftool left on screen had to be reported as shown-but-ungraded; no backend reaches a difftool now.
- Worktree isolation. `scripts/worktree.sh`, the `--worktree <path>` flag on every helper, and `guides/worktree-isolation.md` are gone; a write flow against a repo the session didn't start in now operates directly in that checkout via `--repo <path>`, the same as a read flow; `--repo` takes any checkout, a linked worktree included. Anyone passing `--worktree` gets an unrecognized-argument error — pass `--repo` instead. `RESOLVED_VIA` reports `repo` or `cwd` only, and TARGET-08 is retired (TARGET-09/10 renumber to 08/09).
- `templates/cr-review.md` is gone. Its placement and finding-shape rules — narrowest anchor that carries the remark, one concern per finding, consequence over observation, the reviewer's own wording verbatim — are in the `review` skill, which is where the behavior they govern lives.

### Fixed

- Naming a target repo no longer needs `tack` installed. `/anchor:issue shipyard` run from a different checkout filed against the checkout you were standing in; a name now resolves through `gh` / `glab`, matched on the basename exactly across the hosts you're logged in to. `TARGET_VIA=tack` is now `resolved`, and `TARGET_LOCAL` names the working directory's repo only when its `origin` is the target — so a write flow against a repo you aren't standing in needs `--repo`.

## 1.7.0

### Added

- `/anchor:issue` and `/anchor:prepare-review` label and milestone what they file or open, from the project's own set, adding to what's already there rather than replacing it.

### Removed

- The `anchor` CLI (`scripts/anchor`, `/anchor:anchor`, `/anchor:install-cli`, and its PATH-wrapper freshness check) is gone. Anyone invoking `anchor diff` / `anchor completions` / `anchor install-cli` from a shell, a hook, or another agent has no replacement; the skills call `scripts/review-diff.sh` directly and are unaffected.

### Fixed

- `/anchor:commit` and `/anchor:review` no longer fail when re-staging a path list that includes a deletion or the old half of a rename.
- `/anchor:prepare-review`'s branch-based CR lookup adopts only an open CR, so a reused branch name whose earlier CR merged or closed gets a fresh draft instead.
- Prescribed temp-file commands write to `/tmp` directly so a granted `Edit(//tmp/**)` permission covers them on macOS.

## 1.6.1

### Fixed

- **A commit stages the paths it names, not the whole tree.** Two sessions sharing a checkout meant `git add -A` swept whichever files the other session had in flight into this session's review and into its commit, under a message that never mentioned them — invisibly, since the diffstat and the diff both read as one coherent changeset. `commit-preflight.sh`, `review-diff.sh --local`, and `commit.sh` take a repeatable `--path` relative to the repo root; a foreign index entry is reported as `OTHER_STAGED`, left staged, and kept out of the commit. A `--path` matching nothing stops the flow rather than committing the rest, and an absolute path is refused.
- **A review reads the repo its flags name, wherever they sit in the command.** `review-diff.sh` honored `--repo`, `--worktree`, `--skill`, and `--backend` only ahead of the mode flag, so writing them after it — the natural order once 1.6.0 put the mode first — dropped them and reviewed the working-directory repo instead. A clean repo shows an empty diff, and quitting an empty viewer exits 0, which the flow read as approval. Context flags now parse in one pass over the whole argv, an unrecognized option or stray positional exits 64, and an empty range reports no-verdict instead of opening a viewer. `look-ahead.sh` had the same bug for `--repo`.
- **Uploading an image to GitLab works.** The recipe passed `glab api -F "file=@image.png"`; `-F` is short for `--field`, which JSON-encodes the file and mangles binary content, returning HTTP 400. `--form` sends real multipart data and glab authenticates it like any other call, so the fallback to `curl` with a token pulled from glab's credential store is gone.
- **A dirty tree stops `prepare-review` with that as the message**, rather than diagnosing how the tree got that way.

## 1.6.0

### Added

- **`/anchor:review` reviews someone else's change request.** anchor covered the lifecycle from the author's side; what arrives when a teammate asks for a review is a CR number or a URL, and nothing took one. The skill resolves a CR from a number, URL, or branch, reads the description before the diff, shows every change in the review backend, then posts findings as inline threads on the lines they belong to. The diff is unfiltered and has no skip path, and an `incomplete` verdict halts — a review that saw part of a change and signed off on all of it is worth less than no review. It posts comments and never records a forge verdict: leaving comments and approving are separate acts, and `gh pr review --approve` is reported as yours to run. The head SHA is pinned when the diff is fetched and re-read before the first write, so an author who pushes mid-review gets a refusal instead of comments landing on a diff nobody read.
- **`anchor diff old.md new.md` runs the two-file review from outside a skill.** Anything with two files to compare — a hook, a shell, an agent doing one comparison — had to re-derive `review-diff.sh --files` or go without. Stdout carries the payload and nothing else, so `anchor diff a b > review.json` yields a file jq reads; the exit code says only whether the command ran, never what the review found. `install-cli` writes the PATH wrapper and its zsh completion in one step, and a SessionStart hook reports a wrapper left behind by an older build.
- **Verbosity is a dial per artifact.** `anchor.crVerbosity` steered CR descriptions and nothing steered the rest, so a preference for shorter commit messages or longer issues had nothing to set. Issues, commits, CRs, and release notes now default to 75, 50, 25, and 10 — each step out from the work widens the audience and narrows what they came for. That moves the CR default from 50 to 25; `crVerbosity 50` restores the previous length. Every dial shortens prose and drops nothing: a commit's subject rules and `Refs:` trailer hold at every setting, acceptance criteria are never condensed, and release entries keep their breaking-change migration steps.

### Changed

- **The review backend settles against what is installed.** A configured backend used to name a tool the run then assumed was present. Where the tool is missing, the report names it rather than standing in for it — "the revdiff launcher isn't installed" tells you what to fix. Below a reachable viewer the skills walk a ladder: link the drafted artifact's own file, offer the editor backend where one is reachable, otherwise read the change in the conversation.
- **git's difftool is off the review-backend menu.** A difftool puts the diff on screen and then reports no verdict, so the flow ended in the same question an absent viewer would have asked — except you had now read something, making it "you saw it, approve?". That turns a tooling failure into an approval, which is what the verdict contract exists to prevent. Nothing degrades into it, and it is not selectable.
- **The docs home page is generated from `plugin.yml`** instead of restating it, so a skill's own description and the page describing it cannot disagree. What stays hand-written is what only a person can say: the lifecycle diagram, the session previews, the quickstart, and why these skills exist.

## 1.5.0

### Added

- `/anchor:prepare-review` now finds the CR template a repo *inherits* instead of
  only one committed to the repo. Teams that keep a single template above their
  repos — a GitLab parent group or the instance, an organization's GitHub
  `.github` repo — were getting `anchor`'s default narrative and losing their
  required sections, with nothing said about it. A repo's own template still
  wins, and on GitLab the project's default-description-template setting outranks
  both, matching GitLab's own precedence. Set `anchor.crTemplateRepo` to name a
  repo to fall back on when the forge supplies nothing.

- Where more than one template applies, `default.md` wins and otherwise you're
  asked which to use. Previously whichever the glob returned first was composed
  into, so a repo shipping `default.md` beside `hotfix.md` could get either one,
  and which one differed by platform.

### Fixes

- GitHub PR templates at the repo root, under `docs/`, and in a root or `docs/`
  `PULL_REQUEST_TEMPLATE/` directory are now honored. GitHub accepts all six
  locations; `anchor` read only the two under `.github/`.

- A PR opened on GitHub now reports whether its source branch will be deleted on
  merge, and `/anchor:prepare-review` offers to turn the repo setting on. GitHub
  carries no per-PR branch-deletion preference — only the repo-wide
  `deleteBranchOnMerge` — so unlike a GitLab MR, which the create call sets
  `--remove-source-branch` on, a PR carried nothing, and the branch survived any
  merge that didn't go through `/anchor:merge`. The docs asserted the create step
  had set it on both forges.

### Other

- `/anchor:commit` names the diff review as a step of the skill, so a session
  stops offering to show you the changes as something separate beforehand, and a
  commit that lands straight on the default branch is described as landing with
  no CR rather than as skipping review. `anchor` uses "review" for two different
  things — the diff you approve inside `/anchor:commit`, and the change request
  someone else reads — and nothing in a session had told them apart.

- Requirement categories in `SPEC.md` are spelled out: `TGT`, `CMT`, `FDBK`,
  `FORG`, `REV` and `PIPE` become `TARGET`, `COMMIT`, `FEEDBACK`, `FORGE`, `DIFF`
  and `CI`. This only reaches you if you cite `anchor`'s requirement IDs;
  already-shipped changelog entries keep the IDs they shipped under.

- The docs site's "What's new in 1.x" page carries the 1.x changes in the table
  readers actually read, and no longer names `moor` as the default review
  backend — `revdiff` has been the default since 1.4.0.

## 1.4.0

### Changed

- The default review backend is now `revdiff` instead of `moor`. Reviews open in
  a terminal overlay next to the session rather than a separate GUI window, and
  hg and jj repos get a review at all. Set `anchor.reviewBackend moor` to keep
  the GUI reviewer, its per-hunk review tracking, and the in-tool commit-message
  edit — nothing about that backend changed.

- Review through moor now names the sidecar with `REVIEW_CONTEXT` instead of
  `MOOR_CONTEXT`, matching the tool-neutral name moor itself adopts in its next
  release. **This requires a moor newer than 0.16.0**: against 0.16.0 the sidecar
  goes unread, so every review comes back `no-verdict` and the skills ask you to
  decide in chat instead of reading moor's comments.

- Review comments no longer carry a severity. moor stopped grading them, so the
  normalized contract drops `severitySource`, the per-comment `action`, and
  `capabilities.gradedSeverity`; the verdict alone decides whether feedback
  blocks. In practice a `changes-requested` review now means *every* comment is
  the ask, and an `approved` one with comments leaves them to you as follow-ups
  — instead of two answers, a verdict and a per-comment tier, that could
  disagree.

- A review that reports nothing at all now halts instead of proceeding. When the
  review dispatcher exits before printing a verdict — a missing `jq`, a bad
  argument, a backend that died — its silence used to be indistinguishable from
  success. `/anchor:commit`, `/anchor:prepare-review`, `/anchor:issue`, and
  `/anchor:release` treat an unparseable or absent verdict as `no-verdict`:
  nothing is committed, written, filed, or published, and they tell you what the
  output did say.

- `resolve-feedback` shows you every reply body before it posts any of them, and
  waits. Replies go out through your token, under your name, so a reviewer reads
  them as you talking — approving a *disposition* in triage was never approval of
  the sentences, which hadn't been written yet. One gate for the whole set:
  post as drafted, edit the ones you want changed, or skip replying this round.

### Other

- The requirements ledger gains a `CONFIRM` category, stating once that every
  artifact anchor writes — commit message, CR description, issue body, thread
  reply, release notes — is approved as written before it publishes under your
  name. All six requirements describe behavior the skills already had; coverage
  goes 153 → 160.

- The docs site's review walkthrough renders a plain diff rather than one
  backend's window, so it no longer presents moor as if it were the review step
  itself.

## 1.3.0

### Features

- **A push now tells you whether CI went green.** `/anchor:commit`,
  `/anchor:resolve-feedback`, and `/anchor:prepare-review` each watch the pipeline
  their push triggered and report it, instead of ending at the push and leaving
  the result for you to remember to check. It reports once per pipeline, so
  opening a CR on a commit that was already reported stays quiet, and it stops at
  a 30-minute ceiling rather than waiting on a pipeline that never settles. Turn
  it off with `git config anchor.watchPipelineAfterPush false`, or per skill with
  `anchor.<skill>.watchPipelineAfterPush`.
- **Pipeline reports show every run and job, in every state.** A commit on GitHub
  has one run per workflow; the report used to fold them into a single verdict and
  break out jobs only on red, so a green report never said which workflows ran and
  a blocked one never said which job held the gate. It's now a table with a row
  per job and an emoji per state, with skipped and waiting split from failed since
  neither is a failure.
- **CR descriptions lean much shorter by default.** `anchor.crVerbosity` sets
  where a description sits between brevity and thoroughness, as an integer from 1
  to 100, and it ships at `50` — so descriptions come out markedly briefer than in
  1.2.0 without anyone configuring anything. `git config anchor.crVerbosity 100`
  restores the previous shape. `anchor.mrVerbosity` / `anchor.prVerbosity` override
  it per forge, the way the `*Rules` keys already do. It's a balance point, not a
  word budget: nothing is counted and nothing is truncated.
- **A short description keeps every section a long one would have.** Verbosity
  abbreviates; it never removes. Which sections a description has stays the
  CR-description template's call, so a section that meets its condition is present
  at every setting, down to its floor. Dropping sections is what
  `anchor.reviewBudgetMins` does, and that it costs coverage is exactly why it was
  the wrong lever for length.
- **A calibration page you pick the verbosity number from.** One real changeset
  drafted at `1`, `25`, `50`, `75`, and `100` — five independent drafts, each made
  with only its own setting — so a number is something you choose by reading output
  rather than by guessing at an adjective. It also records what a low setting never
  cuts: one sentence of *why*, and the Review guide's deep links.
- The two length knobs now say plainly how they differ.
  `anchor.reviewBudgetMins` decides *what a description covers*;
  `anchor.crVerbosity` decides *how much prose the covered material gets*. Turning
  the budget down to get a shorter description was previously the only lever, and
  it dropped content along with the words.

### Fixes

- A GitHub run that ends `stale` is reported as failed. It normalizes to `failed`
  now; the previous mapping didn't match it, so such a run went unreported.

### Other

- The markdown-gotchas guide records that a `<summary>` line is raw HTML:
  backticks inside it ship verbatim, and `<code>` is what renders.
- The spec ledger covers the new behavior — 140 requirements at 1.2.0, 153 now,
  across the pipeline report, the after-push watch, and the verbosity dial.

## 1.2.0

### Features

- **`/anchor:commit` reads the repo before it runs your tests.** A run that turns
  out to have nothing to commit — a push-only run, or a clean tree — no longer
  waits on the full suite first to find that out. Where there's nothing staged the
  suite is skipped outright, since those commits were tested when they were made.
- **One less command before the flow starts.** The commit pre-flight reports the
  checkout it resolved, so the skill no longer spends a separate call working out
  which repo it's in.
- Test-runner discovery stays with the agent rather than moving into a script, so a
  slow suite still reports progress and a failure can be acted on in the same pass.

### Fixes

- **The "What's new in 1.x" page is reachable.** It was returning 404 — the page
  was never tracked in the repo, so CI had nothing to deploy. It now ships, and is
  linked from the sidebar and the home page.
- The lint gate passes again. A test helper carried parameters no caller passed,
  which GitHub's shellcheck reports and a newer local one doesn't.

### Other

- The description now names what anchor covers — issue, change request, review,
  release — in place of "source control", which left out six of the eight skills.
  The same line is used on the docs site, the marketplace entry, and both READMEs.
- Docs prose is consistent about its own vocabulary: `anchor` renders as code, the
  change-request term is used the same way throughout, and "hunk" is gone from the
  pages a person reads (it stays where it names a git mechanism).
- The home page and the "What's new" flow diagram cover the full lifecycle,
  starting at the issue.
- `SPEC.md` matches the reordered commit flow, and the spec ledger is current at
  140 requirements.

## 1.1.2

Fixes the publish step of `/anchor:release` on GitHub, where reaching for an abbreviated commit sha as the release target failed validation with an error that pointed at the tag.

## Fixed

- **`/anchor:release` doesn't hand GitHub an abbreviated commit sha.** `gh release create --target` takes a branch name or a full 40-char sha, and an abbreviated one is rejected at the create: the 422 leads with two errors about the tag (`tag_name is not a valid tag`, `Published releases must have a valid tag`) and puts the actual cause (`Release.target_commitish is invalid`) last, so it reads as a bad version tag. The publish step now leaves the target at its default, the default branch's tip, which the release recon has already established HEAD to be, and a caller that needs to tag some other commit is pointed at the full sha.

## Other

- The forge cookbook's **Publish a release** recipe carries the accepted form of `--target` and the error text it produces, so the next 422 is recognizable from the message alone.

## 1.1.1

Fixes pipeline resolution: a commit's CI run is found by the commit, whatever ref triggered it, and on GitHub the verdict now covers every workflow on that commit rather than whichever one finished last.

## Fixed

- **`/anchor:pipeline` finds the run for a commit even when a tag triggered it.** The lookup asked GitHub for the runs on a branch (`gh run list --branch`) and GitLab for the pipelines on a ref, then matched the commit inside that ref's results. A run fired by a published release or a pushed tag carries the *tag* as its branch, so watching the v1.1.0 release run reported "no pipeline for this commit" for a run that was for exactly that commit. Both lookups now filter by commit sha, so how the run was triggered no longer decides whether it can be found. `--branch` still names a ref, now as the thing whose commit to resolve (an annotated tag works there too).
- **A GitHub commit's verdict covers every workflow on it.** GitHub answers with one run per workflow, so a commit that triggers lint, test, and docs has three runs and there is no single "the pipeline" to report. Taking the most recent one reported whichever finished last, which could be green while another workflow was still running or already red. `/anchor:pipeline` now folds the runs into one verdict: each workflow's latest attempt (a retry supersedes the run it replaced), then the least-settled and worst-off run speaks for the commit. It reports in-flight while any workflow is still going, and red if any went red. Ask about a single workflow with `--workflow <path|file|display name>`; the run the verdict came from is named in the report.
- **`/anchor:release` watches the release run, not a neighbor that shares its commit.** The release workflow fires on the tag, so its run sits on the same commit as everything the merge already ran there. The watch now names the workflow, which is what makes the verdict the release's.
- **`/anchor:merge`'s pipeline gate stays on one run.** The fold is `/anchor:pipeline`'s answer, not every caller's: whether *every* required check passed is the forge's own merge check, which that skill already reads a step earlier. Folding the commit's other runs in as well would block a merge the forge is willing to take, so the gate asks for the commit's most recent run alone.
- **Job mode no longer exits non-zero on a successful watch.** Tracking a named job (`--job <name>`) ended on a test for the timeout flag, so the ordinary no-timeout path returned 1 and `set -e` turned that into a failing exit even though the job had been reported.

## Other

- CI exercises `pipeline-status.sh` against stub `gh`/`glab` binaries that filter their fixtures the way the real CLIs do, since the verdict turns on which runs a lookup can see. A release-event fixture pins the tag-as-branch case.
- The spec gains `PIPE-07`, `PIPE-08`, and `PIPE-09` for commit-scoped resolution, the per-workflow fold, and the single-run opt-out. The forge cookbook's CI section documents the by-sha invocations for both forges.

## 1.1.0

Adds `/anchor:release`, the step after `/anchor:merge`: it works out what has landed since the last release, recommends a semver bump, drafts notes for someone who *uses* the project, and publishes along the path your repo already publishes on.

## New

- **`/anchor:release` cuts a release for what has landed.** It opens by establishing the repo's **release model**, the answer to "who owns the version bump": a CI workflow fired by a published release, a CI workflow fired by a tag push, a bump commit in the repo itself, or nobody. That answer decides the rest of the run. Where a workflow owns the bump, the skill publishes and leaves the manifest and changelog to it; where nothing does, the bookkeeping lands through `/anchor:commit`. Notes are drafted from the commits *and* the diff, sorted into breaking / features / fixes / other, and opened in your review tool before anything ships. Publishing then takes its own explicit yes, because a release is public the instant it exists and its tag may be immutable.
- **The publish doesn't end at the create.** Where the release fires a workflow, the skill watches that run to a terminal state and pulls the commit it pushes back into your checkout. A red run leaves a published release with no changelog, and skipping the pull leaves your tree missing generated files, so the next push is rejected as non-fast-forward.
- **[Release models](https://github.com/chris-peterson/anchor/blob/main/guides/release-models.md)** documents the four models and the traps each one hides: forge-generated notes landing a run of unrelated prior PRs in your changelog, a release of the version the manifest already holds silently writing nothing, a cross-repo notification token scoped to the wrong repo.
- **`scripts/release-recon.sh`** gathers the release facts in one pass (model, manifest and the descriptor it's generated from, version history, bump convention, shipping range), so the skill reads them instead of re-deriving them per run.
- **`/anchor:merge` names `/anchor:release` as the next step, and doesn't run it.** Several merges commonly batch into one release, so when to cut one stays your call. On a repo with no version artifact, where the merge *was* the release, it says nothing at all.

## Fixed

- **`/anchor:pipeline <name>` resolves the name the way every other skill does.** It matched `<name>` only against repos the session had already touched, so a repo tack knows but this session hadn't opened fell through to the working directory's pipeline and reported it under the name you asked for. The name now goes through tack's repo db first, with the session-touched match kept as the fallback, and a repo tack knows with no local checkout stops rather than answering about a different repo.
- **Skill instructions point at the plugin's own files.** References like `scripts/worktree.sh` and `templates/cr-description.md` read as paths in whatever repo you happened to be working in. They now carry `${CLAUDE_PLUGIN_ROOT}`, so they resolve to the installed plugin wherever the session is running.

## Other

- CI exercises `release-recon.sh` against a fixture repo per release model, including a workflow with a job *named* `release` that is not release-triggered.
- The spec gains the `REL` category (`REL-01..20`) covering the release skill.

## 1.0.1

## Fixed

- **`/anchor:prepare-review` no longer asks you to approve a description you haven't read.** It presented the draft by running `git diff --no-index`, whose output goes to the model — the terminal shows a collapsed `+80 lines` stub — and then asked "write this to the PR?". The drafted description now opens in the review tool (current vs. draft, through the same dispatcher `/anchor:commit` uses for the commit message) and a clean verdict writes it, so the review *is* the presentation instead of an opt-in third choice behind a blind gate. With no review backend installed, or no CR to diff against, the body is pasted into the reply as text before the prompt.
- **Deep-link anchors come from the recon block on both forges.** `FILE_ANCHORS` computed path hashes for GitLab only, so a GitHub run hand-rolled a `shasum -a 256` loop over the changed files and spliced 64-char hex into URLs in prose (one run then needed a `perl` pass to repair a mangled anchor). `scripts/deep-links.sh` now emits `FILE_LINKS` — the whole prefix per changed file, right view path and right hash for the forge — for GitHub and GitLab alike. The skill appends only the line part, and takes hunk line numbers from the diff it already read rather than re-grepping for `@@` headers. The recon block also hands over `DESC_DRAFT_PATH`, so drafting costs no `mktemp` call of its own.
- **Deep-link line numbers are checked before the description ships.** `FILE_LINKS` made the prefix exact, which left the `R<n>` the author reads off the diff as the only hand-built half — and a wrong one still resolves, so the forge scrolls to a line the bullet isn't describing and nothing about the rendered link says so. Seven of the thirteen links in this PR's own description had drifted, five onto blank lines. `deep-links.sh --verify <draft>` now reads each line part back against the working tree and reports `out-of-range`, `blank-line`, `unchanged-line`, or `unknown-file`; `prepare-review` runs it before the review opens (`PREP-15`). A link that landed on the wrong *changed* line is the case it can't see.
- **Path hashing works wherever the run happens.** The old inline hash called `sha1sum` unconditionally, which a plain macOS (no coreutils) doesn't have. No single name is portable: macOS ships `shasum` and no `sha1sum`, Windows Git Bash ships `sha1sum`/`sha256sum` and no `shasum`. `deep-links.sh` tries both, and its test runs on ubuntu, macOS, and Windows because that's the difference at issue.
- **Context sections stop padding.** The CR-description template caps Context at two short paragraphs with the change named in the first, and rules out three patterns that grew it: flavor about the status quo, alternatives rejected in Context rather than under *Approach & trade-offs*, and analogy reached for before the change is stated.
- **`/anchor:issue`** carried the same present-by-running-a-command hazard in its output step, and now says the diff goes in the reply.
- **`/anchor:commit` says less on the way to the review.** Three lines of output that no step asked for: a passing test suite reported as news, and the `--stat` summary printed on the ordinary-commit path where Step 3 asks nothing and Step 4's review shows the same changeset moments later. The stat now appears only alongside the branch or squash prompt it qualifies, a clean suite is silent, and the review launch isn't announced (the backend puts the diff on screen itself; the next thing said is the verdict).
- **The test suite runs once.** Step 0 gated on the runner's *output*, so a suite that prints `*** Found 1 error(s)` while successfully exercising a validator against known-bad fixtures read as a failure through `| tail -30`, and got re-run with `>/dev/null` to obtain a clean exit code. The gate is the exit status, captured on the first invocation (`CMT-20`).

## Other

- `guides/configuring.md` gains **Review-backend config**, with a per-backend subsection each so a link can land on the one you use: how the diff renders is the review tool's knob, not an `anchor.*` key. anchor sends no presentation flags, so `~/.config/revdiff/config` (`wrap`, `compact`, `cross-file-hunks`, …) applies to an anchor-launched review as it does to a hand-run one. The section recommends the file over the matching `REVDIFF_*` variables, because the terminal overlay anchor launches the TUI through starts from a server process that never sourced your shell rc and carries only `EDITOR`/`VISUAL` across.
- `guides/execute-quietly.md` splits the rule by object: the finished commit message, CR description, or drafted issue has to reach the user as text or through a review tool, while the `KEY=value` blocks and gate outcomes behind it stay quiet. Spec adds `UX-04`/`UX-05` for that and rewrites `PREP-13` (in-tool review before any write prompt) with `PREP-14` for the text fallback.

## 1.0.0

Reworks the commit and review-request flow into one traditional path: review the pending change, then commit and push. Adds `/merge` as the terminal lifecycle step, so a change goes from working tree to landed through anchor end to end. Breaking: a flag is removed and `/anchor:prepare-review` no longer pushes.

## Changed

- **`/anchor:commit` reviews before it commits, then commits *and pushes*.** The flow is now stage → draft message → review the pending changeset (working tree vs `HEAD`) → on a clean verdict, commit and push in one step. A `fix-now` edits the working tree and re-reviews rather than amending a committed checkpoint. On the default branch it creates a feature branch first, so a commit-and-push never lands on the default branch unless you explicitly choose it. When there's nothing new to stage but the branch has unpushed commits, `/commit` reviews and pushes those.
- **`/anchor:prepare-review` now operates on an already-pushed branch.** It opens the draft CR — it no longer pushes — and drafts the description. When the branch isn't pushed, it directs you to `/anchor:commit`. Rebase-when-behind still force-pushes with lease per the CR's draft state.
- **The commit message is reviewed in the diff tool, not in a chat gate.** The drafted message is seeded into the pre-commit review, so you read it against the diff it describes rather than approving it before seeing anything. moor renders it as the commit message and round-trips an in-tool edit; revdiff shows it as the review's description. The separate "here's the message, ok?" chat prompt is gone.
- **The commit pre-flight is one call.** Staging, the diff stat, the ahead-count, the squash gate, the branch/default-branch check, and the `anchor.*` config fold into a single `commit-preflight.sh` recon block instead of five separate probes whose output buried the review. `/commit` on a direct invocation also no longer builds a task list — the flow is short and the list was ceremony in front of the thing you wanted to see.
- **Forge cookbook** gains canonical `gh`/`glab` invocations for merging a CR (per-strategy flags, source-branch deletion, head-SHA guard, and reading which strategies a repo allows) and for the merge gates — mergeable state and approvals.
- **Spec** adds the `MRG` requirement category (`MRG-01..16`) covering the merge skill.

## New

- **Pluggable review backends.** Diff review runs through one dispatcher that normalizes any backend's output to a single verdict contract (the `REV` contract in `SPEC.md`). `moor` stays the default; set `git config anchor.reviewBackend revdiff` to use [revdiff](https://revdiff.com), a terminal-native reviewer that also handles hg and jj repos. Its annotations come back ungraded, so the skills treat each as feedback to address and confirm the commit message directly.
- **`/merge` skill** — the terminal lifecycle step: lands an open change request once its gates are green. Checks that the CR is marked ready, mergeable, pipeline-passing, approved, and has its review threads resolved — and when the pipeline is still running, watches it to a terminal state (via `pipeline-status.sh --watch`) instead of handing control back to be re-asked. Preserves the branch's commits by default and recommends squash only when the history is non-atomic (wip/fixup increments or review-feedback noise), always confirming the method. After merging it deletes the source branch, returns the checkout to the default branch, and records the tack deliverable.

## Removed

- **`/anchor:commit --preview`.** The default flow now reviews before committing, so the standalone look-only path is redundant.
- **The pre-push review gate in the review-request flow.** Review happens at commit time; opening the CR imposes no separate gate.

## Fixed

- **A difftool that isn't moor no longer reads as a failed review.** `/anchor:commit` inferred moor's absence from an `absent` sidecar verdict and asked "the review closed without a verdict, what do you want to change?" — a prompt about a diff you had in fact just seen in your own `diff.tool`. The dispatcher now reports that case as `no-verdict` with `backend: difftool` and `capabilities.producesVerdict: false`, so the skill can tell "shown in your difftool, ungraded" apart from "the review never happened".
- **The docs-site session previews render their diff.** The `moor` playback frames on the landing page and the `/anchor:commit` page showed `◆ moor · undefined` above an empty diff, because the frames carried `del`/`add`/`rej` fields while the player renders from `file`, `lines[]`, `comment{}`, and `verdict`. The frames now use the player's schema and show the example hunk with its `fix-now` comment.

## Other

- The doc site is generated end to end from `plugin.yml` through shipyard: `docs/index.html` is projected rather than committed (it had drifted from the shared template), and the SPEC surfaces at a consistent `/spec` route.
- CI runs shipyard's reusable `preview.yml` gate in place of the removed `check.yml`, and every shipyard caller — release, docs deploy, the `scripts/shipyard` wrapper — is pinned to the `@v1` major-version alias so a breaking change on shipyard's `main` can't reach this plugin's release. The pre-commit drift hook is gone; the release commits the projection back.
- New CI jobs cover the commit helper, the pre-flight recon, and the review dispatcher against both adapters, and the shellcheck gate now includes the backend adapters.

## 0.23.0

## New

- **`/issues` skill** — lists and ranks the forge issues assigned to you (GitHub/GitLab) so you can pick what to work on next: ranked by soonest due date, then most recently updated, with a recommended top pick. Read-only — the browse-and-select counterpart to `/issue`. For GitHub (no per-issue due date) it ranks on the milestone's due date; GitLab uses the native `due_date`.

## Changed

- **`/issue`** is now framed as the singular *authoring* skill (file a new issue, or update a known one) and delegates duplicate discovery to `/issues` rather than running its own forge search.
- **Spec** consolidates the issue requirements into a single `ISS` category and renames four cryptic requirement prefixes: `TRGT`/`CMMT`/`AMBR`/`INTX` → `TGT`/`CMT`/`RULE`/`UX`.
- **`.gitignore`** tracks `docs/` by exception — the generated docsify site is ignored wholesale and the hand-maintained sources are force-tracked.

## Fixed

- **CR deep links** — the cr-formatting guide now points GitHub deep links at the `/changes` view instead of `/files`, so anchored links scroll to the referenced line.

## 0.22.2

Adopt shipyard for build tooling and CI — the build scripts (plugin.json, docs, changelog, and the new source-derived catalog descriptions) now come from the shared [shipyard](https://github.com/chris-peterson/shipyard) tooling instead of per-repo copies.

- `plugin.json` now includes `homepage`.
- The marketplace catalog shows per-artifact descriptions, generated from each skill/rule/hook's own source rather than hand-written.

No change to skill, rule, or hook behavior.

## 0.22.1

### Fixes
- `/anchor:prepare-review` no longer fails when a previous session left its
  scratch file behind. The gather script generated its temp path with a
  non-trailing `mktemp` template (`cr-desc-current.XXXXXX.md`); BSD/macOS mktemp
  expands only a *trailing* run of `X`s, so it created that name literally and
  the next run collided (`mktemp: mkstemp failed … File exists`). Temp paths now
  use a trailing template via a shared helper that behaves identically on GNU,
  BSD, and Git Bash mktemp.

### Other
- The guidance sites that teach writing a body to a temp file (`commit`,
  `prepare-review`, `issue`, `resolve-feedback`, and the forge cookbook) now use
  the portable idiom.
- Added the repo's first runtime test — a functional check of the temp-path
  helper — on an `ubuntu` / `macOS` / `windows` CI matrix; CI was previously
  shellcheck-only.

## 0.22.0

### Features
- `/anchor:commit` now keeps commit-message bodies free of loaded framing —
  temporal blame, size-minimizers, self-congratulatory adverbs, and defensive
  softeners — the same tone discipline `/anchor:prepare-review` and
  `/anchor:issue` already apply. Commit messages previously had no such guidance.

### Other
- The loaded-framing discipline now lives in one shared guide that `commit`,
  `prepare-review`, and `issue` reference, instead of being restated in each
  skill — a single source of truth, examples included.

## 0.21.0

### Other

- All five skills now share one **execute-quietly** discipline (a new bundled
  guide) instead of each restating it: delegating to a helper script is silent
  by default — its output feeds the next decision rather than getting narrated —
  and a decision is surfaced without the reasoning that produced it. The one
  exception: feedback returned through a review tool (moor's sidecar verdict) is
  echoed back in a table before you act on it, so you can see it landed. This
  trims the per-run narration that had been leaking gate outcomes, config reads,
  and orchestration checks into the chat.
- anchor now ships a `SPEC.md` (85 EARS requirements across 11 categories,
  reverse-engineered from the skills, rules, and scripts) and a `STATUS.md`
  coverage ledger — a written behavioral contract the sextant spec tooling can
  trace, sync, and audit against.

## 0.20.0

### Features

- `/anchor:prepare-review` now gates its **first push** behind a review. When you have commits ahead with no CR yet and the changeset hasn't been reviewed, it runs the branch-vs-default review (the same one `commit --preview cr` shows) and only pushes and opens the draft CR once the verdict is clean — so code no longer reaches the remote unreviewed when a commit skipped its visual review. The `/anchor:commit` → `prepare-review` path already reviews at commit time, so it's unaffected.

### Other

- The Quickstart and forge cookbook now state the forge-CLI prerequisite up front: the skills that touch a CR, issue, or pipeline (`prepare-review`, `resolve-feedback`, `pipeline`, `issue`) need `gh` or `glab` installed and authenticated with read+write scope. `commit` works without it.
- The homepage "in action" sessions now walk through a concrete product bug — a fare cap that overcharged trips crossing midnight — instead of anchor editing its own templates, so a newcomer sees the commit → review → prepare-review loop on a relatable change.

## 0.19.2

### Fixes

- The `/anchor:pipeline` flow diagram now renders on the docs site — a mermaid subgraph/node id collision (a `Watch` subgraph sharing the `Watch` node's id) was silently breaking it.
- The docs-site sidebar no longer reshapes from page to page. Each page's own headings were being injected as a phantom child tree, so the nav grew a different branch on every route; it now stays consistent everywhere.

### Other

- The homepage "in action" examples are rebuilt from real sessions — a genuine moor hunk review, and prepare-review's actual rebase gate and WHY prompt — instead of illustrative copy.

## 0.19.1

### Fixes
- anchor's history-rewrite rule now re-reads the change request's draft/ready flag *at the moment of the rewrite*, instead of trusting a read taken earlier in the session. The flag flips live — marking a CR ready clears it instantly — so a stale "it was a draft" read could green-light an amend + force-push onto a CR that had since been marked ready, clobbering the reviewer's "changes since you last looked" diff. The rule now spells out that the check must be fresh and steers you to `/anchor:commit`, whose pre-flight re-resolves CR state live; raw `git commit --amend` / `push --force-with-lease` has no such gate.

## 0.19.0

## prepare-review: sharper CR-description rules

Refinements to how prepare-review drafts a CR description, from auditing a real merge request that composed into a custom forge template.

- **Don't invent the WHY** — draft only from what the author gave, the diff, or a cited doc; a correct-but-narrow WHY beats a speculative-but-broad one.
- **Re-verify inherited claims** against the diff before repeating them — the plausible-sounding one is often what the diff contradicts.
- **Template composition** — preserve reviewer-facing structure (headings, approval checklists), strip author-facing scaffolding (placeholder text, reminder sections, `(*Required*)`/`(*Optional*)` annotations); answer a justification checkbox with fact, not commentary about the box; drop optional no-data sections, prompt on required ones.
- **Evidence & references** — encourage collapsible, deep-linked evidence blocks; link authoritative external docs rather than naming an API bare; fetch, reason about, and preview pipeline-produced artifacts.

## 0.18.2

### Fixes
- anchor's skills reference their bundled guides (cr-formatting, markdown-gotchas, the forge cookbook, and others) as they work; those references now use a plugin-root-relative path that resolves from any working directory. Previously they were written as bare `guides/<name>.md`, which only resolved from the plugin's own directory — so from a user's repo the pointer didn't load. The skills now reliably pull in the guide they point at.

### Other
- anchor declares its optional **tack** integration in the marketplace suite dependency graph, alongside the existing moor edge — surfacing that named-repo resolution (`commit`, `prepare-review`, `resolve-feedback`, `issue`) routes through tack's repo database when it's installed. tack stays optional; without it, resolution falls back to the working directory as before.
- `prepare-review`'s non-cwd / worktree-isolation procedure moves to a load-on-demand guide, trimming what the skill keeps resident on every invocation. No behavior change.
- The plugin's shell scripts — the engine behind every skill — gain a shellcheck lint gate (a new Lint CI workflow at a zero-finding baseline), guarding against shell regressions.

## 0.18.1

### Other
- `/anchor:commit` no longer explains *why* squashing isn't on offer when it's off the table for a reason you didn't ask about — HEAD authored by someone else, or the published default-branch tip. The gate's reasoning stays internal and the skill just presents the ordinary commit, instead of narrating "squash is off the table because …". The message-only-amend exception on a ready CR is unchanged.

## 0.18.0

### Features
- anchor's forge skills can now operate on a repo, branch, or CR that isn't the session's working directory. `prepare-review`, `commit`, and the pipeline/review helpers take `--repo <path>` (or `--worktree <path>`) and retarget every git/`gh`/`glab` call there — fixing the case where an MR meant for one repo was driven against the directory you happened to be in (and the `glab mr create -R` fork-mismatch 422 that came with it). For a repo you didn't start the session in, the work is isolated in a throwaway git worktree so it never disturbs that checkout; `prepare-review` also gains `--cr` to act on a CR that isn't the current branch's. Nothing changes when no target is given.
- Naming a target repo now resolves through tack's repo database instead of being guessed from the working directory. "File an issue against `customer-svc`" routes `customer-svc` to its real remote (and local checkout, when one is known) rather than the current directory's `origin` — no more filing against the wrong project or improvising an owner slug. Filing/updating an issue works with no local clone; the skills that need a working tree use the resolved checkout and ask for a path when there isn't one. tack stays optional — without it, resolution falls back to today's cwd behavior.
- `prepare-review` records ordering dependencies between successive change requests on the forge, not just in prose. On GitLab it sets an enforced "blocked by" dependency so the CRs can't merge out of order; on GitHub (which has no native cross-PR dependency) it writes a `Depends on #N` reference and says plainly that the ordering isn't enforced. Detection is conservative — it acts when you say a CR must land after another.

## 0.17.0

### Other
- `commit`'s squash-vs-new-commit decision moves into a `squash-check.sh` helper and is re-gated on one question — *is HEAD out for review?* A ready CR blocks the squash (a reviewer relies on the per-commit "changes since" diff); unpushed, draft-CR, and no-CR states allow it, with `--force-with-lease` when HEAD is pushed. This corrects the earlier count-based logic that suppressed squash whenever HEAD was pushed, wrongly withholding it on pushed branches with a draft CR or no CR — the case anchor's own history-rewrite rule says is safe to amend.
- `prepare-review`'s skill body is slimmed back under its size ceiling (~6.6k → ~5.0k words). The CR-description formatting technique — the data-shape → visualization menu, mermaid/before-after and screenshot recipes, prose conventions, and forge deep-link construction — moves to a new `cr-formatting` guide loaded on demand, and the Validation and heading-name guidance is deduped against the template that already owns it. Render-time traps stay in `markdown-gotchas`; no behavior change, the skill just stops loading its formatting reference into context on every invocation.

## 0.16.0

### Features
- The `/`-invoked skills (`commit`, `prepare-review`, `resolve-feedback`, `issue`, `pipeline`) are model-invocable again, and each `description` now carries a "when to use" hint so Claude reaches for the right one without being told. This restores the auto-invocation and trigger cues that 0.14.2–0.14.3 had trimmed for token cost — the descriptions stay lean but key off intent: `commit` off commit/push/checkpoint, `prepare-review` off opening an MR/PR or creating a review, `pipeline` off pipeline/build/CI/GitHub Actions, and so on.

### Other
- Decoupled from tack. `prepare-review` no longer calls `tack` to record the CR as a route's deliverable: tack already detects the CR URL from the `gh`/`glab` output through its own hook, so the explicit `tack find` / `deliverable` / `done` calls were redundant and coupled anchor to tack's CLI. anchor and tack now compose through the shared session — neither plugin references the other. The close-the-loop "mark done" step is left to a future merge/release skill. tack is dropped from the suite dependencies and the optional-integrations docs.

## 0.15.0

### Features
- New `omit-attribution-trailers` ambient rule. The default Claude Code harness appends a `Co-Authored-By: Claude` trailer to commits and ends PR/MR bodies with a "Generated with Claude Code" line. anchor produces commits, change requests, and issues, so it now injects a rule countering those defaults — keeping its git artifacts free of tooling attribution, with the `Refs:` work-tracker link the only trailer it adds. The commit-message template's Trailers section and the ambient-rules page point at the new rule.

## 0.14.3

### Other
- The `/`-invoked skills (`commit`, `issue`, `prepare-review`, `resolve-feedback`, `pipeline`) are now marked `disable-model-invocation`, dropping their descriptions from every session's always-resident context. They stay available via `/` and in the menu; Claude just no longer auto-loads them.

## 0.14.2

### Other
- Trimmed skill `description` frontmatter to cut the always-resident context cost each skill carries on every turn. The `/`-invoked skills (`commit`, `issue`, `prepare-review`, `resolve-feedback`) no longer list redundant trigger phrases; `pipeline` keeps only the natural-language cues ("is the build green", "did my pipeline pass", "notify me when ci passes").

## 0.14.1

### Other
- Markdown-rendering gotchas — character escaping (`~`, `$`, `_`, `*`), nested code fences, mermaid blocks, collapsible `<details>`, and tables under list items — are now collected in a single `markdown-gotchas` guide, referenced from `/anchor:prepare-review`, `/anchor:issue`, and the forge cookbook instead of restated in each.
- Documents a tilde-strikethrough trap: GFM strikes text wrapped in one or two tildes, so two `~`-prefixed values in one paragraph (for example two approximate costs) can pair into an unintended strike.

## 0.14.0

### Features
- `/anchor:prepare-review` no longer dead-ends when run with finished-but-uncommitted work. It detects that nothing is committed ahead of the default branch and chains into `/anchor:commit`, then resumes — instead of surfacing the forge's raw "could not find any commits between" error.

### Other
- Sharpened the change-request description guidance in prepare-review, encoding recurring traps (re-describing the diff in prose, two GitLab-markdown pitfalls) so generated descriptions stay focused on *why* a change exists.

## 0.13.0

`/anchor:commit` no longer suggests rewriting a commit you didn't author.

- **Author guard on squash/amend.** The squash-vs-new-commit decision keyed only on push state and the CR's draft flag — both assuming an unpushed commit is your own. Since `--amend` and squash rewrite HEAD in place, `/anchor:commit` now compares HEAD's author email to your `user.email` and, on a mismatch, drops the squash option and offers only a new commit, so it never proposes overwriting someone else's commit and authorship. The `rewrite-history-through-anchor` rule's "unpushed commits are yours" guidance is refined to match.

## 0.12.0

Three skill changes: `/anchor:issue` now guards against duplicates, and the `preview` skill folds into `/anchor:commit`.

- **`/anchor:issue` checks for similar issues before filing.** On the create path, it searches the forge (open *and* closed) for issues that already cover the need and surfaces any matches; picking one reroutes into the existing update path instead of filing a duplicate.
- **`preview` folds into `/anchor:commit --preview`.** The standalone `preview` skill is removed. `/anchor:commit --preview` opens the working-tree diff in the difftool for review without committing — the look-before-you-commit pass, same review channel, no commit.
- **`--preview cr` reviews the whole change request.** `/anchor:commit --preview cr` (or `mr` / `pr`) opens the full branch-vs-default-branch diff, the way a reviewer sees the CR — a self-review of the complete changeset before opening or updating it.

## 0.11.0

Build and release plumbing for the plugin — no skill behavior changes.

- **Canonical `plugin.yml` descriptor.** Plugin metadata lives in `plugin.yml` and is projected into `.claude-plugin/plugin.json` and the marketplace SPA by generation scripts, so there's a single source to edit instead of hand-synced JSON.
- **Hub/spoke marketplace model.** anchor ships as a spoke: its docs site renders the live session preview, and the marketplace hub links into the spoke for the detail view.
- **Release-on-publish workflow.** Publishing a GitHub Release (`vX.Y.Z`) bumps the version, regenerates `plugin.json`, prepends the release notes to `CHANGELOG.md`, and notifies the marketplace.

## 0.10.1

### Fixes

- `/anchor:prepare-review` now fails loudly if it opens a draft change
  request but can't read it back from the forge, instead of silently
  continuing without the review deep links.

### Other

- `/anchor:prepare-review` is quieter: it no longer narrates its internal
  steps — forge detection, ahead/behind counts, the anti-recency
  disposition, "here's what I just did" recaps — while preparing a review.
  Setting up the change request (detecting the forge, opening the draft CR,
  checking branch state, reading the template and config) now runs as one
  step rather than a play-by-play.

## 0.10.0

### Features

- New [`/anchor:issue`](https://chris-peterson.github.io/anchor/#/skills/issue)
  skill drafts and files (or updates) a forge issue. Since an issue describes
  work *to be done* rather than a diff, it gathers the *why*, the consumer, and
  the acceptance criteria up front, then writes for a reader unfamiliar with the
  area. Issue conventions vary more between teams than commits or CRs, so
  anchor's default shape stays basic and the skill composes into a project's own
  template when one exists — `.gitlab/issue_templates/*.md` or
  `.github/ISSUE_TEMPLATE/*.md`. A new
  [`issue-description`](https://chris-peterson.github.io/anchor/#/templates/issue-description)
  template documents the shape, and `anchor.issueRules` layers a standing rule
  onto every issue (see the
  [configuring guide](https://chris-peterson.github.io/anchor/#/guides/configuring)).

## 0.9.0

### Features

- anchor is now configurable without committing an anchor-specific file to your
  repo. The base — tone, why-not-what discipline, criticality ordering — stays
  baked in; you extend *around* it through two surfaces:
  - **`git config anchor.*` keys** — `commit` and `prepare-review` read
    `anchor.workTrackerBaseUri` (turns a mentioned ticket — a full URL, or a
    bare id expanded against the base — into a `Refs:` trailer / CR link),
    `anchor.reviewBudgetMins` (the reviewer focus time you expect, steering
    brevity and depth), and `anchor.commitRules` / `anchor.crRules` for extra
    rules layered onto the defaults (`mrRules` / `prRules` override `crRules` per
    forge). Project-local lives in `.git/config` (untracked); `--global` spans
    repos.
  - **Forge-native CR templates** — `prepare-review` detects
    `.gitlab/merge_request_templates/*.md` / `.github/pull_request_template.md`
    and composes anchor's prose into the team's scaffolding instead of replacing
    it.

  New guide [`configuring.md`](https://chris-peterson.github.io/anchor/#/guides/configuring)
  documents the key set and the extension model.

- The output shapes the skills produce are now documented artifacts under a new
  `templates/` tree, rendered into the docs site and cross-linked to the
  configurable items: [commit message](https://chris-peterson.github.io/anchor/#/templates/commit-message)
  (the cbea.ms rules + the `Refs:` trailer) and
  [CR description](https://chris-peterson.github.io/anchor/#/templates/cr-description)
  (the section shape + the forge-template probing rules). The CR template moved
  out of `skills/prepare-review/` into `templates/`; both skills now read their
  shape from `templates/`.

### Fixes

- Review feedback from moor surfaces correctly again. moor consolidated its
  sidecar output into a single `comments[]` array (each `fix-now` / `fix-later`
  / `consider`); `commit`, `preview`, and `prepare-review` now read it, so a
  fix-now review shows the actual comments and line ranges instead of a bare
  "rejected hunks detected" with no detail.

### Other

- The forge cookbook clarifies that `--hostname` is a `glab api`-only flag —
  porcelain subcommands like `glab mr view` reject it.

## 0.8.0

### Features

- `/anchor:pipeline` can now track a single named job, not just the whole
  pipeline. Pass `--job <name>` to `scripts/pipeline-status.sh` (with `--watch`
  to poll until that job settles) and it resolves the commit's pipeline, finds
  the job by name — latest attempt if retried — and reports its state via
  `PIPELINE_JOB_STATE` / `PIPELINE_JOB_URL`, with the parent pipeline as context.
  Pass `--pipeline <id>` to target a pipeline directly (e.g. from a pasted URL)
  and skip commit→pipeline resolution. This replaces the hand-written
  `glab api .../jobs | filter-by-name | until … sleep` loop that watching one
  gating job (a Terraform plan, say) otherwise required.

## 0.7.0

### Features

- New skill `/anchor:pipeline` — work with the forge pipeline for a commit.
  By default a one-shot read of its latest state; ask to watch and it polls until
  the pipeline settles, then reports passed (with the pipeline URL), failed (with
  the list of failed jobs, each linked), or no pipeline for the commit. Backs both
  *"what's the pipeline doing right now"* and *"I pushed, tell me when it's done"*
  with one callable unit, so a release workflow no longer hand-rolls the poll loop.
  New `scripts/pipeline-status.sh` does the forge-agnostic work — picks `gh`/GitHub
  or `glab`/GitLab by the `origin` remote, resolves the pipeline for the current
  branch at HEAD's commit, and either reports once (default) or watches (background
  `until` loop, `--watch`) to a terminal state. The GitLab path reads pipeline and
  job status through `glab api projects/:fullpath/...` (the forge cookbook's idiom);
  the GitHub path uses `gh run list` / `gh run view`. Pass `--branch` / `--sha` to
  target an explicit ref, `--interval` / `--timeout` to tune the watch cadence and
  ceiling.

### Changed

- Renamed the `/anchor:address-feedback` skill to `/anchor:resolve-feedback`.
  The name now states the goal — every review thread ends *resolved* (fixed,
  answered, or marked resolved), not merely addressed. Behavior is unchanged;
  the old triggers (`address feedback`, `respond to review`, a pasted CR URL)
  still match, alongside the new `resolve feedback`. Update any saved references
  to the old command name.
- `/anchor:prepare-review` auto-opens the draft CR when none is open, instead of
  prompting `[yes / web / skip-deep-links]` first. A draft CR is non-disruptive
  — it requests no review, the branch push already triggered any branch-level
  CI, and self-assign notifies only the author — so the common case (no CR yet →
  open one) just happens, and drafting proceeds against the freshly-opened CR.
  The creation defaults are unchanged (draft, self-assigned, delete-source-branch).
  Auth failures at create still fail fast (surface 401/403, ask to refresh — no
  silent URL-free fallback), and the URL-free (`skip-deep-links`) and open-in-web
  paths remain as non-default escapes the user can invoke rather than an up-front
  prompt. This makes `prepare-review` the single home for CR creation.

### Other

- Reworded the plugin description and tagline to "Git/forge skills for
  consistent and effective source control" (across `plugin.json`, both READMEs,
  and the docs-site meta tag).
- The forge cookbook gains a **CI / pipelines** section — the pipeline vs
  workflow-run/Actions terminology, the canonical `gh run` / `glab api
  .../pipelines` invocations for resolving a commit's pipeline and its failed
  jobs, and the GitHub-vs-GitLab status-vocabulary difference. The `/anchor:pipeline`
  skill references it for the forge calls its helper makes.

## 0.6.0

### Features

- `/anchor:preview` gains three named review modes, picked by a chain of
  responsibility so it always has something useful to open: **local changes**
  (working tree vs the last commit — the default when the tree is dirty),
  **previous changeset** (the last commit vs its parent — the fallback when the
  tree is clean), and **full diff** (the whole branch vs the default branch,
  the way a reviewer sees a CR — pass `cr` / `mr` / `pr`). `scripts/review-diff.sh`
  grows matching `--local` / `--previous` / `--full` flags, each with a
  mode-specific moor header.
- New bundled guide `guides/changeset-scope.md` — once a change enters review,
  keep edits within the changeset's existing scope and be surgical; the review
  phase wants minimal churn, down to individual lines. Don't pull unrelated
  pre-existing code into the diff even when a rejected hunk or a direct ask seems
  to point at it — surface the scope expansion and confirm (fold in, or separate
  change?) first. Referenced just-in-time from `address-feedback` (fixing
  rejected hunks, "while you're in there" asks) and `commit` (the rejected-hunk
  fix loop).

### Changed

- Load-bearing guides move out of `docs/` into a top-level `guides/` directory
  (`forge-cookbook.md`, `description-vs-docs.md`, `changeset-scope.md`). Skills
  and rules read them at runtime via `${CLAUDE_PLUGIN_ROOT}/guides/<name>.md`,
  so they belong with the source — not in the rendered docs site.
  `copy-skill-docs.sh` renders them into `docs/guides/` (gitignored) alongside
  the skill and rule pages, leaving `docs/` a pure render target.

## 0.5.0

### Features

- The `commit` and `preview` skills run their visual-diff review in a single
  launch-and-read. `scripts/review-diff.sh` gains a `--commit` mode that works
  out the review range from the unpushed-commit count itself and prints the
  verdict (`REVIEW_VERDICT`, plus `REVIEW_OUTPUT` carrying any rejected hunks)
  on its own stdout — so the skill no longer runs a separate range probe and
  then opens and parses a sidecar file.

### Changed

- The `commit`, `preview`, and `address-feedback` skills no longer narrate
  their internal setup and orchestration back to you — range probes, "launching
  in the background", sidecar reads. They run those steps quietly and surface
  only what you act on: the resolved repo, test results, the drafted message,
  and the review verdict.
- Renamed `scripts/moor-review.sh` → `scripts/review-diff.sh`. It drives
  whatever difftool git is configured with — moor when installed, any other
  difftool otherwise — so the name no longer implies moor. The verdict it prints
  uses `REVIEW_VERDICT` / `REVIEW_OUTPUT`; the `MOOR_CONTEXT` sidecar env var
  keeps its name, since that's the contract moor reads.
- Renamed `scripts/ahead-count.sh` → `scripts/look-ahead.sh` (verb-noun, matching
  `review-diff.sh`). It still prints the unpushed-commit count and stays the
  bash-analyzer-safe helper for the `@{u}` range that `commit` uses to decide
  the no-changes stop and the squash-vs-new-commit option.

## 0.4.0

### Features

- `prepare-review` treats editing an open CR's description as a revision: it
  pulls the current description to a temp file, presents the draft as a `diff`
  against that baseline (rather than re-printing the whole body), and on the
  **Edit** disposition opens a one-off moor review of current vs. draft so the
  user rejects specific hunks with a reason on each. The reasons come back
  through the `MOOR_CONTEXT` sidecar (`output.rejections`) and fold into the
  next revision. When `moor` isn't installed, Edit falls back to a chat
  exchange.
- `scripts/moor-review.sh` gains a domain-agnostic `--files <left> <right>
  [--title <t>] [--detail label=value]...` mode for reviewing two arbitrary
  paths instead of a git range, so any flow can route directed feedback
  (rejected hunks with reasons) through moor's sidecar contract.

## 0.3.0

### Features

- New skill `/anchor:address-feedback` — fetch the unresolved review threads
  on an open CR, triage each with the author (fix / reply / resolve / defer /
  skip), then apply: follow-up commits citing the thread, terse replies into
  the existing threads, resolution only where the disposition called for it.
  The forge cookbook gains the thread operations (list unresolved, reply,
  resolve) for both forges.
- New bundled guide `docs/description-vs-docs.md` — when CR-description
  content earns promotion to repo docs (author-flagged, very high bar) and
  how to adapt it for a long-lived home. Referenced just-in-time from
  `prepare-review` and `address-feedback`.
- The plugin ships its ambient rules: a SessionStart hook injects `rules/*.md`
  into the session context (re-injected after compaction), so anchor's routing
  holds even when no skill is invoked:
  - `rewrite-history-through-anchor` — amend/squash/rebase/force-push route
    through `/anchor:commit`; for rewrites beyond the skill, gate on push
    state and the CR's draft flag (unpushed → rewrite freely; pushed + draft
    → mutable history is still the norm; pushed + ready → follow-up commits,
    force-push only with explicit sign-off).
  - `use-forge-clis` — drive forge operations through `gh`/`glab`, passing
    multi-line bodies by file; deeper invocations come from the bundled forge
    cookbook.
- The moor review header now identifies the `repo` and `branch` in both
  flows, and previews add the commit the working tree sits on — so
  back-to-back reviews across repos are unambiguous.
- `prepare-review` and `commit` gate force-push ceremony on the CR's draft
  flag (declared author intent) instead of inferred review activity (note
  counts, reviewer lists), which misreports in both directions. A draft CR
  rebases and force-pushes with lease without ceremony; a ready CR asks
  first, with engagement signals as advisory context.

### Fixes

- GitLab assignment in the cookbook and `prepare-review` used
  `-F "assignee_ids[]=<id>"`, which `glab api` silently drops (no
  `key[]=value` array syntax, unlike `gh api`) — creates landed unassigned
  with no error. API-form creates now assign via a follow-up
  `glab mr/issue update --assignee <username>`, and the cookbook documents
  the array-encoding trap alongside the nested-object one.
- `prepare-review`'s canonical `glab mr create` gains `--yes`; without it
  the command stalls on an interactive submission prompt.

## 0.2.0

### Features

- `commit` and `preview` now fall back to `git difftool --dir-diff` with your
  configured difftool when `moor` isn't installed, so you still get a visual
  review instead of having the step skipped. With no `moor` sidecar to capture a
  verdict, the skill asks whether to revise or proceed — a stand-in for moor's
  rejected-hunk feedback.
- `prepare-review` reads its change-request description structure from an
  editable `cr-description-template.md`, so you can tune the description shape
  without editing the skill's procedure.
- For shared-component changes, `prepare-review` asks what validation looks like
  and records your answer, rather than emitting a guessed checklist row.
