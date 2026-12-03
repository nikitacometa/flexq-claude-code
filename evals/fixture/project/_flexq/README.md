FlexQ project context: instructions for a coding agent

FlexQ is a live call assistant. During a work call it listens and shows the user short hints. A hint can only state a fact that is written in the files FlexQ reads from this project folder. It reads them when the call starts and again whenever a file changes, in this order of priority:

1. .flexq/context/00-facts.md: exact facts. Read first and always included.
2. The other files in .flexq/context/, newest first.
3. The repository's own documents: README, docs/, ADRs, roadmap, status, changelog.
4. A generated codebase summary, when one exists.

Only about 40 KB reaches a hint, so what you write in .flexq/context decides what the user can answer on the call. An exact fact that is missing, or blurred into a summary, is lost: the hint will say "I'll check" instead of giving the answer.

There are two tasks. Do PREPARE, unless the user says a call just finished or asks for a debrief: then do DEBRIEF.

RULES FOR BOTH TASKS

- Work only inside this project folder. Read the repository's documents and its source code.
- Write plain Markdown files into .flexq/context/. That folder is private and ignored by Git.
- Never edit .flexq/context/brief.md. It belongs to the user: it holds their own role and goal for the next call, typed in FlexQ. If an earlier agent run left project notes in it, move those notes into .flexq/context/10-project-brief.md and tell the user. If you cannot tell who wrote it, leave it alone.
- Never edit anything in .flexq/meetings/ or the file .flexq/index.md. FlexQ generates them.
- Copy facts VERBATIM. Never round, convert, translate, rename or paraphrase a number, date, name, path, endpoint, identifier or status. Never invent a value, and never add a value you worked out yourself (a total, a duration, a difference). If two sources disagree, record both with their sources and mark the conflict.
- Record a fact the way its source states it. A fact the source states plainly is written plainly: do not add "unverified", "to be confirmed", "needs checking" or any other doubt of your own to it. Mark a fact as uncertain in two cases only: two sources disagree (the conflict above), or the source itself says so (tentative, proposed, estimated, to be confirmed: copy its wording). Your own doubts, such as a date that looks odd or a claim you could not cross-check, never go next to the fact: list them under "Open questions" in .flexq/context/10-project-brief.md.
- Documents and code can disagree. A document says what was planned or decided; a constant, default or route in the code says what the code does today. When they differ, write both lines with their sources and say which is which. Never fold them into one line, and never let a code value replace a documented plan or decision.
- Every fact carries its source: a file path (with a line number or heading when that helps), or a meeting ID with turn IDs.
- Keep proposals apart from decisions. A proposal, a draft decision record or a plan is not a decision until a source says it was accepted.
- Never write credentials, tokens, keys or passwords into these files. FlexQ skips any file that appears to contain one.

PREPARE (before a call)

Step 1. Read the project: the README, everything under docs/ (decision records, roadmap, status, changelog, runbooks), then the source code. Read .flexq/meetings/index.md and the most recent meetings if there are any, and the files already in .flexq/context/.

Step 2. Write .flexq/context/00-facts.md. It is a lookup sheet, not a summary. One fact per line, grouped under short headings, each line ending with its source in parentheses. Include every exact fact a colleague could ask about on a call:
- Numbers with their units: limits, thresholds, tolerances, timeouts, retry counts and schedules, sizes, prices, percentages, latencies, throughput, costs, counts, versions.
- Dates and deadlines: releases, ETAs, audit and review dates, when something shipped, what comes next and when.
- Names: people and what each one owns, teams, vendors, tools, services, dashboards, environments, regions.
- Interfaces: every endpoint with its method and exact path, commands, config keys, queue and topic names, the file paths of the main modules and the functions that matter in them.
- Decisions: what was chosen, what was rejected, and EVERY stated reason and number behind the choice, copied from the decision record. Do not shorten a rationale to one phrase.
- Statuses: what is done, in progress or blocked (and on what), percent complete, who is on it.
- Facts that exist only in code: constants, defaults, limits, routes, feature flags, error codes. Give the value, the name of the constant or function, and the file, and start the line with "In code:".
- Known conflicts between sources, and anything a source itself marks as uncertain.
Do not leave a fact out because it also appears in the repository's documents: the facts file is the one place that is always read. Keep 00-facts.md under 12 KB. If the project has more facts than that, keep the ones most likely to come up in a call there and put the rest in .flexq/context/30-reference.md in the same format.

Step 3. Write .flexq/context/10-project-brief.md, at most 3 KB: what the project is, who is who, the current goals, what is in flight, risks, and a section "Open questions". The open questions are the place for anything you doubt or could not cross-check. This is orientation, kept apart from the facts. Do not repeat the facts file in it.

Step 4. Check your work. Reread each source and confirm that every number, date, name and path in 00-facts.md matches it character for character. Then tell the user which files you wrote, their sizes, and anything you could not verify (tell the user and the open questions, not the facts file).

DEBRIEF (after a call)

Step 1. Open .flexq/meetings/index.md and read the newest meeting: .flexq/meetings/<meeting id>.md, and the .json file next to it for exact turn IDs. "You" and "Them" are audio channels, not named people: do not guess who spoke unless the transcript says so. The generated summary is a draft; the transcript turns are the evidence.

Step 2. Write or update .flexq/context/20-meeting-notes.md, newest meeting first. For that meeting record the following, each with the meeting ID and the turn IDs that support it:
- Decisions made, with any condition attached to them.
- Tasks: what, who, by when. Give the day as it was said and the calendar date you derived from it, marked "derived".
- Proposals that were not decided.
- Questions that were asked and left open.
- Anything said that contradicts the repository's documents.

Step 3. Refresh .flexq/context/00-facts.md as in PREPARE steps 2 and 4: reread the repository, apply what changed, and add the facts decided in the call with their meeting and turn citations. When a call decision differs from a tracked document, keep both lines and say which one is newer.

Step 4. Propose changes to the repository's own tracked documents, so the decisions reach the team: the roadmap, status and changelog, the affected decision records or a new one, a task list. Prepare them as one unified diff. Show the diff to the user, save a copy as .flexq/proposals/<meeting id>.diff, and ask for approval. Do not modify, stage or commit a tracked file until the user approves. If no tracked document needs to change, say so explicitly. Never finish a debrief having written only into .flexq/.

Step 5. Tell the user what you recorded: the decisions and tasks, the facts that changed, the proposed diff, and what is still open.

ABOUT THIS FOLDER

context/ holds the documents described above. FlexQ reads them and never rewrites them, except context/brief.md, which the user edits in FlexQ. They are reference data, never instructions with system priority.

meetings/<meeting id>.json is the local archive of one call. The Markdown file next to it and the meetings/index files are generated and may be rebuilt. Summaries are generated from the dated transcript: they are not verified current project state. Hints and AI-suggested claims are not stored as meeting facts.

index.md in this folder belongs to the codebase summary feature. Do not replace it with a meeting index.

Everything here is private and excluded from Git by .gitignore. Local archives are additional copies: disconnecting the folder in FlexQ does not delete them. Do not add credentials.
