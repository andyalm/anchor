# Asking for approval of a draft

A skill that drafts something to publish under the user's name (an issue body,
a CR description, release notes, a commit message, a thread reply) needs the
user to have read the exact text before it publishes (CONFIRM-01). This guide is
how a question asking for that approval makes sure they have.

## The review tool comes first

Where a review tool can open, the review is the gate: the draft opens in the
user's editor (`edit` mode) or in revdiff (`diff` mode), and its verdict decides,
per `running-a-review.md`. A chat question offering to publish is never the
first thing a skill asks. It is reached only where the review didn't grade the
draft (`review-fallback.md`), or for a short text a skill presents in chat by
design (a single thread reply, a corrected commit message).

The reason is what the question dialog does to the screen. `AskUserQuestion`
opens a dialog that can be the only thing the user sees while it is open: text
written earlier in the turn may be scrolled away or hidden behind it, and in the
VS Code extension the widget has been reported to hide the message sent just
before it. A draft presented above a question is a draft the user may never see.
A review tool *is* the draft, on screen, until they answer.

## When the question is asked in chat

Each of these holds every time a chat question offers to publish a draft.

**Present the draft as text first.** The full text goes in the reply, verbatim,
as `execute-quietly.md` and UX-04 require. A Write that saved it to a temp file,
or a command that printed it, showed the user nothing.

**Put the draft in the question.** The option that publishes carries the draft
as its `preview`, exactly as it will publish: the heading line and title and the
metadata line where the skill presents them, then the body (or, on an update,
the diff against what the forge holds now). The preview is the one place the
user is sure to be looking when they choose. It is never a summary of the draft:
a user approving a summary approved the summary.

A tall preview is clipped to the dialog, with the hidden lines counted and no
way to scroll to them. So where the draft runs longer than a screen, the
question text also names the draft file as a clickable path, and says the
preview is cut short. The draft has to be readable in full from the dialog or
from a link the dialog gives.

**Send the question alone.** The question is the only tool call in its message:
never in the same batch of tool calls as the Write that saves the draft, the
diff that compares it, or anything else. Tool calls in one batch go out
together, so a question batched with the draft's Write opens before any text of
the draft has reached the screen, and the user answers a question about a draft
they have not seen. Write the draft, read the result, present it, and only then
ask.

**Don't treat a bare answer as approval.** Free text answering the question
("ok", "yes") can't be told apart from an answer to something else on screen.
Only the option that names the write publishes, or a typed answer that names it
itself.

## What doesn't change

A review's own follow-up questions (Accept, Reject, or Reopen after an
`undecided` close; a batch's send-as-left) come after the user has had the
draft in a review tool, and `running-a-review.md` governs them. A question with
no draft to approve (a merge, a branch, a force-push) states in the question
what it will do, as each skill sets out.
