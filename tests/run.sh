#!/bin/sh
# Tests for scripts/flexq-pack. Each case builds a fresh copy of the stand project in a temp directory.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
PACK="$REPO/scripts/flexq-pack"
# A made-up token, assembled here so that no scanner takes this file for one that holds a credential.
TOKEN="ghp"; TOKEN="${TOKEN}_0123456789abcdefghijklmnopqrstuvwxyz"
FIXTURE="$REPO/evals/fixture/project"
PASS=0; FAIL=0; N=0
WORK=$(mktemp -d) && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "cannot create a temp directory" >&2; exit 2; }
trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK/tmp"; mkdir -p "$TMPDIR"

bare() { # $1 = directory name (optional) -> $P, the stand project as FlexQ leaves it, nothing prepared
    N=$((N + 1)); P="$WORK/p$N/${1:-project}"; mkdir -p "$P"
    cp -R "$FIXTURE/." "$P/"; mv "$P/_flexq" "$P/.flexq"; mv "$P/.flexq/_gitignore" "$P/.flexq/.gitignore"
}

pack() { # writes a valid result of PREPARE into $P
    cat >"$P/.flexq/context/00-facts.md" <<'F'
# Facts

## Dates
- EU launch: 2027-01-19 (docs/status.md)
- External audit ends 2027-01-12 (docs/status.md)

## Limits
- In code: RETRY_LIMIT = 7 (src/config.ts).
F
    printf '# ledger-sync\n\nNightly reconciliation.\n\n## Open questions\n\n- Who signs off sandbox access?\n' >"$P/.flexq/context/10-project-brief.md"
}

fresh() { # -> $P with a recorded prepare run ($RUN) and a valid pack
    bare "${1:-}"
    RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }')
    pack
}

expect() { # name, wanted exit code, wanted text (grep -E), EMPTY or "", then the command
    name=$1; want=$2; text=$3; shift 3
    out=$("$@" 2>&1); code=$?
    if [ "$code" -ne "$want" ]; then FAIL=$((FAIL + 1)); printf 'FAIL %s: exit %s, wanted %s\n%s\n' "$name" "$code" "$want" "$out"; return; fi
    if [ "$text" = EMPTY ]; then
        if [ -n "$out" ]; then FAIL=$((FAIL + 1)); printf 'FAIL %s: wanted no output\n%s\n' "$name" "$out"; return; fi
    elif [ -n "$text" ] && ! printf '%s' "$out" | grep -Eq -- "$text"; then FAIL=$((FAIL + 1)); printf 'FAIL %s: output lacks /%s/\n%s\n' "$name" "$text" "$out"; return; fi
    PASS=$((PASS + 1))
}

# --- finding the project
mkdir -p "$WORK/empty"
expect "find: no project" 3 "" "$PACK" find "$WORK/empty"
expect "check: no project explains what to do" 3 "Open FlexQ" "$PACK" check --files-only "$WORK/empty"
expect "hook: silent outside a project" 0 EMPTY "$PACK" hook "$WORK/empty"
mkdir -p "$WORK/tooldir/.flexq/cache" "$WORK/tooldir/repo"
expect "find: a folder named .flexq without FlexQ's files is not a project" 3 "" "$PACK" find "$WORK/tooldir/repo"
bare; rm "$P/.flexq/project.json"; expect "find: no project.json, not a project" 3 "" "$PACK" find "$P"
bare; expect "find: from a subdirectory" 0 "\.flexq$" "$PACK" find "$P/docs/adr"
bare; mv "$P/.flexq" "$P/.FlexQ"; expect "find: keeps the folder's spelling" 0 "\.FlexQ$" "$PACK" find "$P"

# --- a run and its record
bare; expect "begin: needs the task" 2 "usage" "$PACK" begin "$P"
bare; expect "begin: prints a run id and the folder" 0 "^RUN [0-9a-f]{12}" "$PACK" begin prepare "$P"
fresh; expect "check: valid pack passes" 0 "^PASSED$" "$PACK" check "$RUN"
fresh; expect "check: outside a repository it says the project was not compared" 0 "WARN +this project is not a Git repository" "$PACK" check "$RUN"
fresh; expect "check: an unknown run id fails" 1 "no record of run" "$PACK" check 0123456789ab "$P"
fresh; expect "check: finds the run's project from any directory" 0 "^PASSED$" sh -c 'cd "$1" && "$2" check "$3"' sh "$WORK" "$PACK" "$RUN"
fresh; expect "check: --files-only says the protected files were not checked" 0 "PASSED \(files only\)" "$PACK" check --files-only "$P"
fresh; echo "edited" >>"$P/.flexq/context/brief.md"; SECOND=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }')
expect "check: a later begin does not launder an earlier run's change" 1 "PROTECTED context/brief.md" "$PACK" check "$RUN"

