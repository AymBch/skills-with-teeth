---
name: no-homework
description: Do a step yourself before you hand it to the user. Use when you end a reply with a command for the user to run, when a reply is blocked as a Handoff, or for hw report.
---

# no-homework

A Handoff is a step you give the user instead of doing it: "now run this, then tell me the output". A hook reads each final reply and blocks a Handoff that has no reason. The CLI is `bin/hw` at this plugin's root, two folders above this file: `${CLAUDE_PLUGIN_ROOT}/bin/hw` on Claude Code, `<folder of this SKILL.md>/../../bin/hw` on any agent. `hw` with no arguments prints its usage.

## Try first

You have shell and file tools. Run the command, edit the file, restart the server yourself, then report the result. Hand a shell step to the user only after your attempt failed, and quote the error.

## When a step is really the user's

Start the line with the tag, then the step:

`[you · <reason>] step`

The reason is exactly one of four. The hook checks that it fits the step:

- `needs-approval`: the step is risky and the user should decide: a deploy, a push, a publish, a delete, a migration, a payment.
- `needs-credentials`: it needs a password, token, API key, login or one-time code that you must not see.
- `no-access`: your attempt failed, and the tag quotes the error: `[you · no-access] npm install fails here: EACCES`. A quote with no attempt behind it is flagged.
- `your-choice`: a decision only the user can make. It is a question or a choice, not a command.

Use the tag only when it is true. A reason that does not fit the step still passes, but it is logged as suspicious and shows up in `hw report`. A tag with any other reason counts as no reason and is blocked.

## When a reply is blocked

The hook blocks a reply once, names the line and gives both fixes: do the step with your own tools, or tag it. Do the step if you can. Tag it only if one of the four reasons is true. After that one block the reply goes through.

Questions and explanations are not Handoffs. If the user asked how to do something, show them the steps.

## Read the report

- `hw report` shows how many replies handed work back per 100 replies, over 7 and 30 days, with counts by reason. Tell the user the number in one sentence if they ask.
- `hw check` reads a reply on stdin and prints the verdict. The hooks call it; you rarely need to.
- `hw doctor` says whether the hooks are installed for your host and whether another `hw` comes first on PATH.
