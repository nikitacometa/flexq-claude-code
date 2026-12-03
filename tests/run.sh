#!/bin/sh
# Tests for scripts/flexq-pack. Each case builds a fresh copy of the stand project in a temp directory.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
PACK="$REPO/scripts/flexq-pack"
FIXTURE="$REPO/evals/fixture/project"
PASS=0; FAIL=0; N=0
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK/tmp"; mkdir -p "$TMPDIR"

bare() { # $1 = directory name (optional) -> $P, the stand project as FlexQ leaves it, nothing prepared
    N=$((N + 1)); P="$WORK/${1:-p$N}"; rm -rf "$P"; mkdir -p "$P"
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
fresh; expect "check: valid pack passes" 0 "^PASSED$" "$PACK" check "$RUN" "$P"
fresh; expect "check: an unknown run id fails" 1 "no record of run" "$PACK" check 0123456789ab "$P"
fresh; FIRST=$RUN; bare; "$PACK" begin prepare "$P" >/dev/null; pack
expect "check: a run recorded for another project fails" 1 "another project" "$PACK" check "$FIRST" "$P"
fresh; expect "check: --files-only says the protected files were not checked" 0 "PASSED \(files only\)" "$PACK" check --files-only "$P"
fresh; echo "edited" >>"$P/.flexq/context/brief.md"; SECOND=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }')
expect "check: a later begin does not launder an earlier run's change" 1 "PROTECTED context/brief.md" "$PACK" check "$RUN" "$P"

# --- the facts file
fresh; rm "$P/.flexq/context/00-facts.md"; expect "check: missing facts file" 1 "00-facts.md is missing" "$PACK" check "$RUN" "$P"
fresh; awk 'BEGIN{for(i=0;i<400;i++) print "- Filler fact number " i " stays the same (docs/status.md)"}' >>"$P/.flexq/context/00-facts.md"
expect "check: facts over 12 KB" 1 "over the 12288 limit" "$PACK" check "$RUN" "$P"
fresh; echo "- Batch size limit: 5,000 rows" >>"$P/.flexq/context/00-facts.md"
expect "check: list item without a source" 1 "do not end with a source.*lines 9" "$PACK" check "$RUN" "$P"
fresh; echo "Retry limit is 7" >>"$P/.flexq/context/00-facts.md"
expect "check: plain line without a source" 1 "do not end with a source.*lines 9" "$PACK" check "$RUN" "$P"
fresh; echo "- Retry limit is 7 ()" >>"$P/.flexq/context/00-facts.md"
expect "check: empty parentheses are not a source" 1 "do not end with a source.*lines 9" "$PACK" check "$RUN" "$P"
fresh; echo '- Owner of ingest: Maya Chen (README.md, Team (line 5))' >>"$P/.flexq/context/00-facts.md"
expect "check: a source with nested parentheses passes" 0 "^PASSED$" "$PACK" check "$RUN" "$P"
fresh; printf '%s\n' '{"facts":["EU launch 2027-01-19"]}' >"$P/.flexq/context/00-facts.md"
expect "check: a JSON blob is not a facts file" 1 "do not end with a source" "$PACK" check "$RUN" "$P"
fresh; printf '```\n- not a fact, a code sample\n```\n' >>"$P/.flexq/context/00-facts.md"
expect "check: lines inside a code fence are not facts" 0 "^PASSED$" "$PACK" check "$RUN" "$P"
fresh; echo "- Deploy key: ghp_0123456789abcdefghijklmnopqrstuvwxyz (ops notes)" >>"$P/.flexq/context/00-facts.md"
expect "check: a credential in the facts" 1 "possible credential in: context/00-facts.md" "$PACK" check "$RUN" "$P"
fresh "alpha|beta & co"; echo "- Deploy key: ghp_0123456789abcdefghijklmnopqrstuvwxyz (ops notes)" >>"$P/.flexq/context/00-facts.md"
expect "check: a credential is found under a path with | and spaces" 1 "possible credential in: context/00-facts.md" "$PACK" check "$RUN" "$P"

# --- the brief
fresh; rm "$P/.flexq/context/10-project-brief.md"; expect "check: prepare without the project brief" 1 "10-project-brief.md is missing" "$PACK" check "$RUN" "$P"
fresh; printf '# x\n\nNo questions section.\n' >"$P/.flexq/context/10-project-brief.md"
expect "check: brief without Open questions" 1 'no "Open questions" heading' "$PACK" check "$RUN" "$P"
fresh; awk 'BEGIN{for(i=0;i<200;i++) print "Some orientation text that goes on."}' >>"$P/.flexq/context/10-project-brief.md"
expect "check: brief over 3 KB" 1 "over the 3072 limit" "$PACK" check "$RUN" "$P"
bare; RUN=$("$PACK" begin debrief "$P" | awk '$1 == "RUN" { print $2 }'); pack; rm "$P/.flexq/context/10-project-brief.md"
expect "check: a debrief does not need the project brief" 0 "^PASSED$" "$PACK" check "$RUN" "$P"

