# Configuring `anchor`

`anchor` ships with opinions about *how a message reads* — its tone, level of
detail, review emphasis, and how it budgets a reviewer's time. That voice travels
with every commit and CR it writes; the default shapes are documented in the
[commit-message](/templates/commit-message) and
[CR-description](/templates/cr-description) templates. When a team-specific
template exists, `anchor` delivers its prose **into that format** — your
structure, `anchor`'s voice, both intact. You extend it around that voice through
two surfaces, neither of which commits an `anchor`-specific file to your repo:

- **Per-project / personal knobs** — `git config anchor.<qualifier>.<setting>`,
  or `anchor.<setting>` for the base. Project-local lives in `.git/config` (never
  tracked); add `--global` for all your repos. See [How a key is
  named](#key-naming).
- **Team CR scaffolding** — your forge's native template
  (`.gitlab/merge_request_templates/*.md`, `.github/pull_request_template.md`).
  `prepare-review` detects and composes into it — put the team review-prep
  checklist there.

## Defaults

What `anchor` does when you've set nothing. Every value here is what the skills
draft against out of the box, so this table is the one place to look before
deciding a key is worth setting.

The four verbosity dials are listed in lifecycle order, and they descend:
`issue.verbosity` `75` → `commit.verbosity` `50` → `cr.verbosity` `25` →
`release.verbosity` `10`. See [Length knobs](#length-knobs) for why.

| Key | Default | What that gets you |
|---|---|---|
| [`anchor.edit.tool`](#key-edit-tool) | `core.editor`, then git's chain | Which editor an `edit` review opens. |
| [`anchor.diff.tool`](#key-diff-tool) | ignored | Every `diff` review opens in revdiff, whatever this or git's `diff.tool` names. |
| [`anchor.hints`](#key-hints) | `true` | A review names the keys that step through it and leave notes. |
| [`anchor.reviewBudgetMins`](#key-reviewbudgetmins) | `10` | Descriptions are written for ten minutes of focused review — enough for the change and the topics around it. |
| [`anchor.issue.verbosity`](#key-issueverbosity) | `75` | Issue bodies run long: the people who pick the work up need the context in the issue. |
| [`anchor.commit.verbosity`](#key-commitverbosity) | `50` | Commit bodies run to the why plus the context the diff doesn't show. |
| [`anchor.cr.verbosity`](#key-crverbosity) | `25` | CR descriptions stay near the brief end — a reviewer on a deadline wants pointing, not explaining. |
| [`anchor.release.verbosity`](#key-releaseverbosity) | `10` | Release notes run to each change as its effect on someone using the project, and stop. |
| [`anchor.gitlab.verbosity`](#key-mr-pr-verbosity) / [`anchor.github.verbosity`](#key-mr-pr-verbosity) | `anchor.cr.verbosity` | No forge split — GitLab and GitHub get the same length until you set one. |
| [`anchor.watchPipelineAfterPush`](#key-watchpipelineafterpush) | `true` | A skill that starts CI watches it to a verdict and reports it. |
| [`anchor.<skill>.watchPipelineAfterPush`](#key-skill-watchpipelineafterpush) | the umbrella key | A skill follows the setting above until you give that skill its own. |
| [`anchor.workTrackerBaseUri`](#key-worktrackerbaseuri) | none | Mentioning a bare ticket id gets you no link — mention a full URL, or set this. |
| [`anchor.commit.rules`](#key-commitrules) | none | The default commit-message rules apply, with nothing layered on. |
| [`anchor.issue.rules`](#key-issuerules) | none | The default issue rules apply, with nothing layered on. |
| [`anchor.cr.rules`](#key-crrules) | none | The default CR-description rules apply, with nothing layered on. |
| [`anchor.gitlab.rules`](#key-mr-pr-rules) / [`anchor.github.rules`](#key-mr-pr-rules) | none | No forge split — GitLab and GitHub get the same rules until you set one. |
| [`anchor.cr.templateRepo`](#key-crtemplaterepo) | none | Template resolution stops at what the repo and the forge supply. |

Absent keys keep these; the skills never invent a value for a key you haven't
set.

## Recommended setup :id=recommended-setup

revdiff is required for `diff` reviews; install it from
[its install page](https://github.com/umputun/revdiff#installation) (on Windows, under WSL). helix is the
editor the `edit` reviews are built around:

```bash
git config --global anchor.edit.tool hx        # drafts: three chords end the review
```

- **[revdiff](https://revdiff.com)** runs every `diff` review. It is the one
  viewer that takes notes `anchor` preloads and hands back the ones you leave,
  which is what a batch of edits, an `/anchor:review` round, and a reply review
  are made of, and its Review box is where you choose the verdict.
- **[helix](https://github.com/helix-editor/helix)** for `edit` reviews. `anchor`
  binds `ZZ`, `ZQ`, and `ZD` for the review, so approving, rejecting, and
  switching to revdiff are each one key pair ([Ending a
  review](#ending-a-review)). Vim gets the same chords; another editor ends a
  review by saving or by its exit code.
- **A host**: run Claude Code in one of the [supported hosts](#review-hosts), so a
  review opens beside the session instead of failing for want of a terminal.

## How a key is named :id=key-naming

Every key reads `anchor.<qualifier>.<setting>`: the **qualifier** says what the
setting applies to, the **setting** says what is being set, and dropping the
qualifier gives you the base that applies wherever nothing more specific does.

```bash
git config anchor.hints false            # the base: every review
git config anchor.edit.hints true        # editor reviews only
git config anchor.issue.verbosity 75     # issues
```

A qualifier is an artifact type (`cr`, `commit`, `issue`, `release`), a forge
(`github`, `gitlab`), a skill (`prepare-review`), or a review mode (`edit`,
`diff`). Where more than one matches, the most specific wins — forge, then
artifact type, then the base — and each setting resolves on its own, so setting
`anchor.github.verbosity` leaves `anchor.cr.rules` untouched.

The qualifier always precedes the setting, and the reverse isn't accepted: `git
config` reads the last dot-separated segment as the key name, so
`anchor.deny.github.com` would parse as subsection `deny.github` and key `com`.
Fixing the order everywhere is what keeps a dotted qualifier — a specific host,
if one is ever needed — addable without moving the keys you already have.

**Spell the qualifier in lower case.** git folds the section and the setting but
holds the qualifier exactly as written, which is the one trap in this shape:

```bash
git config anchor.CR.verbosity 42    # sets a key nothing reads
git config --get anchor.cr.verbosity # -> nothing, exit 1
```

The old two-level names were folded whole, so `anchor.crverbosity` answered for
`anchor.crVerbosity`. A qualifier is not. `anchor` reports a key whose qualifier
differs from a known one only by case rather than leaving it silently inert.

Defaults are in [the table above](#defaults) rather than repeated in each entry.

## Keys

### `anchor.workTrackerBaseUri` :id=key-worktrackerbaseuri

```bash
git config anchor.workTrackerBaseUri https://app.clickup.com/t/
```

The base URL of your work tracker. When you mention a ticket, `commit` adds a
`Refs:` trailer and `prepare-review` links it in the CR. See
[Work-tracker references](#work-tracker-references).

### `anchor.edit.tool` :id=key-edit-tool

```bash
git config anchor.edit.tool hx
```

Which editor an `edit` review opens. Unset, the editor is git's own — `core.editor`,
then `VISUAL`, then `EDITOR`, then the rungs anchor adds past them
([Review config: `edit`](#review-config-edit)). Set, it wins over all of those:
it is the narrower statement, naming the editor you want *for reviewing* rather
than for everything git opens one for.

### `anchor.diff.tool` :id=key-diff-tool

Ignored in 2.0, as is git's own `diff.tool`: every `diff` review opens in
[revdiff](https://revdiff.com), a terminal-native reviewer. Where either key
names another viewer, the review says in one line that the key is ignored and
opens revdiff. A key set to `revdiff` says nothing.

A 2.0 review is built on what only revdiff carries: the `(context).md` file and
its Review box, notes preloaded on the lines they concern, an `approve` or
`reject` note as the verdict, and re-reviews that answer each note on its line.
A viewer without those has no verdict to give, and a changeset shown with no
verdict ends in "you saw it, approve?", which is a rubber stamp rather than a
review.

`anchor` needs revdiff 1.14 or later. Where revdiff is missing or older, a
`diff` review stops before it opens, points to
[revdiff's install page](https://github.com/umputun/revdiff#installation) to install or upgrade it, and
publishes nothing. It runs revdiff
with stop-at-annotations, so `]` stops at a note on a whole file or on an
unchanged line as well as at each change, and reaching the last change means you
have passed every note. Older versions ignore that setting.

`/anchor:review` is a set of notes preloaded into the diff, one per finding,
that you keep, edit, or delete in place: first on the drafted fixes alone, then
on the whole change with the ones you kept in it.

Which mode a review runs in follows what it is reviewing
([A mode per subject](#a-mode-per-subject)), so the editor is the one review
tool you set. How each tool renders is its own knob, not an `anchor.*` key: see
[Review config](#review-config) (per mode:
[`diff`](#review-config-diff), [`edit`](#review-config-edit)).

### `anchor.hints` :id=key-hints

```bash
git config --global anchor.hints false
```

A review names the keys that work it, in a box in its context:
in revdiff, the keys that step through the changes and leave a note, read
from revdiff's own bindings so a key you remapped is named as remapped; in
Helix or Vim, the chords that approve, reject, and switch to revdiff
([Ending a review](#ending-a-review)). Once you know them, `false` drops those rows, or tell the agent "hide
hints" and it sets this for you. In revdiff, the keys share one Review box with
the `q`, `ZZ`, and `ZQ` rows that finish the review, and dismissing the hints
leaves only those rows. A note on the box's last line dismisses them.

Each kind of review says different things, so each keeps its hints under its
own key, and the qualified key wins over `anchor.hints`:

| Key | Hides the hints in |
| --- | --- |
| `anchor.edit.hints` | an editor review |
| `anchor.diff.hints` | a revdiff review of a commit, CR description, issue, or release notes |
| `anchor.review-read.hints` | the first pass of `/anchor:review`, where you read the change |
| `anchor.items.hints` | a batch edit, and the items pass of `/anchor:review` |

### `anchor.reviewBudgetMins` :id=key-reviewbudgetmins

```bash
git config anchor.reviewBudgetMins 10
```

How many minutes of focused attention you expect this CR to get. It's an
*input*, not a length cap: a tight budget (≈5) makes `prepare-review` lead with
the essentials and cut asides hard; a generous one (≈30) keeps more supporting
context and depth.

It steers *what to include*, not the tone — a tight budget is no license for
punchy or marketing framing. For *how long* the result runs, see
[`anchor.cr.verbosity`](#key-crverbosity) and [Length knobs](#length-knobs).

### `anchor.issue.verbosity` :id=key-issueverbosity

```bash
git config anchor.issue.verbosity 100
```

Where an issue body sits between brevity and thoroughness. It sits highest of
the four because the audience is the people who'll do the work, and what reads
as detail to anyone else saves them a conversation.

Below `100` the prose tightens in order — callouts, then the approach's
explanation down to its load-bearing decisions, then Context's second paragraph.
**Acceptance criteria are never abbreviated**: they say what done means, so
they're the issue's floor the way the deep links are the CR's.

### `anchor.commit.verbosity` :id=key-commitverbosity

```bash
git config anchor.commit.verbosity 25
```

The same dial applied to the commit message body. Below `100` the body tightens
in order — asides, then the decisions-and-alternatives prose, then the context
paragraph — down to a floor of one sentence of *why*.

The subject line's format rules and the `Refs:` trailer stand at every setting,
and a trivial change still earns a subject-only message.

### `anchor.cr.verbosity` :id=key-crverbosity

```bash
git config anchor.cr.verbosity 50
```

Where a CR description sits between brevity and thoroughness, as an integer from
1 to 100. It is not a word budget — nothing is counted or truncated; the number
says how hard to lean on brevity when the two pull against each other.

`100` is the [CR-description template](/templates/cr-description)'s full shape;
below that the prose tightens, in the order the
[verbosity guide](/guides/cr-verbosity) sets out.

**It abbreviates sections, never removes them** — which sections a description
has is the template's call, so one that meets its condition is present at every
setting, down to its floor. It never cuts the *why* sentence or the Review
guide's deep links, and it steers length only, never register. See the
[`mr` / `pr` overrides](#key-mr-pr-verbosity) below.

### `anchor.gitlab.verbosity` / `anchor.github.verbosity` :id=key-mr-pr-verbosity

```bash
git config anchor.github.verbosity 25
```

Forge-specific overrides of [`anchor.cr.verbosity`](#key-crverbosity):
`gitlab.verbosity` applies on GitLab, `github.verbosity` on GitHub. When set, the
forge-specific key replaces `cr.verbosity` for that forge; otherwise `cr.verbosity`
applies.

### `anchor.release.verbosity` :id=key-releaseverbosity

```bash
git config anchor.release.verbosity 40
```

The same dial applied to release notes. It sits lowest of the four: the audience
is everyone using the project, and most of them are reading to find out whether
this release affects them.

Below `100` the notes shed rationale first, then the consequences a reader can
infer, down to a floor of each change stated as its effect on someone using the
project. **Every entry survives at every setting**, as do a breaking change's
migration steps — the dial shortens entries, it doesn't drop them.

### `anchor.commit.rules` :id=key-commitrules

```bash
git config anchor.commit.rules "prefix the subject with the affected module"
```

An extra rule layered onto `anchor`'s default commit-message rules, applied to
every message it drafts.

### `anchor.issue.rules` :id=key-issuerules

```bash
git config anchor.issue.rules "always include an acceptance-criteria checklist"
```

An extra rule layered onto `anchor`'s default issue rules, applied to every issue
the `issue` skill drafts.

### `anchor.cr.rules` :id=key-crrules

```bash
git config anchor.cr.rules "@-mention the on-call lead"
```

An extra rule layered onto the default CR-description rules — the forge-agnostic
default. See the [`mr` / `pr` overrides](#key-mr-pr-rules) below.

### `anchor.gitlab.rules` / `anchor.github.rules` :id=key-mr-pr-rules

```bash
git config anchor.github.rules "fill in the Risk & rollback section"
```

Forge-specific overrides of [`anchor.cr.rules`](#key-crrules): `gitlab.rules` applies
on GitLab, `github.rules` on GitHub. When set, the forge-specific key replaces
`cr.rules` for that forge; otherwise `cr.rules` applies.

### `anchor.cr.templateRepo` :id=key-crtemplaterepo

```bash
git config anchor.cr.templateRepo my-group/ci-templates
```

A repo holding the CR template to use when neither this repo nor the forge's own
inheritance supplies one. `prepare-review` reads it last, so it never overrides a
template the team already ships.

Give it as `group/project` on GitLab or `owner/repo` on GitHub; the template is
looked for in that repo's usual locations.

### `anchor.watchPipelineAfterPush` :id=key-watchpipelineafterpush

```bash
git config anchor.watchPipelineAfterPush false
```

Whether a skill that starts CI then watches it and reports it — the push for
`commit`, `resolve-feedback`, and `prepare-review`, the commit the forge writes
to the default branch for `merge`. See
[Watching the CI a skill starts](#watching-the-pipeline-after-a-push).

### `anchor.<skill>.watchPipelineAfterPush` :id=key-skill-watchpipelineafterpush

```bash
git config anchor.prepare-review.watchPipelineAfterPush false
```

The same knob for one skill, overriding the umbrella key above.

## In depth

### Ending a review :id=ending-a-review

Every review ends in one of the same four ways, whichever mode it runs in, so
what you learn in one carries to the other. What you press differs because the
tools do: a viewer returns notes, so you choose with a note; an editor returns
text and a status, so you choose with a save or a chord.

| You want to | `diff` (revdiff) | `edit` in Helix or Vim | `edit` in another editor |
| --- | --- | --- | --- |
| **Approve** | `ZZ` with no notes of your own, or `q` and Approve; to keep other notes as comments, put a note on the `ZZ` row in `(context).md` | `ZZ` | Save and quit |
| **Reject**: nothing the review gates happens | `ZQ` with no notes of your own, or `q` and Reject | `ZQ`, or `:cq` | Quit with exit code 1, or save an empty buffer |
| **Ask for changes** | Notes where they apply, then `q` | `ZD`: saves and reopens the draft in revdiff to annotate | Save, then quit with exit code 3 |
| **Leave without choosing** | `q` with no note, then Esc to go back into the review | Quit without saving | Quit without saving |
| **Switch tools** | — | `ZD`, as above | Exit code 3, as above |

A batch edit and the items pass of `/anchor:review` end differently, since a
note there answers one item rather than asking for changes: `q` always opens a
Confirm box counting what your answers decide, where `Z` confirms, `Q` stops,
and Esc goes back with your answers kept.

In revdiff, `e` opens the file under the cursor in `$EDITOR`. On a
description, issue body, or release notes, what you save becomes the draft, and
it comes back for approval as edited rather than going out on the Accept you
chose before reading it back. revdiff won't open a file that carries a note,
since an edit can detach the note from its line.

Leaving without choosing is never read as approval. The agent asks Accept,
Reject, or Reopen, and anything you type instead is taken as the change you
want. revdiff exits the same way for a `q` with nothing to say as for a `Q` that
threw your notes away, so `anchor` unbinds `Q` for its reviews and keeps the
rest of your bindings.

The verdict words are `lgtm`, `ship it`, `approve`, and `accept`, and `reject`,
`stop`, `abort`, and `cancel`, with case and a trailing `.` or `!` ignored. A
word counts only alone: beside other notes it is one more note, and `lgtm, but
rename it` asks for the rename. In a batch or an `/anchor:review` round, a word
on an item's note or row answers that item (`reject` drops it), and the whole
review is decided in the Confirm box `q` opens.

The chords are `anchor`'s, for the review alone: Helix reads them from a
workspace `.helix/config.toml` in the buffer's directory and merges them over
your own config, and Vim takes them as buffer-local maps. `ZD` is D for `diff`
mode, and keeps R, the letter a reviewer thinking "reject" reaches for, off the
switch. They take `Z`, Helix's sticky view mode, for the session. Any other non-zero exit, such as Vim's `:cq`,
halts the flow without a verdict, since a failing editor exits the same way.

### Work-tracker references

`anchor` carries a work-tracker reference into a commit or CR when you **mention
one** — it doesn't scrape it from the branch or guess. Mention a ticket while
committing (or have it in the changeset's context) and it lands as a `Refs:`
commit trailer and a link in the CR description. Two forms work:

- **A full tracker URL** is used as-is — e.g. `https://app.clickup.com/t/8a1b2c3d`
  or the workspace-scoped `https://app.clickup.com/t/9012345/8a1b2c3d`.
- **A bare id** is appended to `anchor.workTrackerBaseUri` — mention `8a1b2c3d`
  with the base set to `https://app.clickup.com/t/` and `anchor` builds the URL.
  Ids may be multi-segment (`9012345/8a1b2c3d`).

If you don't mention a ticket, `anchor` leaves the trailer off — it won't prompt
for one on every commit.

### Length knobs

Each artifact has its own verbosity dial, and the four defaults descend along the
lifecycle:

| | Dial | Default | Written for |
|---|---|---:|---|
| Issue | `anchor.issue.verbosity` | `75` | the few people who'll do the work |
| Commit | `anchor.commit.verbosity` | `50` | whoever lands here later, bisecting or reading `git log` |
| CR | `anchor.cr.verbosity` | `25` | reviewers, working through a queue |
| Release | `anchor.release.verbosity` | `10` | everyone using the project |

Each step out from the work widens the audience and narrows what they came for,
so brevity is warranted further out. The paragraph of background that saves the
implementer a conversation is the paragraph a release-notes reader skims past to
find whether this affects them. Set one to reshape one artifact; the four resolve
independently.

On CRs a second knob crosses that one. `reviewBudgetMins` and `cr.verbosity` both
make a description shorter, and they do it on different axes — which is why
turning one down is not a substitute for the other:

- **`reviewBudgetMins` decides what to include.** How many of the changeset's
  topics survive into the description at all. Turn it down and you get fewer
  things covered.
- **`cr.verbosity` decides how much prose those topics get.** Turn it down and you
  get the same coverage, written shorter.

Budget picks the content set; verbosity sets how much prose carries it.
A tight budget at `cr.verbosity 100` is a few topics explained in full; a generous
budget at `cr.verbosity 1` is broad coverage in telegraphic form. Reach for the
budget when descriptions cover things you don't care about, and for verbosity
when they cover the right things at too much length.

Neither knob cuts below the floor — one sentence of *why*, and the Review guide's
deep links. [The verbosity guide](/guides/cr-verbosity) renders one real changeset
at five settings, which is the way to pick a number.

### Watching the CI a skill starts :id=watching-the-pipeline-after-a-push

A skill that causes a run is the one holding the answer to whether it went
green. `commit`, `resolve-feedback`, and `prepare-review` watch the pipeline
their push triggered; `merge` watches the one the commit the forge wrote to the
default branch triggered, which on most repos is what deploys or publishes. Each
runs to a terminal state and reports as a table of runs and jobs.

`/anchor:release` watches the run that publishes, through `/anchor:pipeline`.
That watch is the release itself rather than a report alongside one, so this key
doesn't reach it.

Two things bound it, both handled for you:

- **One report per pipeline.** The skills gate on the runs already reported, so
  a CR opened on the commit `commit` just pushed and reported doesn't report the
  same pipeline a second time. A rebase, a follow-up commit, a re-run, or a
  pipeline that only opening the CR starts (`on: pull_request`) are each a
  pipeline nobody has seen, and get their own report.
- **A bounded wait.** The watch stops at the poll ceiling
  (`PIPELINE_WATCH_TIMEOUT`, 30 minutes by default) and reports the last state
  with a link rather than waiting on a pipeline that never settles. A repo whose
  CI doesn't run on push reports that no pipeline appeared.

Turn it off per skill or across the board — most useful where one skill's report
is the noisy one:

```bash
git config anchor.merge.watchPipelineAfterPush false  # this skill only
git config anchor.watchPipelineAfterPush false       # every skill this key reaches
```

A per-skill key wins over the umbrella one in both directions, so an umbrella
`false` plus `anchor.commit.watchPipelineAfterPush true` reports the commit you
just made and nothing else.

### Review config :id=review-config

`anchor` hands the review tool only what the review *is*: the diff range (or
the two paths), the header, and the channel it reads the verdict back from. How
the diff *looks* stays the tool's own knob, so set your preferences in the tool's
config rather than looking for an `anchor.*` key. `anchor` passes no presentation
flags, so nothing it sends overrides what you set there.

#### Review config: `diff` (revdiff) :id=review-config-diff

revdiff reads
[`~/.config/revdiff/config`](https://revdiff.com/docs.html#config-file), an INI
file whose keys are the long flag names:

```ini
compact          = true
cross-file-hunks = true
theme            = dracula
wrap             = true
```

It reads that file itself, so the same preferences apply whether you run it by
hand or `anchor` opens it.

Prefer the file over the matching `REVDIFF_*` environment variables. `anchor`
opens the TUI in a terminal of its own, and that terminal starts with a
named set of the caller's environment — `PATH`, the locale, and
`EDITOR`/`VISUAL` — rather than a copy of your shell's. So an
`export REVDIFF_WRAP=true` in `.zshrc` reaches a `revdiff` you start yourself and
can miss the one `anchor` opens. `REVDIFF_CONFIG` is the exception: `anchor`
reads it and passes the path through as `--config`. See
[revdiff's options](https://revdiff.com/docs.html#options) for the full list.

**How a revdiff review ends.** Quit with `q`. With no notes of your own, the
pane asks you to approve or reject; any note sends the draft back for another
look. `ZZ` approves and `ZQ` rejects in one go: `Z` quits revdiff, and the second
key answers the box that asks for a verdict. The rest, and how it compares with an editor review, is in [Ending a
review](#ending-a-review). A review of one drafted file (a CR description, an
issue body, release notes) opens the same way, in a scratch repo that holds the
draft and `(context).md`.

revdiff renders in a terminal, so this tool needs somewhere `anchor` can put
one ([supported hosts](#review-hosts)), and reaches exactly as far as an
editor review does. Where there is none, a revdiff review
reports `no-verdict` naming that rather than opening on nothing.

#### Review config: `edit` :id=review-config-edit

The `edit` mode opens the editor git would open, so the knob is git's own:

```bash
git config core.editor "code --wait"   # or set VISUAL / EDITOR
```

`anchor` walks these in order and takes the first that names something:

| # | Source | Notes |
|--:|---|---|
| 1 | `GIT_EDITOR` | Ignored when it is a no-op (`true`, `:`) — the way an agent harness keeps git from opening editors. Honoring it would open nothing, change nothing, and read as approval. |
| 2 | `git config core.editor` | The one to set if you want this decided per repo or globally. |
| 3 | `VISUAL`, then `EDITOR` | Where git looks next. Claude Code exposes no editor setting of its own, and its transcript viewer documents these two, so one value can steer both it and `anchor`. |
| 4 | git's compiled default | Whatever a plain `git commit` opens here, usually `vi` — when there is a terminal to host it. |
| 5 | A blocking VS Code on `PATH` | `code --wait`, then `code-insiders --wait`. `anchor`'s own preference, not git's, and where it lands with nowhere to put a terminal. |

Rungs 4 and 5 are where `anchor` goes past git: git's chain ends at 4, and a
session that exports `GIT_EDITOR=true` with nothing else set would otherwise
have no editor at all on a machine where `git commit` opens one.

Which of the two comes first depends on where `anchor` can draw. Inside tmux or
zellij, or an iTerm2 or agterm session, it can open a terminal (see below), so it takes the editor
`git commit` would open and puts it in a pane it labels, focuses, and closes
behind you. With nowhere to host a terminal — a plain SSH session, a CI step —
VS Code's own window is the only thing that reaches you at all.

Both rungs are `anchor` guessing. When it lands on one, it says so as it opens
the review and names the key that would settle it — so the hint arrives next to
the editor you didn't pick, and stops once you have.

To change it, set rung 2 or 3 — both override everything under them:

```bash
git config --global core.editor "vim"           # every repo
git config core.editor "code --wait"            # this repo only
export VISUAL="code --wait"                     # this shell, and Ctrl+G with it
```

A GUI editor has to **block**, and the flag that makes it is part of how you
invoke it — `--wait` on VS Code, `-w` on Sublime and TextMate, `-W` on BBEdit,
`-f` on gvim. Without it the editor returns the instant it hands the file over,
so there is nothing to save and the review reports that rather than reading an
untouched draft as approval. `anchor` names the flag you're missing when that
happens, so the fix arrives with the failure. Rung 5 stays narrow to the VS Code
family for the same reason the flags are read rather than guessed: an editor
`anchor` doesn't know is a `core.editor` away.

##### Supported hosts :id=review-hosts

A terminal editor needs a terminal, and so does a diff viewer. Claude Code gives
a plugin none, so `anchor` puts one up — and both kinds of review reach the same
set, in this order:

| Host | When it's used |
|---|---|
| tmux popup | You're inside tmux. |
| A zellij floating pane | You're inside zellij 0.44 or later. It opens on the tab the session is in, even when you're looking at another, and closes when you quit. From WSL under a zellij running on Windows, `anchor` calls `zellij.exe` and the pane runs the review through `wsl.exe`. Both need to be on the `PATH`, and `WSLENV` has to name `ZELLIJ`, `ZELLIJ_SESSION_NAME`, and `ZELLIJ_PANE_ID`, so the session and pane reach the WSL shell. Not from Git Bash. |
| A blocking GUI editor's own window | `edit` reviews only — the editor draws its own window, so no terminal is needed. |
| An iTerm2 split | The calling session can be named — sideways on a wide window, below on a narrow one, and closed again when you quit. |
| An agterm overlay | The calling session can be named (`AGTERM_SESSION_ID`) and `agtermctl` is on `PATH`. A floating panel over that session, opened in place without switching tabs and closed again when you quit. While it waits, the session's sidebar row shows the blocked status. |

Anywhere else, point an environment variable at a script of your own:

| Variable | Takes | Covers |
|---|---|---|
| `ANCHOR_HOST_RUNNER` | A `sh` command string as its one argument. Run it in a terminal you can see and wait for it to finish. The string runs everything the review needs in that terminal, including the approve-or-reject question a diff review asks when you quit without choosing, and `anchor` reads the review's result itself. Exit nonzero only when the terminal can't be opened. | Both kinds of review, in place of every host above. |
| `ANCHOR_EDITOR_LAUNCHER` | The path of the drafted file. Open your editor on it and block until it closes. | `edit` reviews only. |

`anchor` waits as long as you take. What ends the wait early is the review
closing without reporting a result, which means the editor never got to save.

##### Picking a terminal editor

The job here is narrow: read one markdown document, change a few lines, save.
There is no project to navigate and no build to run, so what suits it is an
editor whose save and quit you can reach without stopping to think — a different
question from which editor you want for a day of code.

| Editor | Install | Why you'd pick it |
| --- | --- | --- |
| **[helix](https://github.com/helix-editor/helix)** — recommended | `brew install helix` | Modal, but selection-first: pick the text, then act on it, with a prompt that names every key as you type it, so nothing has to be memorized first. Worth the learning if you'd also live in it — tree-sitter and LSP are built in. Runs as `hx`. |
| [amp](https://github.com/jmacdonald/amp) | see [amp.rs](https://amp.rs) | Vim's modal model, simplified. The comfortable pick if Vim already is. |
| [fresh](https://github.com/sinelaw/fresh) | see the repo | No modes and no configuration, with IDE features — LSP, multi-cursor, a command palette — if you want the editor to do more than take a draft. |

Point git at the one you pick:

```bash
git config --global core.editor hx
```

**Saving is what approves the draft.** Save it — `ZZ` in helix, unchanged if it
already reads right — and what you saved *is* the artifact. `ZQ` (or `:cq`) rejects it, `ZD`
switches to revdiff, and quitting without saving gets you asked which you meant
([Ending a review](#ending-a-review)).

The save is read from the buffer, not from how the editor left, so saving and
then losing the terminal still counts: what you wrote is on disk and `anchor`
takes it.

**Quit the editor, don't close its pane.** A terminal editor is drawing inside a
pane `anchor` opened, so `⌘W` and `⌘Q` reach the terminal rather than the editor and
take it down mid-edit. If you saved first, that save is your answer and the
review is graded on it; if you didn't, the review reports `pane-closed` and
nothing it gated happens. Your draft survives either way; re-run to review it
again.

### A mode per subject :id=a-mode-per-subject

A review resolves on two axes, and only one of them is yours to set:

- **mode** — the shape: `edit` or `diff`. **Not configurable.** Which shape fits
  is a property of what's being reviewed, so the subject answers it and there's
  no key to get it wrong with.
- **tool** — the tool that runs the shape. [`anchor.edit.tool`](#key-edit-tool)
  names the editor, and every `diff` review opens in revdiff
  ([`anchor.diff.tool`](#key-diff-tool) is ignored in 2.0).

The mode turns on one question: **has this review got a diff to show?**

| Subject | Mode | Why |
|---|---|---|
| One file with no prior version — a first issue body, a description on a CR that has none, release notes with an empty baseline | `edit` | There is nothing to diff. A viewer marks every line as added and asks you to comment your way to a rewrite of a document an editor could have handed you. |
| Anything else — a changeset, or a draft revised against the version before it | `diff` | Real hunks, and per-hunk annotation is what a viewer is for. A git range names a base by construction, so it always lands here. |

The subject decides, not the skill that asked. `/anchor:issue` opens an editor
when it files a new body and a viewer when it updates one; the second pass of a
`/anchor:prepare-review` description lands in the viewer, which is where "what
did the feedback change" is legible.

What you name is the editor an `edit` review opens:

```bash
git config anchor.edit.tool hx        # the editor an edit review opens
```

It is global to the repo: the editor that suits a draft suits it wherever a
draft comes up, so there is no per-skill split to keep in sync.

Until you set it, the launch message says the editor was `anchor`'s pick and
names the key, the same hint the editor ladder prints.

**What `editor` does with the draft.** It opens the artifact in a buffer with the
change under review below a scissors line, the way `git commit --verbose` does.
A commit message opens as `<repo>@<branch>/COMMIT_EDITMSG`, so your editor's
gitcommit mode greys the context and colours the diff:

```text
Add retry to checkout

The gateway drops idle connections, so the first call after …

# ------------------------ >8 ------------------------
# Do not modify or remove the line above.
# Everything below the line above is ignored.
# ╭──────────────────────────────────────────────────────────────────────────╮
# │ `ZZ` approve the text above the line, as saved                           │
# │ `ZQ` or `:cq` reject it (exit code 1): nothing this review gates happens │
# │ `ZD` ask for changes in revdiff (saves, then exit code 3)                │
# │ Quit without saving (`:q!`), and you're asked what to do.                │
# │                                                                          │
# │ *Tell the agent "hide hints" to stop showing this box.*                  │
# ╰──────────────────────────────────────────────────────────────────────────╯
```

**Asking for a change instead of making it.** Some drafts need a change you'd
rather describe than write. `ZD` (or save, then quit with exit code 3) reopens
the same review in revdiff with the draft as saved, where a note on a line asks
Claude to revise it. Any edit you saved before switching is kept.

A CR description, an issue body, or release notes opens as a `.md` buffer,
where `#` is a heading, so the same context sits in an HTML comment under the
scissors line instead.

Whatever you save above that line **is** the artifact — `anchor` takes it
verbatim rather than re-drafting from it. Unlike `git commit`, lines beginning
with `#` are kept: three of the four artifacts are markdown, where `#` is a
heading.

Below the line, the review's details start with the step that opened it and
what approving does next. The buffer is named for the repo, branch, and artifact
(`anchor@add-retry.commit-message.txt`), so an editor's title or status line
says what you're reviewing. Helix starts in the buffer's own directory, so its
status line shows that name rather than a temp path.

**When the tool isn't there.** `anchor` asks whether a review can actually open
before it opens one. A `diff` review without revdiff stops there and names the
install. What gives way is a *default*: a defaulted `editor` with nowhere to
open gives way to revdiff where revdiff can open, named in one line rather than
discovered as a surprise window, since nobody asked for the editor. A tool you
named in the config is kept whether or not it can open, and reports what's
missing — handing you a diff viewer when you asked for the editor would answer a
question you didn't ask.

An editor carries one artifact, so it has nothing to show for a review that is a
diff on its own — `/anchor:commit`'s push-existing path, where there are
unpushed commits and no drafted message. That review halts and names the key to
change rather than passing a diff nobody saw.

### Qualifying by forge and by destination

`cr` is the artifact-type qualifier CR settings land on, and a forge qualifier —
`gitlab` or `github`, picked by the `origin` remote — overrides it where set.
`prepare-review` resolves each setting independently, so `anchor.github.verbosity`
with no `anchor.github.rules` changes the length on GitHub and leaves the rules
on `anchor.cr.rules`. Set the `cr` key alone for one setting everywhere; add a
forge qualifier only where a forge needs something different.

```bash
git config --global anchor.github.rules "never mention internal service names"
```

### Renamed keys :id=key-migration

The qualifier used to be a camelCase prefix on some settings and a subsection on
others. It is a subsection on all of them now:

| Was | Now |
|---|---|
| `anchor.crVerbosity` | `anchor.cr.verbosity` |
| `anchor.mrVerbosity` / `anchor.prVerbosity` | `anchor.gitlab.verbosity` / `anchor.github.verbosity` |
| `anchor.commitVerbosity` | `anchor.commit.verbosity` |
| `anchor.issueVerbosity` | `anchor.issue.verbosity` |
| `anchor.releaseVerbosity` | `anchor.release.verbosity` |
| `anchor.crRules` | `anchor.cr.rules` |
| `anchor.mrRules` / `anchor.prRules` | `anchor.gitlab.rules` / `anchor.github.rules` |
| `anchor.commitRules` | `anchor.commit.rules` |
| `anchor.issueRules` | `anchor.issue.rules` |
| `anchor.crTemplateRepo` | `anchor.cr.templateRepo` |

`anchor.reviewBudgetMins`, `anchor.workTrackerBaseUri`,
`anchor.watchPipelineAfterPush`, `anchor.<skill>.watchPipelineAfterPush`, and
`anchor.edit.tool` are unchanged. `anchor.diff.tool` is ignored in 2.0
([`anchor.diff.tool`](#key-diff-tool)).

**Old names are not carried over.** A key set under one no longer does anything;
`anchor` reports it and names the key that replaced it, so you can move it
yourself. The `mr` / `pr` pair is why: those were forge overrides of the *CR
rules alone*, where `anchor.gitlab.*` and `anchor.github.*` qualify every
artifact published to that forge. Carrying `prRules` to `anchor.github.rules`
would quietly apply to your commits, issues, and release notes a rule you wrote
for pull request descriptions. A rename that doesn't preserve meaning isn't one
`anchor` should make for you.

## Examples

```bash
# Point anchor at your work tracker so a mentioned bare id expands to a full link
git config anchor.workTrackerBaseUri https://app.clickup.com/t/

# This team reviews fast — cover fewer topics, and write them shorter
git config anchor.reviewBudgetMins 5
git config anchor.cr.verbosity 25

# A standing rule on GitHub PRs only
git config anchor.github.rules "fill in the Risk & rollback section"
```

## Scope — which layer a value is read from

This is git's own sense of the word, the one `git config --show-scope` prints,
and it is a different axis from the [qualifier](#key-naming) in the key name: the
qualifier says *what a setting applies to*, the scope says *which file it was
read from*.

`git config` layers the same way it does everywhere else — project-local overrides
global, global overrides system. Pick the layer by where the knob should apply:

```bash
git config anchor.reviewBudgetMins 10                                    # this project only (.git/config, untracked)
git config --global anchor.workTrackerBaseUri https://app.clickup.com/t/  # all your repos
```

## What configures what

`git config` knobs and forge templates shape **what goes in and where** — the
trailer, the checklist, the sections, the review budget. `anchor` brings **how
it's written** — the tone, the why-not-what, the criticality ordering — into
whatever shape you give it. The two compose; neither has to fight the other.