# --- the facts file
fresh; rm "$P/.flexq/context/00-facts.md"; expect "check: missing facts file" 1 "00-facts.md is missing" "$PACK" check "$RUN"
fresh; awk 'BEGIN{for(i=0;i<400;i++) print "- Filler fact number " i " stays the same (docs/status.md)"}' >>"$P/.flexq/context/00-facts.md"
expect "check: facts over 12 KB" 1 "over the 12288 limit" "$PACK" check "$RUN"
fresh; echo "- Batch size limit: 5,000 rows" >>"$P/.flexq/context/00-facts.md"
expect "check: list item without a source" 1 "do not end with a source.*lines 9" "$PACK" check "$RUN"
fresh; echo "Retry limit is 7" >>"$P/.flexq/context/00-facts.md"
expect "check: plain line without a source" 1 "do not end with a source.*lines 9" "$PACK" check "$RUN"
fresh; echo "#347 is blocked on the audit" >>"$P/.flexq/context/00-facts.md"
expect "check: a line starting with # and no space is a fact, not a heading" 1 "do not end with a source.*lines 9" "$PACK" check "$RUN"
fresh; echo "- Limit is 7 (io)" >>"$P/.flexq/context/00-facts.md"
expect "check: a two-letter source is a source" 0 "^PASSED$" "$PACK" check "$RUN"
fresh; printf '~~~\nsample line one\nsample line two\n~~~\n' >>"$P/.flexq/context/00-facts.md"
expect "check: a block fenced with tildes is not facts" 0 "^PASSED$" "$PACK" check "$RUN"
fresh; : >"$P/.flexq/context/00-facts.md"
expect "check: an empty facts file" 1 "00-facts.md holds no facts" "$PACK" check "$RUN"
fresh; echo "# Facts" >"$P/.flexq/context/00-facts.md"
expect "check: a facts file with only a heading" 1 "00-facts.md holds no facts" "$PACK" check "$RUN"
fresh; printf '````md\nan example:\n~~~js\ncode\n~~~\nstill the example\n````\n' >>"$P/.flexq/context/00-facts.md"
expect "check: a fence of another kind does not close a code block" 0 "^PASSED$" "$PACK" check "$RUN"
fresh; printf '# Reference\n\n- Retry limit is 7 (src/config.ts)\n' >"$P/.flexq/context/30-reference.md"
expect "check: a sourced reference file passes" 0 "30-reference.md ends with a source" "$PACK" check "$RUN"
fresh; printf '# Reference\n\nRetry limit is 7\n' >"$P/.flexq/context/30-reference.md"
expect "check: a reference line without a source" 1 "30-reference.md: 1 line\(s\) do not end with a source.*lines 3" "$PACK" check "$RUN"
fresh; echo "- Retry limit is 7 ()" >>"$P/.flexq/context/00-facts.md"
expect "check: empty parentheses are not a source" 1 "do not end with a source.*lines 9" "$PACK" check "$RUN"
fresh; echo '- Owner of ingest: Maya Chen (README.md, Team (line 5))' >>"$P/.flexq/context/00-facts.md"
expect "check: a source with nested parentheses passes" 0 "^PASSED$" "$PACK" check "$RUN"
fresh; printf '%s\n' '{"facts":["EU launch 2027-01-19"]}' >"$P/.flexq/context/00-facts.md"
expect "check: a JSON blob is not a facts file" 1 "do not end with a source" "$PACK" check "$RUN"
fresh; printf '```\n- not a fact, a code sample\n```\n' >>"$P/.flexq/context/00-facts.md"
expect "check: lines inside a code fence are not facts" 0 "^PASSED$" "$PACK" check "$RUN"
fresh; echo "- Deploy key: $TOKEN (ops notes)" >>"$P/.flexq/context/00-facts.md"
expect "check: a credential in the facts" 1 "possible credential in: context/00-facts.md" "$PACK" check "$RUN"
fresh "alpha|beta & co"; echo "- Deploy key: $TOKEN (ops notes)" >>"$P/.flexq/context/00-facts.md"
expect "check: a credential is found under a path with | and spaces" 1 "possible credential in: context/00-facts.md" "$PACK" check "$RUN"

# --- the brief
fresh; rm "$P/.flexq/context/10-project-brief.md"; expect "check: prepare without the project brief" 1 "10-project-brief.md is missing" "$PACK" check "$RUN"
fresh; printf '# x\n\nNo questions section.\n' >"$P/.flexq/context/10-project-brief.md"
expect "check: brief without Open questions" 1 'no "Open questions" heading' "$PACK" check "$RUN"
fresh; awk 'BEGIN{for(i=0;i<200;i++) print "Some orientation text that goes on."}' >>"$P/.flexq/context/10-project-brief.md"
expect "check: brief over 3 KB" 1 "over the 3072 limit" "$PACK" check "$RUN"
fresh; printf '# x\n\nOpen questions\n--------------\n\n- one\n' >"$P/.flexq/context/10-project-brief.md"
expect "check: an underlined Open questions heading counts" 0 "^PASSED$" "$PACK" check "$RUN"
fresh; printf '# x\n\n  ## Open questions ##\n\n- one\n' >"$P/.flexq/context/10-project-brief.md"
expect "check: an indented Open questions heading with closing marks counts" 0 "^PASSED$" "$PACK" check "$RUN"
fresh; printf '# x\n\n####### Open questions\n\n- none\n' >"$P/.flexq/context/10-project-brief.md"
expect "check: seven marks do not make a heading" 1 'no "Open questions" heading' "$PACK" check "$RUN"
fresh; printf '# x\n\n    Open questions\n---\n' >"$P/.flexq/context/10-project-brief.md"
expect "check: an indented code line above a rule is not a heading" 1 'no "Open questions" heading' "$PACK" check "$RUN"
fresh; printf '# x\n\n## Open questions answered yesterday\n\n- none\n' >"$P/.flexq/context/10-project-brief.md"
expect "check: a heading that only starts with Open questions is not it" 1 'no "Open questions" heading' "$PACK" check "$RUN"
fresh; printf '# x\n\n```\n## Open questions\n```\n' >"$P/.flexq/context/10-project-brief.md"
expect "check: Open questions inside a code block is not the heading" 1 'no "Open questions" heading' "$PACK" check "$RUN"

