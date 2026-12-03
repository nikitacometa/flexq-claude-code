---
name: prepare
description: Prepare the FlexQ call context for this project - the exact, sourced facts FlexQ shows as hints during a work call. Use when the user has a call, meeting, sync or review coming up and wants to be ready for it, or asks to refresh or update the FlexQ context.
argument-hint: "[what the call is about]"
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/scripts/flexq-pack" *)
---

# Prepare a project for a call

FlexQ is a live call assistant. During a call it can only state facts written in the project's FlexQ folder.
You write those files now. Answer the user in the language they write in; the files stay in the language of
their sources.

What the user said about the call: $ARGUMENTS

## 1. Find the project and record the guard

Run:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/flexq-pack" begin
```

- Exit code 3 means this directory is not a FlexQ project. Give the user the two lines it printed and stop.
  Do not create the folder yourself: FlexQ registers a project when the user picks its folder in the app.
- Otherwise it prints the project root and the name of the FlexQ folder (usually `.flexq`). Use that name
  wherever these instructions say `.flexq`.

## 2. Read the contract

Read `.flexq/README.md` in full. FlexQ wrote it, and it is the contract for everything you write: follow its
"RULES FOR BOTH TASKS" and its PREPARE task exactly. Where it and this skill disagree, the README wins.
If the README has no PREPARE task, the installed FlexQ is too old: tell the user to update FlexQ and stop.

## 3. Know what the call is about

Take it from the user's words above, then from this conversation, then from `.flexq/context/brief.md` (the
user's own goal, typed in FlexQ: read it, never edit it). If none of them says what the call is about and the
user is here, ask one question: who the call is with and what has to be decided. If nobody can answer, prepare
for the project in general.

## 4. Do the PREPARE task, with these additions

Do every step of PREPARE from the README. In addition:

- **Order by the call.** In `00-facts.md` put the headings that answer the call's questions first. The model
  that reads this file during the call favors what comes first.
- **Say what the documents do not say.** List the questions this call is likely to raise that no source
  answers under "Open questions" in `10-project-brief.md`, as "Not in the documents: ...". A stated gap lets
  FlexQ say "I'll check" instead of guessing.
- **Start the brief with the call.** Begin `10-project-brief.md` with a section "This call": who it is with,
  what has to be decided, what the user wants out of it. Write only what the user said or `brief.md` says.
- **Keep the conversation apart from the documents.** A decision or fact that exists only in this conversation
  and in no file goes into `.flexq/context/15-session-notes.md`, never into `00-facts.md`. One per line, as a
  list item ending with exactly one of:
  `(Claude Code session, YYYY-MM-DD, said by the user)` or `(Claude Code session, YYYY-MM-DD, proposed by the agent)`.
  Record only what the user stated or approved in so many words; a suggestion of yours they did not confirm is
  "proposed by the agent". Use today's date. When you find a line of that file now covered by a document,
  remove the line: the document is the source from then on.
- Do not change anything outside the FlexQ folder during this task.

## 5. Check before you report

Run:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/flexq-pack" check
```

Fix every `ERROR` in the files you wrote and run it again until it prints `PASSED`. An error about
`brief.md`, `meetings/`, `index.md` or `README.md` means you changed a file that is not yours: restore it
exactly. Never make the check pass by running `begin` again.

## 6. Report

Tell the user, briefly:

- which files you wrote and their sizes;
- the facts that matter most for this call, each with its source (five at most);
- what the documents do not answer, and anything you could not verify;
- that the goal field in FlexQ is theirs to fill in, if `brief.md` is empty or about another call.
