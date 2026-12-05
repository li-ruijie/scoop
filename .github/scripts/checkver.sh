#!/usr/bin/env bash
# Runs checkver over the bucket, retries the manifests that failed, and writes those still failing
# to the step output "failed". checkver exits 0 when a manifest fails, so failures are read from
# its output. Usage: checkver.sh <Scoop clone>
set -uo pipefail

scoop=$1
delay=${CHECKVER_RETRY_DELAY:-120}
logs=$(mktemp -d)

# Runs checkver with -Update, over one manifest when $2 is given, and copies its output to $1.
run_checkver() {
    local log=$1 app=${2:-}
    # shellcheck disable=SC2016 # the quoted text is PowerShell, which expands it
    CHECKVER_PS1="$scoop/bin/checkver.ps1" CHECKVER_APP="$app" pwsh -NoProfile -Command '
        $ErrorActionPreference = "Stop"
        $params = @{ Dir = "bucket"; Update = $true }
        if ($env:CHECKVER_APP) { $params.App = $env:CHECKVER_APP }
        & $env:CHECKVER_PS1 @params
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    ' 2>&1 | tee "$log"
}

# Prints each manifest named after $1 that the checkver output in the file $1 does not show as
# checked. checkver prints one "<app>: " line per manifest. On success the rest of that line is the
# version, which holds no space, optionally followed by "(scoop version is ...)". Any other text is
# an error message, and a missing line means the check never finished. An "ERROR" line after
# "Autoupdating <app>" marks a failed autoupdate.
failed_apps() {
    local log=$1
    shift
    sed -e 's/\x1b\[[0-9;]*m//g' -e 's/\r$//' "$log" | awk -v want="$*" '
        BEGIN { n = split(want, list, " "); for (i = 1; i <= n; i++) known[list[i]] = 1 }
        /^Autoupdating / { current = substr($0, 14); next }
        /^ERROR / { if (current != "") bad[current] = 1; next }
        {
            i = index($0, ": ")
            if (i == 0) next
            app = substr($0, 1, i - 1)
            if (!(app in known)) next
            current = ""
            rest = substr($0, i + 2)
            if (rest ~ /^[^ ]+( \(scoop version is [^)]*\)( autoupdate available)?)?$/) ok[app] = 1
            else bad[app] = 1
        }
        END { for (i = 1; i <= n; i++) if ((list[i] in bad) || !(list[i] in ok)) print list[i] }
    '
}

mapfile -t apps < <(for f in bucket/*.json; do basename "$f" .json; done)

# A crash of checkver itself leaves its output incomplete, so the whole pass runs again. Rerunning
# is safe, since a manifest already rewritten is checked again and left as it is.
for attempt in 1 2 3; do
    run_checkver "$logs/pass.log" && break
    [ "$attempt" -eq 3 ] && exit 1
    echo "::warning::checkver attempt $attempt failed, retrying in $delay s"
    sleep "$delay"
done
mapfile -t failed < <(failed_apps "$logs/pass.log" "${apps[@]}")

# Only the failed manifests run again, so a persistent failure costs few requests.
for round in 1 2; do
    [ "${#failed[@]}" -eq 0 ] && break
    echo "::warning::${#failed[@]} manifest(s) failed, retry $round in $delay s: ${failed[*]}"
    sleep "$delay"
    still=()
    for app in "${failed[@]}"; do
        if ! run_checkver "$logs/$app.log" "$app" || [ -n "$(failed_apps "$logs/$app.log" "$app")" ]; then
            still+=("$app")
        fi
    done
    failed=("${still[@]}")
done

echo "failed=${failed[*]}" >> "${GITHUB_OUTPUT:-/dev/null}"