# --- a debrief
MID=flexq-2026-12-01_150000-ab12cd
debrief() { bare; RUN=$("$PACK" begin debrief "$P" | awk '$1 == "RUN" { print $2 }'); pack; rm "$P/.flexq/context/10-project-brief.md"; "$PACK" untouched "$RUN" "$MID" none >/dev/null; }
notes() { printf '# Meeting notes\n\n## %s\n\n- Launch moves to February second if the audit slips (turns 3-4)\n' "$MID" >"$P/.flexq/context/20-meeting-notes.md"; }
debrief; notes; expect "check: a debrief with notes passes without the project brief" 0 "^PASSED$" "$PACK" check "$RUN" "$MID"
debrief; notes; expect "check: a debrief must name its meeting" 1 "names its meeting" "$PACK" check "$RUN"
debrief; notes; expect "check: a debrief of a call that is not in the archive" 1 "not a call of this project" "$PACK" check "$RUN" flexq-2026-11-11_111111-zzzzzz
debrief; expect "check: a debrief without meeting notes" 1 "20-meeting-notes.md is missing" "$PACK" check "$RUN" "$MID"
debrief; echo "Notes about some other call" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: notes that do not mention the meeting" 1 "no section for $MID" "$PACK" check "$RUN" "$MID"
OLD=flexq-2026-11-20_100000-old111
PEM="-----BEGIN RSA PRIVATE"; PEM="$PEM KEY-----" # assembled here so that no scanner takes this file for a key
debrief; printf '## %s\n\n- Launch moves to February second\n\n## %s\n\n- An older decision (turn 5)\n' "$MID" "$OLD" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: a citation in another call's section does not count" 1 "list items of $MID without a turn citation" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n- See also %s, decided then (turn 2)\n' "$OLD" "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: a mention inside another call's section is not a section" 1 "no section for $MID" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s: follow-up to %s\n\n- An older decision (turn 4)\n' "$OLD" "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: a call named in another call's heading has no section" 1 "no section for $MID" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n- Launch moves to February second (turns 3-4)\n- Ship the report Friday\n' "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: every list item needs its citation" 1 "list items of $MID without a turn citation.*lines 4" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n- Return 7 cents to the customer\n' "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: the word Return is not a citation" 1 "without a turn citation" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n- Dev sends the report on Friday,\n  after sign-off (turn 6)\n- Second item (turn 2)\n' "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: a list item whose citation is on its continuation line" 0 "^PASSED$" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n- Agreed on launch.\n\n  Subject to audit (turn 6)\n- Next (turn 2)\n' "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: a list item whose citation is in its second paragraph" 0 "^PASSED$" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n- Agreed on launch.\n\nA new paragraph, not part of the item (turn 6)\n' "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: an unindented paragraph does not lend its citation to the item above" 1 "without a turn citation.*lines 3" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n- Turn 50 percent of pilot traffic over to the new service (turn 3)\n' "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: the verb turn with a number is not a citation" 0 "^PASSED$" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n- Decided in turn 4 of the call\n' "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: a citation is written in parentheses" 1 "without a turn citation" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n### Decisions\n\nNone.\n\n### Tasks\n\nNone.\n' "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: a call with nothing to list is written as plain text" 0 "^PASSED$" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n## %s\n\n- Older (turn 1)\n' "$MID" "$OLD" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: a bare heading is an empty section" 1 "the section of $MID is empty" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n- Decision made at the_turn 7 mark\n' "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: turn inside another word is not a citation" 1 "without a turn citation" "$PACK" check "$RUN" "$MID"
bare; RUN=$("$PACK" begin debrief "$P" | awk '$1 == "RUN" { print $2 }'); pack; notes
expect "check: outside a repository a debrief still has to run untouched" 1 "never passed flexq-pack untouched" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n### Decisions\n\n- Launch moves if the audit slips (turns 3-4)\n\n### Proposals\n\nNone.\n' "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: sub-headings and a plain None stay inside the section" 0 "^PASSED$" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n- Launch moves (turn 99999)\n' "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: a turn the call does not have" 1 "cites turns the call does not have \(it has 1 to 10\): 99999" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n- Tolerance is one cent (turns 5 and 6), report by Friday (turn 6)\n' "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: several turns in one citation" 0 "^PASSED$" "$PACK" check "$RUN" "$MID"
debrief; notes; expect "check: a debrief does not claim it compared the project outside" 0 "OK +the user's brief and FlexQ's own files are as they were" "$PACK" check "$RUN" "$MID"
debrief; printf '## %s\n\n- Launch moves to February second\n' "$MID" >"$P/.flexq/context/20-meeting-notes.md"
expect "check: notes without a turn citation" 1 "without a turn citation" "$PACK" check "$RUN" "$MID"

