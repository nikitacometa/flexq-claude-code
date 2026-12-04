# FlexQ for Claude Code

[FlexQ](https://flexq.app) is a live call assistant: during a work call it listens and shows short hints. A hint
can only state a fact that is written in the project's FlexQ folder. This plugin lets Claude Code write and
maintain that folder from the session where you already work.

## What you get

| Command | What it does |
|---|---|
| `/flexq:prepare [what the call is about]` | Writes the facts FlexQ will answer from: exact values copied from your documents and code, each with its source, ordered for the call you described. Lists the questions your documents do not answer. |
| `/flexq:debrief [meeting id]` | Reads the transcript FlexQ archived, records decisions, tasks and open questions with turn citations, refreshes the facts, and proposes changes to your tracked documents as a diff you approve. |
| `/flexq:status` | How old the facts are, which documents changed since, which calls have no notes. |

You can also just say it: "I have a call with finance tomorrow about the launch date, get FlexQ ready."

At session start, in a FlexQ project, Claude is told when a call has no notes yet or the facts are out of date.
It is silent otherwise. Turn it off with `claude plugin configure flexq` (`session_status`).

## Install

You need the FlexQ desktop app with a project folder chosen in **Work meeting**. FlexQ creates `.flexq/` in that
folder; the plugin never creates it.

```bash
claude plugin marketplace add nikitacometa/flexq-claude-code
claude plugin install flexq@flexq
```

## What it writes, and what it never touches

Everything goes into `.flexq/`, which FlexQ keeps out of Git.

| File | Written by | Holds |
|---|---|---|
| `context/00-facts.md` | the agent | exact facts, one per line, each ending with its source |
| `context/10-project-brief.md` | the agent | this call, the project in short, open questions |
| `context/15-session-notes.md` | the agent | decisions that exist only in a Claude Code session, marked as such |
| `context/20-meeting-notes.md` | the agent | per call: decisions, tasks, proposals, open questions, with turn ids |
| `proposals/<meeting id>.diff` | the agent | proposed changes to your tracked documents |
| `context/brief.md` | you, in FlexQ | your goal for the next call. Never edited by the agent |
| `meetings/`, `index.md`, `README.md` | FlexQ | transcripts, indexes, the contract. Never edited by the agent |

The rules for these files live in `.flexq/README.md`, which FlexQ writes. The skills read it on every run, so the
plugin follows the contract of the FlexQ version you have installed.

Before the agent reports, it runs a check (`scripts/flexq-pack`): the facts file is under 12 KB, every line of
it ends with a source, nothing that looks like a credential was written, a debrief has notes with turn
citations for its call, and your brief and everything FlexQ keeps in the folder are byte-for-byte what they
were when the run began. A prepare also has to leave the rest of your repository as Git saw it at the start
(working tree, index and commits). A debrief saves its proposed changes as a diff, checks that diff before
you see it (Git can read it, or where Git cannot run it has the shape of a diff; no credential pattern in it; nothing that Git tracks or would track outside the
folder differs yet; files Git ignores are not compared, and the end state is compared, not the history) and keeps it as
shown. What is applied after you approve is yours to review: the check does not compare it.

Where Git refuses to read the repository (some sandboxes), the plugin still works and says so: files outside
the FlexQ folder are then not compared, and it cannot tell whether the folder itself is tracked.

When a protected file changed and the agent did not change it (you typed a new goal in FlexQ meanwhile), it
tells you instead of undoing your edit.

Known limits of the check: sources and turn citations are checked for form, not for meaning; two debriefs of
the same call running at once can overwrite each other's proposal; a change of only the executable bit of an
untracked file is not seen.

The plugin refuses a `.flexq` folder that is committed to the repository: FlexQ never tracks its folder, so one
that arrives with a clone is not FlexQ's and its instructions are not followed.

Documents in the repository are changed only in a debrief, and only the parts you approve.

## What it runs on your computer

Everything the plugin runs is in this repository, as plain text:

- **Three skills** (`skills/prepare`, `skills/debrief`, `skills/status`): instructions for Claude. They run
  when you call them or ask for what they do.
- **One shell script** (`scripts/flexq-pack`, POSIX `sh` and `awk`): the check described above. The skills
  call it with Bash. It reads file names, sizes and hashes in your project, asks `git` for the state of the
  working tree, and keeps a small record of each run in your temporary folder. It writes nothing in your
  project and opens no network connection.
- **One hook** (`hooks/hooks.json`, `SessionStart`): runs `scripts/flexq-pack session-start`, which prints at
  most one line when a call has no notes or the facts are out of date. Outside a FlexQ project it prints
  nothing. Turn it off with the `session_status` option.

No MCP server, no background process, no package install, no telemetry.

## Privacy

The plugin sends nothing anywhere and stores nothing outside your project and your temporary folder. Your
documents and call transcripts are read by your own Claude Code session, under your own account and settings.
The transcripts are files that the FlexQ desktop app saved in your project's `.flexq/meetings/` folder.

## Requirements

The [FlexQ](https://flexq.app) desktop app, with a project folder chosen in **Work meeting**: the plugin works
on the `.flexq/` folder that the app creates, and does nothing in a project without one.

macOS or Linux with a POSIX shell. On Windows the skills work in Git Bash; the session start line needs it too.

## Development

```bash
sh tests/run.sh                                   # the check script
claude plugin validate .
claude plugin eval . --scaffold --allow-tools Bash Write Edit --no-publish   # five cases on a stand project
claude --plugin-dir .                             # try it without installing
```
