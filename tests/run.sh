#!/bin/sh
# Tests for scripts/flexq-pack. Each case builds a fresh copy of the stand project in a temp directory.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
PACK="$REPO/scripts/flexq-pack"
FIXTURE="$REPO/evals/fixture/project"
PASS=0; FAIL=0
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK/tmp"; mkdir -p "$TMPDIR"

fresh() { # -> $P, a project with a valid pack and a recorded guard
    P="$WORK/p$((PASS + FAIL))"; rm -rf "$P"; mkdir -p "$P"
    cp -R "$FIXTURE/." "$P/"; mv "$P/_flexq" "$P/.flexq"; mv "$P/.flexq/_gitignore" "$P/.flexq/.gitignore"
    "$PACK" begin "$P" >/dev/null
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

expect() { # name, wanted exit code, wanted text (grep -E) or "", then the command
    name=$1; want=$2; text=$3; shift 3
    out=$("$@" 2>&1); code=$?
    if [ "$code" -ne "$want" ]; then FAIL=$((FAIL + 1)); printf 'FAIL %s: exit %s, wanted %s\n%s\n' "$name" "$code" "$want" "$out"; return; fi
    if [ "$text" = EMPTY ]; then
        if [ -n "$out" ]; then FAIL=$((FAIL + 1)); printf 'FAIL %s: wanted no output\n%s\n' "$name" "$out"; return; fi
    elif [ -n "$text" ] && ! printf '%s' "$out" | grep -Eq -- "$text"; then FAIL=$((FAIL + 1)); printf 'FAIL %s: output lacks /%s/\n%s\n' "$name" "$text" "$out"; return; fi
    PASS=$((PASS + 1))
}

mkdir -p "$WORK/empty"
expect "find: no project" 3 "" "$PACK" find "$WORK/empty"
expect "check: no project explains what to do" 3 "Open FlexQ" "$PACK" check "$WORK/empty"
expect "hook: silent outside a project" 0 EMPTY "$PACK" hook "$WORK/empty"

fresh; expect "find: from a subdirectory" 0 "\.flexq$" "$PACK" find "$P/docs/adr"
fresh; mv "$P/.flexq" "$P/.FlexQ"; expect "find: keeps the folder's spelling" 0 "\.FlexQ$" "$PACK" find "$P"
fresh; expect "check: valid pack passes" 0 "^PASSED$" "$PACK" check "$P"

fresh; rm "$P/.flexq/context/00-facts.md"; expect "check: missing facts file" 1 "00-facts.md is missing" "$PACK" check "$P"
fresh; awk 'BEGIN{for(i=0;i<400;i++) print "- Filler fact number " i " stays the same (docs/status.md)"}' >>"$P/.flexq/context/00-facts.md"
expect "check: facts over 12 KB" 1 "over the 12288 limit" "$PACK" check "$P"
fresh; echo "- Batch size limit: 5,000 rows" >>"$P/.flexq/context/00-facts.md"
expect "check: fact without a source" 1 "without a source.*lines 9" "$PACK" check "$P"
fresh; printf '```\n- not a fact, a code sample\n```\n' >>"$P/.flexq/context/00-facts.md"
expect "check: list items inside a code fence are not facts" 0 "^PASSED$" "$PACK" check "$P"

fresh; echo "edited by the agent" >>"$P/.flexq/context/brief.md"
expect "check: the user's brief was modified" 1 "brief.md changed" "$PACK" check "$P"
fresh; rm "$P/.flexq/context/brief.md"
expect "check: the user's brief was deleted" 1 "brief.md changed" "$PACK" check "$P"
fresh; echo "x" >>"$P/.flexq/meetings/index.md"
expect "check: a generated meeting file was modified" 1 "meetings/ changed" "$PACK" check "$P"
fresh; echo "x" >"$P/.flexq/meetings/extra.md"
expect "check: a file was added under meetings/" 1 "meetings/ changed" "$PACK" check "$P"
fresh; echo "x" >>"$P/.flexq/README.md"
expect "check: FlexQ's README was modified" 1 "README.md changed" "$PACK" check "$P"
fresh; rm -f "$TMPDIR"/flexq-pack-*.state
expect "check: no guard is a warning, not a pass of the guard" 0 "WARN +no guard recorded" "$PACK" check "$P"

fresh; echo "- Deploy key: ghp_0123456789abcdefghijklmnopqrstuvwxyz (ops notes)" >>"$P/.flexq/context/00-facts.md"
expect "check: a credential in the facts" 1 "possible credential in: context/00-facts.md" "$PACK" check "$P"

fresh; echo "- Tolerance goes to 1 cent (Claude Code session, 2026-12-03, said by the user)" >"$P/.flexq/context/15-session-notes.md"
expect "check: session notes with a session source pass" 0 "^PASSED$" "$PACK" check "$P"
fresh; echo "- Tolerance goes to 1 cent" >"$P/.flexq/context/15-session-notes.md"
expect "check: session note without its source" 1 "15-session-notes.md: every line" "$PACK" check "$P"
fresh; echo "- Tolerance: 1 cent (Claude Code session, 2026-12-03, said by the user)" >>"$P/.flexq/context/00-facts.md"
expect "check: a conversation-only fact in the facts file" 1 "belong in 15-session-notes.md" "$PACK" check "$P"

fresh; expect "status: lists the call without notes" 0 "Calls without notes \(1\)" "$PACK" status "$P"
fresh; expect "hook: one line about the call without notes" 0 "^FlexQ: 1 call\(s\) without notes \(/flexq:debrief\)\.$" "$PACK" hook "$P"
fresh; echo "Meeting flexq-2026-12-01_150000-ab12cd: decisions..." >"$P/.flexq/context/20-meeting-notes.md"
expect "hook: silent when notes cover every call and the facts are fresh" 0 EMPTY "$PACK" hook "$P"
fresh; echo "Meeting flexq-2026-12-01_150000-ab12cd" >"$P/.flexq/context/20-meeting-notes.md"
touch -t 202611010000 "$P/.flexq/context/00-facts.md"
expect "hook: old facts and changed documents" 0 "document\(s\) changed since \(/flexq:prepare\)" "$PACK" hook "$P"
fresh; echo "Meeting flexq-2026-12-01_150000-ab12cd" >"$P/.flexq/context/20-meeting-notes.md"
touch -t 202611010000 "$P/.flexq/context/00-facts.md"; find "$P" -name '*.md' -not -path '*/.flexq/*' -exec touch -t 202610010000 {} +
expect "hook: old facts but nothing changed stays silent" 0 EMPTY "$PACK" hook "$P"

printf '%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