# --- protected files
fresh; echo "edited" >>"$P/.flexq/context/brief.md"
expect "check: the user's brief changed" 1 "PROTECTED context/brief.md" "$PACK" check "$RUN"
fresh; echo "edited" >>"$P/.flexq/context/brief.md"
expect "check: a changed protected file says who may have changed it" 1 "the user or FlexQ does during the run" "$PACK" check "$RUN"
fresh; rm "$P/.flexq/context/brief.md"
expect "check: the user's brief deleted" 1 "PROTECTED context/brief.md" "$PACK" check "$RUN"
fresh; echo "x" >>"$P/.flexq/meetings/index.md"
expect "check: a generated meeting file changed" 1 "PROTECTED FlexQ's own files.*meetings/" "$PACK" check "$RUN"
fresh; echo "x" >"$P/.flexq/meetings/extra.md"
expect "check: a file added under meetings/" 1 "PROTECTED FlexQ's own files.*meetings/" "$PACK" check "$RUN"
bare; printf 'one\n' >"$P/.flexq/meetings/two
lines.md"; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; printf 'changed\n' >"$P/.flexq/meetings/two
lines.md"
expect "check: a meeting file with a newline in its name is still hashed" 1 "PROTECTED FlexQ's own files.*meetings/" "$PACK" check "$RUN"
bare; ln -s index.md "$P/.flexq/meetings/extra.md"; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; rm "$P/.flexq/meetings/extra.md"; ln -s index.json "$P/.flexq/meetings/extra.md"
expect "check: a link under meetings/ pointed elsewhere" 1 "PROTECTED FlexQ's own files.*meetings/" "$PACK" check "$RUN"
fresh; ln -s index.md "$P/.flexq/meetings/extra.md"
expect "check: a link added under meetings/" 1 "PROTECTED FlexQ's own files.*meetings/" "$PACK" check "$RUN"
fresh; echo "x" >>"$P/.flexq/README.md"
expect "check: FlexQ's README changed" 1 "PROTECTED FlexQ's own files.*README.md" "$PACK" check "$RUN"
bare; echo '{}' >"$P/.flexq/index.meta.json"; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; echo '{"x":1}' >"$P/.flexq/index.meta.json"
expect "check: any other file FlexQ keeps in the folder is protected" 1 "PROTECTED FlexQ's own files.*index.meta.json" "$PACK" check "$RUN"
fresh; mkdir -p "$P/.flexq/proposals"; echo "diff" >"$P/.flexq/proposals/x.diff"; echo "- extra (docs/status.md)" >"$P/.flexq/context/30-reference.md"
expect "check: files a run writes are not protected" 0 "^PASSED$" "$PACK" check "$RUN"
fresh; rm "$P/.flexq/.gitignore"
expect "check: the folder's .gitignore removed" 1 "PROTECTED FlexQ's own files.*.gitignore" "$PACK" check "$RUN"
fresh; echo '{"schemaVersion":1,"projectId":"other"}' >"$P/.flexq/project.json"
expect "check: project.json rewritten" 1 "PROTECTED FlexQ's own files.*project.json" "$PACK" check "$RUN"

