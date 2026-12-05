# Stub of Scoop's checkver.ps1. STUB_RULES gives each app a behaviour, STUB_CRASHES the number of
# calls that throw before any output, and STUB_STATE a directory for the call log and counters.
param([string]$App = '*', [string]$Dir, [switch]$Update)

Add-Content "$env:STUB_STATE/calls" $App
$crashFile = "$env:STUB_STATE/crashes"
$crashed = if (Test-Path $crashFile) { [int](Get-Content $crashFile) } else { 0 }
if ($crashed -lt [int]$env:STUB_CRASHES) {
    Set-Content $crashFile ($crashed + 1)
    throw 'stub crash'
}

foreach ($rule in $env:STUB_RULES -split ' ') {
    $name, $behaviour = $rule -split '='
    if ($App -ne '*' -and $App -ne $name) { continue }
    $countFile = "$env:STUB_STATE/$name"
    $count = if (Test-Path $countFile) { [int](Get-Content $countFile) } else { 0 }
    Set-Content $countFile ($count + 1)
    switch ($behaviour) {
        'ok' { Write-Host "${name}: 1.0" }
        'fail1' {
            if ($count -eq 0) { Write-Host "${name}: couldn't match 'x' in https://example.invalid/" }
            else { Write-Host "${name}: 1.0" }
        }
        'failall' {
            Write-Host "${name}: The remote server returned an error: (504) Gateway Timeout."
            Write-Host 'URL https://example.invalid/ is not valid'
        }
        'autoerr' {
            Write-Host "${name}: 2.0 (scoop version is 1.0) autoupdate available"
            Write-Host "Autoupdating $name"
            Write-Host "ERROR Could not update $name, hash for f.zip failed!"
        }
        'silent' { }
    }
}
