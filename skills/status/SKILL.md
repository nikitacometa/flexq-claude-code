---
name: status
description: Show the state of this project's FlexQ call context - how old the facts are, which documents changed since, and which recorded calls have no notes yet. Use when the user asks whether FlexQ is ready for a call, whether the context is fresh, or what is left to debrief.
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/scripts/flexq-pack" *)
---

Run:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/flexq-pack" status
```

Exit code 3 means this directory is not a FlexQ project, exit code 4 that its FlexQ folder is not safe to use:
give the user what it printed and stop.

Otherwise answer in at most four lines, in the user's language: how old the facts are, how many documents
changed since (name up to three), how many calls have no notes. End with the one command that fits:
`/flexq:debrief` when a call has no notes, else `/flexq:prepare` when documents changed or there are no facts
yet, else say the context is current. Read nothing else and change nothing.