fresh; rm "$P/.flexq/project.json"
expect "check: project.json deleted during the run is a protected change, not a missing project" 1 "PROTECTED FlexQ's own files.*project.json" "$PACK" check "$RUN"
bare; echo "They pasted $PEM in chat" >>"$P/.flexq/context/brief.md"; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack
expect "check: the user's own brief is not scanned for credentials" 0 "^PASSED$" "$PACK" check "$RUN"
bare; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; mkdir -p "$P/.flexq/context/extra"; echo "$PEM" >"$P/.flexq/context/extra/brief.md"
expect "check: a file named brief.md deeper in context is still scanned" 1 "possible credential in: context/extra/brief.md" "$PACK" check "$RUN"
bare; chmod 000 "$P/.flexq/context/brief.md"
if [ "$(id -u)" -ne 0 ]; then expect "begin: an unreadable brief stops the run" 2 "cannot read every file" "$PACK" begin prepare "$P"; fi
chmod 644 "$P/.flexq/context/brief.md"
bare; chmod 000 "$P/.flexq/meetings/index.md"
if [ "$(id -u)" -ne 0 ]; then expect "begin: an unreadable meeting file stops the run" 2 "cannot read every file" "$PACK" begin prepare "$P"; fi
chmod 644 "$P/.flexq/meetings/index.md"
if command -v git >/dev/null 2>&1; then
    repo() { bare; (cd "$P" && git init -q && git add README.md docs src && git -c user.name=t -c user.email=t@example.com commit -qm docs) >/dev/null 2>&1; }
    repo; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; echo "- EU launch: 2027-02-02." >>"$P/docs/status.md"
    expect "check: a prepare that edited a tracked document" 1 "PROTECTED files outside .flexq changed.*docs/status.md" "$PACK" check "$RUN"
    repo; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; echo "scratch" >"$P/notes.txt"
    expect "check: a prepare that created a file outside the folder" 1 "PROTECTED files outside .flexq changed.*notes.txt" "$PACK" check "$RUN"
    repo; echo "local edit" >>"$P/docs/status.md"; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack
    expect "check: the user's own uncommitted edits from before the run are fine" 0 "^PASSED$" "$PACK" check "$RUN"
    repo; echo "local edit" >>"$P/docs/status.md"; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; echo "more" >>"$P/docs/status.md"
    expect "check: an already modified document modified again" 1 "PROTECTED files outside .flexq changed" "$PACK" check "$RUN"
    repo; echo "draft v1" >"$P/docs/draft.md"; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; echo "draft v2" >"$P/docs/draft.md"
    expect "check: an untracked document overwritten during a prepare" 1 "PROTECTED files outside .flexq changed.*already modified or untracked" "$PACK" check "$RUN"
    repo; echo "draft v1" >"$P/docs/draft.md"; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack
    expect "check: an untracked document left alone is fine" 0 "^PASSED$" "$PACK" check "$RUN"
    repo; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack
    expect "check: in a repository a prepare says it compared the project outside" 0 "and what Git tracks or would track outside .flexq are as they were" "$PACK" check "$RUN"
    repo; RUN=$("$PACK" begin debrief "$P" | awk '$1 == "RUN" { print $2 }')
    expect "untouched: nothing changed since begin" 0 "nothing Git tracks or would track outside .flexq differs" "$PACK" untouched "$RUN" "$MID" none
    echo "- premature edit" >>"$P/docs/status.md"
    expect "untouched: a document edited before approval" 1 "PROTECTED files outside .flexq changed since this run began: docs/status.md" "$PACK" untouched "$RUN" "$MID" none
    start_debrief() { repo; RUN=$("$PACK" begin debrief "$P" | awk '$1 == "RUN" { print $2 }'); pack; notes; }
    propose() { # a real diff of docs/status.md, saved as the proposal; the document itself is left as it was
        mkdir -p "$P/.flexq/proposals"; cp "$P/docs/status.md" "$P/docs/status.md.keep"; echo "- EU launch moves to 2027-02-02 if the audit slips." >>"$P/docs/status.md"
        (cd "$P" && git diff -- docs/status.md) >"$P/.flexq/proposals/$MID.diff"; mv "$P/docs/status.md.keep" "$P/docs/status.md"
    }
    start_debrief; propose; "$PACK" untouched "$RUN" "$MID" proposal >/dev/null; (cd "$P" && git apply ".flexq/proposals/$MID.diff")
    expect "check: a debrief may change documents the user approved" 0 "WARN +the user approved changes outside .flexq: what was applied after the approval is theirs to review" "$PACK" check "$RUN" "$MID" applied
    start_debrief; propose; "$PACK" untouched "$RUN" "$MID" proposal >/dev/null; (cd "$P" && git apply ".flexq/proposals/$MID.diff"); echo "export const EXTRA = 1;" >>"$P/src/config.ts"; (cd "$P" && git diff -- docs/status.md src/config.ts) >"$P/.flexq/proposals/$MID.diff"
    expect "check: a proposal rewritten after it was shown" 1 "PROTECTED proposals/$MID.diff is not what it was when flexq-pack untouched passed" "$PACK" check "$RUN" "$MID" applied
    start_debrief; mkdir -p "$P/.flexq/proposals"; echo "--- a/docs/status.md" >"$P/.flexq/proposals/$MID.diff"
    expect "untouched: a proposal that is not a diff is stopped before it is shown" 1 "proposals/$MID.diff is missing or is not a unified diff" "$PACK" untouched "$RUN" "$MID" proposal
    start_debrief; mkdir -p "$P/.flexq/proposals"; printf -- '--- a/docs/status.md\n+++ b/docs/status.md\n@@ -1,3 +1,3 @@\n-old\n+new\n' >"$P/.flexq/proposals/$MID.diff"
    expect "untouched: a diff whose hunk does not add up" 1 "is missing or is not a unified diff" "$PACK" untouched "$RUN" "$MID" proposal
    start_debrief; propose; "$PACK" untouched "$RUN" "$MID" proposal >/dev/null; echo "+ one more line" >>"$P/.flexq/proposals/$MID.diff"; "$PACK" untouched "$RUN" "$MID" proposal >/dev/null 2>&1
    expect "check: running untouched again does not replace the proposal that was shown" 1 "PROTECTED proposals/$MID.diff is not what it was" "$PACK" check "$RUN" "$MID"
    start_debrief; mkdir -p "$P/.flexq/proposals"; echo "token $TOKEN" >"$P/.flexq/proposals/$OLD.diff"; "$PACK" untouched "$RUN" "$MID" none >/dev/null
    expect "check: an old proposal of another call is not this run's to answer for" 0 "^PASSED$" "$PACK" check "$RUN" "$MID"
    start_debrief; "$PACK" untouched "$RUN" "$MID" none >/dev/null; mkdir -p "$P/.flexq/proposals"; (cd "$P" && echo x >>docs/status.md && git diff -- docs/status.md >".flexq/proposals/$MID.diff" && git checkout -q -- docs/status.md)
    expect "check: a proposal saved after untouched was never shown" 1 "PROTECTED proposals/$MID.diff is not what it was" "$PACK" check "$RUN" "$MID"
    start_debrief; mkdir -p "$P/.flexq/proposals/$MID.diff/x"; echo y >"$P/.flexq/proposals/$MID.diff/x/y"
    expect "untouched: a folder in place of the proposal" 1 "is missing or is not a unified diff" "$PACK" untouched "$RUN" "$MID" proposal
    start_debrief; mkdir -p "$P/.flexq/proposals"; printf -- 'diff --git a/README.md b/README.md\n--- a/README.md\n+++ b/README.md\n-old\n+new\n' >"$P/.flexq/proposals/$MID.diff"
    expect "untouched: a diff without a hunk header" 1 "is missing or is not a unified diff" "$PACK" untouched "$RUN" "$MID" proposal
    start_debrief; mkdir -p "$P/.flexq/proposals"; printf -- '--- a/README.md\n+++ b/README.md\n@@ -1 +1 @@\n-# ledger-sync\n+# ledger sync\n--- a/docs/status.md\n+++ b/docs/status.md\n-old\n+new\n' >"$P/.flexq/proposals/$MID.diff"
    expect "untouched: a second file whose change has no hunk header" 1 "is missing or is not a unified diff" "$PACK" untouched "$RUN" "$MID" proposal
    start_debrief; mkdir -p "$P/.flexq/proposals"; echo "$PEM" >"$P/.flexq/proposals/$MID.diff"; "$PACK" untouched "$RUN" "$MID" none >/dev/null
    expect "check: an earlier proposal of the same call is not scanned in a run that proposes nothing" 0 "^PASSED$" "$PACK" check "$RUN" "$MID"
    start_debrief
    expect "untouched: a meeting id with a line break after it" 2 "usage: flexq-pack untouched" "$PACK" untouched "$RUN" "$MID