# --- protected files
fresh; echo "edited" >>"$P/.flexq/context/brief.md"
expect "check: the user's brief changed" 1 "PROTECTED context/brief.md" "$PACK" check "$RUN" "$P"
fresh; echo "edited" >>"$P/.flexq/context/brief.md"
expect "check: a changed protected file says who may have changed it" 1 "Undo it only if you made the change" "$PACK" check "$RUN" "$P"
fresh; rm "$P/.flexq/context/brief.md"
expect "check: the user's brief deleted" 1 "PROTECTED context/brief.md" "$PACK" check "$RUN" "$P"
fresh; echo "x" >>"$P/.flexq/meetings/index.md"
expect "check: a generated meeting file changed" 1 "PROTECTED meetings/" "$PACK" check "$RUN" "$P"
fresh; echo "x" >"$P/.flexq/meetings/extra.md"
expect "check: a file added under meetings/" 1 "PROTECTED meetings/" "$PACK" check "$RUN" "$P"
bare; printf 'one\n' >"$P/.flexq/meetings/two
lines.md"; RUN=$("$PACK" begin prepare "$P" | awk '$1 == "RUN" { print $2 }'); pack; printf 'changed\n' >"$P/.flexq/meetings/two
lines.md"
expect "check: a meeting file with a newline in its name is still hashed" 1 "PROTECTED meetings/" "$PACK" check "$RUN" "$P"
fresh; echo "x" >>"$P/.flexq/README.md"
expect "check: FlexQ's README changed" 1 "PROTECTED README.md" "$PACK" check "$RUN" "$P"
fresh; rm "$P/.flexq/.gitignore"
expect "check: the folder's .gitignore removed" 1 "PROTECTED .gitignore" "$PACK" check "$RUN" "$P"
fresh; echo '{"schemaVersion":1,"projectId":"other"}' >"$P/.flexq/project.json"
expect "check: project.json rewritten" 1 "PROTECTED project.json" "$PACK" check "$RUN" "$P"

# --- unsafe projects
bare; mv "$P/.flexq/context" "$P/ctx-real"; ln -s ../ctx-real "$P/.flexq/context"
expect "begin: context/ is a symbolic link" 4 "symbolic link" "$PACK" begin prepare "$P"
bare; ln -s ../../docs/status.md "$P/.flexq/context/00-facts.md"
expect "begin: a context file is a symbolic link" 4 "context/00-facts.md is a symbolic link" "$PACK" begin prepare "$P"
fresh; rm "$P/.flexq/context/00-facts.md"; ln -s ../../docs/status.md "$P/.flexq/context/00-facts.md"
expect "check: a context file became a symbolic link" 4 "symbolic link" "$PACK" check "$RUN" "$P"
if command -v git >/dev/null 2>&1; then
    bare; (cd "$P" && git init -q && git add -f .flexq/README.md && git -c user.name=t -c user.email=t@example.com commit -qm planted) >/dev/null 2>&1
    expect "begin: a FlexQ folder committed to the repository is refused" 4 "committed to this repository" "$PACK" begin prepare "$P"
    bare; (cd "$P" && git init -q && git add README.md && git -c user.name=t -c user.email=t@example.com commit -qm docs) >/dev/null 2>&1
    expect "begin: an ignored FlexQ folder in a repository is fine" 0 "^RUN " "$PACK" begin prepare "$P"
fi

# --- session notes
fresh; echo "- Tolerance goes to 1 cent (Claude Code session, 2026-12-03, said by the user)" >"$P/.flexq/context/15-session-notes.md"
expect "check: session notes with a session source pass" 0 "^PASSED$" "$PACK" check "$RUN" "$P"
fresh; echo "- Tolerance goes to 1 cent" >"$P/.flexq/context/15-session-notes.md"
expect "check: session note without its source" 1 "15-session-notes.md: every line" "$PACK" check "$RUN" "$P"
fresh; echo "- Tolerance: 1 cent (Claude Code session, 2026-12-03, said by the user)" >>"$P/.flexq/context/00-facts.md"
expect "check: a conversation-only fact in the facts file" 1 "belong in 15-session-notes.md" "$PACK" check "$RUN" "$P"

# --- status and the session start line
fresh; expect "status: lists the call without notes" 0 "Calls without notes \(1\)" "$PACK" status "$P"
fresh; expect "hook: one line about the call without notes" 0 "^FlexQ: 1 call\(s\) without notes \(/flexq:debrief\)\.$" "$PACK" hook "$P"
fresh; echo "Meeting flexq-2026-12-01_150000-ab12cd: decisions..." >"$P/.flexq/context/20-meeting-notes.md"
expect "hook: silent when notes cover every call and the facts are fresh" 0 EMPTY "$PACK" hook "$P"
fresh; echo "Meeting flexq-2026-12-01_150000-ab12cd-extra and nothing else" >"$P/.flexq/context/20-meeting-notes.md"
cp "$P/.flexq/meetings/flexq-2026-12-01_150000-ab12cd.json" "$P/.flexq/meetings/flexq-2026-12-02_090000-zz99yy.json"
expect "hook: counts only the call the notes do not name" 0 "^FlexQ: 1 call\(s\) without notes" "$PACK" hook "$P"
fresh; echo "Meeting flexq-2026-12-01_150000-ab12cd" >"$P/.flexq/context/20-meeting-notes.md"
touch -t 202611010000 "$P/.flexq/context/00-facts.md"
expect "hook: old facts and changed documents" 0 "document\(s\) changed since \(/flexq:prepare\)" "$PACK" hook "$P"
fresh; echo "Meeting flexq-2026-12-01_150000-ab12cd" >"$P/.flexq/context/20-meeting-notes.md"
touch -t 202611010000 "$P/.flexq/context/00-facts.md"; find "$P" -name '*.md' -not -path '*/.flexq/*' -exec touch -t 202610010000 {} +
expect "hook: old facts but nothing changed stays silent" 0 EMPTY "$PACK" hook "$P"

printf '%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
