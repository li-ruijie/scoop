#!/usr/bin/env bash
# Runs ../checkver.sh against a stub of Scoop's checkver.ps1 in a scratch bucket and checks the step
# output, the calls made, and the exit status. Usage: bash .github/scripts/tests/checkver.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
script=$here/../checkver.sh
fail=0

# $1 = name, $2 = rules ("app=behaviour" separated by spaces), $3 = crashes before a pass succeeds,
# $4 = expected "failed" output, $5 = expected calls, $6 = expected exit status
scenario() {
    local work out calls rc
    work=$(mktemp -d)
    mkdir -p "$work/bucket" "$work/scoop/bin" "$work/state"
    cp "$here/checkver-stub.ps1" "$work/scoop/bin/checkver.ps1"
    for rule in $2; do echo '{}' > "$work/bucket/${rule%%=*}.json"; done
    (
        cd "$work" &&
        STUB_STATE="$work/state" STUB_RULES="$2" STUB_CRASHES="$3" CHECKVER_RETRY_DELAY=0 \
        GITHUB_OUTPUT="$work/output" bash "$script" scoop > "$work/stdout" 2>&1
    )
    rc=$?
    out=$(sed -n 's/^failed=//p' "$work/output" 2>/dev/null)
    # The stub writes its log with CRLF, as PowerShell does on Windows.
    calls=$(tr -d '\r' < "$work/state/calls" | tr '\n' ' ' | sed 's/ $//')
    if [ "$out" = "$4" ] && [ "$calls" = "$5" ] && [ "$rc" = "$6" ]; then
        echo "ok    $1"
    else
        echo "FAIL  $1"
        echo "      failed: '$out' (want '$4')"
        echo "      calls:  '$calls' (want '$5')"
        echo "      exit:   $rc (want $6)"
        sed 's/^/      | /' "$work/stdout"
        fail=1
    fi
    rm -rf "$work"
}

scenario "all pass"              "a=ok b=ok"           0 ""      "*"         0
scenario "recovers on retry"     "a=ok b=fail1"        0 ""      "* b"       0
scenario "fails every attempt"   "a=ok c=failall"      0 "c"     "* c c"     0
scenario "autoupdate error"      "a=ok d=autoerr"      0 "d"     "* d d"     0
scenario "no output line"        "a=ok e=silent"       0 "e"     "* e e"     0
scenario "several failures"      "b=fail1 c=failall"   0 "c"     "* b c c"   0
scenario "crash, then passes"    "a=ok"                1 ""      "* *"       0
scenario "crash on every pass"   "a=ok"                3 ""      "* * *"     1
exit $fail