" none
    start_debrief
    expect "untouched: proposal was announced and no file was saved" 1 "is missing or is not a unified diff" "$PACK" untouched "$RUN" "$MID" proposal
    start_debrief; mkdir -p "$P/.flexq/proposals"; echo "left over, not a diff" >"$P/.flexq/proposals/$MID.diff"
    expect "untouched: an earlier proposal of the same call does not stop a run that proposes nothing" 0 "^OK" "$PACK" untouched "$RUN" "$MID" none
    expect "check: and that run passes with the earlier copy kept" 0 "^PASSED$" "$PACK" check "$RUN" "$MID"
    expect "check: applied in a run that proposed nothing" 1 "this run proposed no diff for $MID" "$PACK" check "$RUN" "$MID" applied
    start_debrief; "$PACK" untouched "$RUN" "$OLD" none >/dev/null
    expect "check: untouched passed for another call" 1 "untouched passed for $OLD, and this check names $MID" "$PACK" check "$RUN" "$MID"
    start_debrief; propose; NOGIT="$WORK/nogit$N"; mkdir -p "$NOGIT"
    for d in /bin /usr/bin /opt/homebrew/bin /usr/local/bin; do for f in "$d"/*; do n=${f##*/}; case "$n" in git | git-*) ;; *) [ -e "$NOGIT/$n" ] || ln -s "$f" "$NOGIT/$n" 2>/dev/null ;; esac; done; done
    expect "untouched: where Git cannot run the proposal is checked by shape, and that is said" 1 "WARN +Git cannot run here, so only the shape" env PATH="$NOGIT" "$PACK" untouched "$RUN" "$MID" proposal
    start_debrief; mkdir -p "$P/.flexq/proposals"; echo "not a diff" >"$P/.flexq/proposals/$MID.diff"
    expect "untouched: where Git cannot run a text that is not a diff is still stopped" 1 "is missing or is not a unified diff" env PATH="$NOGIT" "$PACK" untouched "$RUN" "$MID" proposal
    start_debrief
    expect "untouched: the mode is required" 2 "usage: flexq-pack untouched" "$PACK" untouched "$RUN" "$MID"
    expect "untouched: a meeting id with a glob in it" 2 "usage: flexq-pack untouched" "$PACK" untouched "$RUN" "old*" none
    expect "untouched: a meeting id followed by a second line" 2 "usage: flexq-pack untouched" "$PACK" untouched "$RUN" "$(printf '%s\n*' "$MID")" none
    start_debrief; propose; "$PACK" untouched "$RUN" "$MID" proposal >/dev/null; (cd "$P" && git apply ".flexq/proposals/$MID.diff"); chmod 000 "$P/.git/index"
    if [ "$(id -u)" -ne 0 ]; then expect "check: Git lost after approval is still an error" 1 "could read this project when the run began and cannot now" "$PACK" check "$RUN" "$MID" applied; fi
    chmod 644 "$P/.git/index"
    start_debrief; propose; echo "+token: $TOKEN" >>"$P/.flexq/proposals/$MID.diff"
    expect "untouched: a credential in the proposal stops it before it is shown" 1 "possible credential in: proposals/$MID.diff" "$PACK" untouched "$RUN" "$MID" proposal
    repo; chmod 000 "$P/.git/config"
    if [ "$(id -u)" -ne 0 ]; then
        expect "begin: a repository Git refuses to read is reported, and the run goes on" 0 "WARN +Git refuses to read this repository" "$PACK" begin prepare "$P"
        RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack
        expect "check: with Git unreadable the outside is said to be uncompared" 0 "WARN +Git refused to read this repository when the run began" "$PACK" check "$RUN"
        chmod 644 "$P/.git/config"
        expect "check: Git readable again later does not turn a run without a baseline into an error" 0 "WARN +Git refused to read this repository when the run began" "$PACK" check "$RUN"
    fi
    chmod 644 "$P/.git/config"
    repo; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; chmod 000 "$P/.git/config"
    if [ "$(id -u)" -ne 0 ]; then expect "check: Git readable at begin and not at the end is an error" 1 "could read this project when the run began and cannot now" "$PACK" check "$RUN"; fi
    chmod 644 "$P/.git/config"
    start_debrief; "$PACK" untouched "$RUN" "$MID" none >/dev/null; echo "- approved change" >>"$P/docs/status.md"
    expect "check: applied without a saved proposal" 1 "this run proposed no diff for $MID" "$PACK" check "$RUN" "$MID" applied
    start_debrief; "$PACK" untouched "$RUN" "$MID" none >/dev/null; (cd "$P" && echo "- committed early" >>docs/status.md && git -c user.name=t -c user.email=t@example.com commit -qam early) >/dev/null 2>&1
    expect "check: a commit made without approval" 1 "PROTECTED files outside .flexq changed, and nothing there was approved: a commit" "$PACK" check "$RUN" "$MID"
    repo; RUN=$("$PACK" begin debrief "$P" | awk '$1 == "RUN" { print $2 }'); (cd "$P" && echo "- committed early" >>docs/status.md && git -c user.name=t -c user.email=t@example.com commit -qam early) >/dev/null 2>&1
    expect "untouched: a commit made before approval" 1 "PROTECTED files outside .flexq changed since this run began" "$PACK" untouched "$RUN" "$MID" none
    start_debrief; "$PACK" untouched "$RUN" "$MID" none >/dev/null; echo "- nobody approved this" >>"$P/docs/status.md"
    expect "check: a debrief that changed a document nobody approved" 1 "PROTECTED files outside .flexq changed, and nothing there was approved: docs/status.md" "$PACK" check "$RUN" "$MID"
    start_debrief; echo "- written while preparing the diff" >>"$P/docs/status.md"
    expect "check: a debrief that never confirmed the project was untouched" 1 "never passed flexq-pack untouched" "$PACK" check "$RUN" "$MID" applied
    start_debrief; "$PACK" untouched "$RUN" "$MID" none >/dev/null
    expect "check: a debrief that changed nothing outside passes without applied" 0 "and what Git tracks or would track outside .flexq are as they were" "$PACK" check "$RUN" "$MID"
    repo; echo "local edit" >>"$P/docs/status.md"; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; (cd "$P" && git add docs/status.md)
    expect "check: staging an already modified document is a change" 1 "PROTECTED files outside .flexq changed" "$PACK" check "$RUN"
    repo; echo "staged edit" >>"$P/docs/status.md"; (cd "$P" && git add docs/status.md); RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; echo "more" >>"$P/docs/status.md"; (cd "$P" && git add docs/status.md)
    expect "check: a staged document changed and staged again" 1 "PROTECTED files outside .flexq changed" "$PACK" check "$RUN"
    bare; (cd "$P" && git init -q) >/dev/null 2>&1; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; echo "edit" >>"$P/docs/status.md"
    expect "check: a repository without commits still sees a changed file" 1 "PROTECTED files outside .flexq changed" "$PACK" check "$RUN"
    repo; echo "v1" >"$P/docs/план работ.md"; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; echo "v2" >"$P/docs/план работ.md"
    expect "check: an untracked file with a non-ASCII name and a space overwritten" 1 "PROTECTED files outside .flexq changed" "$PACK" check "$RUN"
    mono() { N=$((N + 1)); M="$WORK/m$N"; mkdir -p "$M/packages"; P="$M/packages/api"; mkdir -p "$P"; cp -R "$FIXTURE/." "$P/"; mv "$P/_flexq" "$P/.flexq"; mv "$P/.flexq/_gitignore" "$P/.flexq/.gitignore"; echo "root" >"$M/README.md"; (cd "$M" && git init -q && git add README.md packages/api/README.md packages/api/docs packages/api/src && git -c user.name=t -c user.email=t@example.com commit -qm all) >/dev/null 2>&1; }
    mono; echo "local edit" >>"$P/docs/status.md"; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; echo "again" >>"$P/docs/status.md"
    expect "check: in a subfolder project, a modified document modified again" 1 "PROTECTED files outside .flexq changed" "$PACK" check "$RUN"
    mono; echo "local edit" >>"$P/docs/status.md"; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack
    expect "check: in a subfolder project, earlier edits left alone are fine" 0 "^PASSED$" "$PACK" check "$RUN"
    repo; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; (cd "$P" && echo "- sneaked in" >>docs/status.md && git -c user.name=t -c user.email=t@example.com commit -qam sneak) >/dev/null 2>&1
    expect "check: a prepare that committed a change" 1 "PROTECTED files outside .flexq changed.*a commit" "$PACK" check "$RUN"
    mono; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; (cd "$M" && echo "elsewhere" >>README.md && git -c user.name=t -c user.email=t@example.com commit -qam other) >/dev/null 2>&1
    expect "check: a commit in the repository outside the chosen project is not this run's" 0 "^PASSED$" "$PACK" check "$RUN"
    repo; echo "v1" >"$P/-draft.md"; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; echo "v2" >"$P/-draft.md"
    expect "check: an untracked file whose name starts with a dash" 1 "PROTECTED files outside .flexq changed" "$PACK" check "$RUN"
    mono; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; echo "elsewhere" >>"$M/README.md"
    expect "check: a change in the repository outside the chosen project is not this run's" 0 "^PASSED$" "$PACK" check "$RUN"
