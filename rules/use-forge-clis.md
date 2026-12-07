---
trigger: always_on
---

# Drive forge operations through `gh` / `glab`

When the user shares a forge URL or asks about a change request, issue, or
repository, use the forge's dedicated CLI — `gh` for GitHub, `glab` for
GitLab. Pick by the `origin` remote. Both CLIs reason reliably from explicit
flags, and `anchor`'s skills standardize on them.

**The line is authoring vs. mechanical.** *Authoring* a forge artifact —
composing the why-first prose a reader leads with — goes through the `anchor`
skill that shapes it. `gh` / `glab` is for the *mechanical* and *query* half:
viewing, listing, labeling, assigning, closing, status checks. The CLIs are the
tool for the mechanical half, never a substitute for the skill on the authoring
half — even when the artifact is only a sub-step of a larger task (a rollback, a
follow-up fix).

- **Writing or revising a CR description → `/anchor:prepare-review`**, never a
  bare `gh pr create` / `glab mr create` or a `--body` on an edit. A raw
  `create` lands the CR non-draft, with the project template's checklist left
  intact and no Review guide; `prepare-review` sets the draft flag, composes the
  project template, drafts the canonical Review guide, and reports whether the
  source branch will be deleted on merge (`--remove-source-branch` on GitLab;
  GitHub has only the repo-wide setting, so it offers to turn that on).

  **The link a push prints is the same raw create, one step further away.**
  Pushing a new branch makes GitHub emit a `Create a pull request for '<branch>'`
  URL and GitLab a `merge_requests/new` one. Relaying that URL hands the user the
  web form, which lands exactly the CR a bare `create` would and puts the
  drafting on them. Say `/anchor:prepare-review` instead.
- **Filing or updating an issue → `/anchor:issue`**, never a bare
  `gh issue create --body` / `glab issue create --description`. The skill leads
  the issue with *why* the work is needed, written for a reader who's never seen
  that part of the system — the shape a raw `create` drops.
- **Publishing a release → `/anchor:release`**, never a bare
  `gh release create` / `glab release create`, and never `--generate-notes`. The
  skill establishes who owns the version bump before anything is written — a
  hand-bump on a repo whose CI workflow also bumps lands two conflicting commits —
  and writes notes describing each change's effect on someone *using* the project.
  A generated body is the costlier mistake of the two: where a workflow proxies the
  release body into the changelog, it permanently lands a list of unrelated prior
  CRs there. A release-workflow dispatch (`gh workflow run … -f bump=<level>`) is
  the same publish.

The moment work needs a PR/MR body, an issue body, or release notes, hand off to
the skill rather than improvising the `create` inline. A hook denies the raw CR
and release writes; when it does, invoke the skill rather than handing the
command to the user to run with `!`. Editing or querying an
*existing* CR, issue, or release — labels, assignees, state, comments, views —
still uses the CLI directly.

For any multi-line body the skill produces (tables, code fences) — CR
descriptions, issue bodies, comments — write it to a unique temp file
(`$(mktemp -u /tmp/cr-body.XXXXXX).md`) and pass it by file (`--body-file`,
`-F description=@<path>`); never inline escape-quoted strings. The literal `/tmp`
is deliberate — `${TMPDIR:-/tmp}` resolves outside an `Edit(//tmp/**)` grant on
any platform that sets `TMPDIR`, macOS always among them, and the caller pays a
prompt every run. The paths, the allow rules that cover them, and the
PowerShell-only case are in
`${CLAUDE_PLUGIN_ROOT}/guides/temp-paths.md`. (That's the skill
writing the body it composed — the mechanical half — not a consumer
hand-authoring one.)

**Screenshots upload with the write, on GitHub as on GitLab.** Leave a local
image in the body by its path; `prepare-review.sh` uploads it with a CR
description, and for any other body run
`${CLAUDE_PLUGIN_ROOT}/scripts/host-images.sh <body-file>` first: on GitHub it
prints one `ATTACH=<path>` per image, each an `--attach <path>` to add to the
`gh` write (gh 2.99.0+), and on GitLab it uploads and rewrites the references
itself. Don't tell the user images need the web UI or ask them to drag files in.

For anything beyond these basics — creation defaults, line-anchored
discussions, the known CLI gaps and their workarounds — read the bundled
forge cookbook before re-deriving an invocation:
`${CLAUDE_PLUGIN_ROOT}/guides/forge-cookbook.md`