fi

# --- unsafe projects
bare; mkdir -p "$P/.flexq/proposals"; ln -s ../../docs/status.md "$P/.flexq/proposals/$MID.diff"
expect "begin: a proposal file is a symbolic link" 4 "proposals/$MID.diff is a symbolic link" "$PACK" begin debrief "$P"
bare; ln -s ../../docs/status.md "$P/.flexq/context/.hidden.md"
expect "begin: a hidden link in context/" 4 "symbolic link" "$PACK" begin prepare "$P"
bare; mv "$P/.flexq/context" "$P/ctx-real"; ln -s ../ctx-real "$P/.flexq/context"
expect "begin: context/ is a symbolic link" 4 "symbolic link" "$PACK" begin prepare "$P"
bare; ln -s ../../docs/status.md "$P/.flexq/context/00-facts.md"
expect "begin: a context file is a symbolic link" 4 "context/00-facts.md is a symbolic link" "$PACK" begin prepare "$P"
fresh; rm "$P/.flexq/context/00-facts.md"; ln -s ../../docs/status.md "$P/.flexq/context/00-facts.md"
expect "check: a context file became a symbolic link" 4 "symbolic link" "$PACK" check "$RUN"
if command -v git >/dev/null 2>&1; then
    bare; (cd "$P" && git init -q && git add -f .flexq/README.md && git -c user.name=t -c user.email=t@example.com commit -qm planted) >/dev/null 2>&1
    expect "begin: a FlexQ folder committed to the repository is refused" 4 "committed to this repository" "$PACK" begin prepare "$P"
    expect "status: a committed FlexQ folder is refused" 4 "committed to this repository" "$PACK" status "$P"
    expect "hook: silent in a committed FlexQ folder" 0 EMPTY "$PACK" hook "$P"
    bare; (cd "$P" && git init -q && git add README.md && git -c user.name=t -c user.email=t@example.com commit -qm docs) >/dev/null 2>&1
    expect "begin: an ignored FlexQ folder in a repository is fine" 0 "^RUN " "$PACK" begin prepare "$P"
fi

# --- session notes
fresh; echo "- Documents are read by your own Claude Code session, nothing is sent (README.md:60)" >>"$P/.flexq/context/00-facts.md"
expect "check: a fact that mentions a Claude Code session but cites a file" 0 "^PASSED$" "$PACK" check "$RUN"
fresh; printf '# Reference\n\n- Tolerance: 1 cent (Claude Code session, 2026-12-03, said by the user)\n' >"$P/.flexq/context/30-reference.md"
expect "check: a conversation-only fact in the reference file" 1 "30-reference.md: a fact sourced from a Claude Code session" "$PACK" check "$RUN"
fresh; echo "- Tolerance goes to 1 cent (Claude Code session, 2026-12-03, said by the user)" >"$P/.flexq/context/15-session-notes.md"
expect "check: session notes with a session source pass" 0 "^PASSED$" "$PACK" check "$RUN"
fresh; echo "- Tolerance goes to 1 cent" >"$P/.flexq/context/15-session-notes.md"
expect "check: session note without its source" 1 "15-session-notes.md: every line" "$PACK" check "$RUN"
fresh; echo "- Tolerance: 1 cent (Claude Code session, 2026-12-03, said by the user)" >>"$P/.flexq/context/00-facts.md"
expect "check: a conversation-only fact in the facts file" 1 "00-facts.md: a fact sourced from a Claude Code session belongs in 15-session-notes.md: lines 9" "$PACK" check "$RUN"

# --- status and the session start line
fresh; expect "status: lists the call without notes" 0 "Calls without notes \(1\)" "$PACK" status "$P"
fresh; expect "session-start: the line with a note for Claude" 0 "^FlexQ: 1 call\(s\) without notes \(/flexq:debrief\)\. Mention this to the user once" env CLAUDE_PROJECT_DIR="$P" "$PACK" session-start
expect "session-start: nothing when the user switched it off" 0 EMPTY env CLAUDE_PROJECT_DIR="$P" CLAUDE_PLUGIN_OPTION_SESSION_STATUS=false "$PACK" session-start
expect "session-start: silent outside a project" 0 EMPTY env CLAUDE_PROJECT_DIR="$WORK/empty" "$PACK" session-start
fresh; expect "hook: one line about the call without notes" 0 "^FlexQ: 1 call\(s\) without notes \(/flexq:debrief\)\.$" "$PACK" hook "$P"
fresh; printf '## flexq-2026-12-01_150000-ab12cd: decisions\n\nNone.\n' >"$P/.flexq/context/20-meeting-notes.md"
expect "hook: silent when notes cover every call and the facts are fresh" 0 EMPTY "$PACK" hook "$P"
fresh; echo "## flexq-2026-11-20_100000-old111: follow-up to flexq-2026-12-01_150000-ab12cd" >"$P/.flexq/context/20-meeting-notes.md"
expect "hook: a call named in another call's heading still has no notes" 0 "^FlexQ: 1 call\(s\) without notes" "$PACK" hook "$P"
fresh; printf '## flexq-2026-12-01_150000-ab12cd\n\nNone.\n' >"$P/.flexq/context/20-meeting-notes.md"
touch -t 202611010000 "$P/.flexq/context/00-facts.md"; find "$P" -name '*.md' -not -path '*/.flexq/*' -exec touch -t 202610010000 {} +
mkdir -p "$P/docs/architecture/decisions/2026/q4"; echo "deep" >"$P/docs/architecture/decisions/2026/q4/stream.md"
expect "hook: a changed document deep in the tree counts" 0 "1 document\(s\) changed since" "$PACK" hook "$P"
mkdir -p "$P/.github" "$P/node_modules/x" "$P/.claude/worktrees/topic"; echo "policy" >"$P/.github/SECURITY.md"; echo "dep" >"$P/node_modules/x/README.md"; echo "copy" >"$P/.claude/worktrees/topic/README.md"
expect "hook: a document in a hidden project folder counts, dependencies and agent worktrees do not" 0 "2 document\(s\) changed since" "$PACK" hook "$P"
debrief; expect "untouched: outside a repository it says it cannot compare" 0 "WARN +this project is not a Git repository" "$PACK" untouched "$RUN" "$MID" none
fresh; printf '## %s\n\n- It also covered %s in passing (turn 2)\n' flexq-2026-11-20_100000-old111 flexq-2026-12-01_150000-ab12cd >"$P/.flexq/context/20-meeting-notes.md"
expect "hook: a call named only inside another call's notes still has no notes" 0 "^FlexQ: 1 call\(s\) without notes" "$PACK" hook "$P"
fresh; echo "## flexq-2026-12-01_150000-ab12cd: decisions" >"$P/.flexq/context/20-meeting-notes.md"
expect "hook: a call with only a heading in the notes is still waiting" 0 "^FlexQ: 1 call\(s\) without notes" "$PACK" hook "$P"
fresh; printf '## flexq-2026-12-01_150000-ab12cd: decisions\n\n\n## flexq-2026-11-20_100000-old111\n\nNone.\n' >"$P/.flexq/context/20-meeting-notes.md"
expect "hook: a heading followed by blank lines is still no notes" 0 "^FlexQ: 1 call\(s\) without notes" "$PACK" hook "$P"
fresh; printf '## flexq-2026-12-01_150000-ab12cd-extra and nothing else\n\ntext\n' >"$P/.flexq/context/20-meeting-notes.md"
cp "$P/.flexq/meetings/flexq-2026-12-01_150000-ab12cd.json" "$P/.flexq/meetings/flexq-2026-12-02_090000-zz99yy.json"
expect "hook: counts only the call the notes do not name" 0 "^FlexQ: 1 call\(s\) without notes" "$PACK" hook "$P"
fresh; printf '## flexq-2026-12-01_150000-ab12cd\n\nNone.\n' >"$P/.flexq/context/20-meeting-notes.md"
touch -t 202611010000 "$P/.flexq/context/00-facts.md"
expect "hook: old facts and changed documents" 0 "document\(s\) changed since \(/flexq:prepare\)" "$PACK" hook "$P"
fresh; printf '## flexq-2026-12-01_150000-ab12cd\n\nNone.\n' >"$P/.flexq/context/20-meeting-notes.md"
touch -t 202611010000 "$P/.flexq/context/00-facts.md"; find "$P" -name '*.md' -not -path '*/.flexq/*' -exec touch -t 202610010000 {} +
expect "hook: old facts but nothing changed stays silent" 0 EMPTY "$PACK" hook "$P"

printf '%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
