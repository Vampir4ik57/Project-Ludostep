param([string]$Device = '61cdc3ca')
$ErrorActionPreference = 'Stop'
$mobile = Split-Path -Parent $PSScriptRoot
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
if (-not (Test-Path $adb)) { throw "ADB not found: $adb" }
$cases = @(
    'real REST contract: preview and activation use CSRF and authoritative response',
    'offline activation is rejected without creating any pending request',
    'uncertain response is retried using the original UUID, not a second bonus',
    'refresh reconciles a committed operation from history without another POST',
    'definite conflict does not decrement local stock or keep a retry UUID',
    'service refuses other account before any bonus POST'
)
$failed = @()
Push-Location $mobile
try {
    foreach ($case in $cases) {
        Write-Host "=== $case ==="
        & flutter test integration_test/bonus_inventory_api_test.dart -d $Device --reporter expanded --plain-name $case
        $code = $LASTEXITCODE
        if ($code -ne 0) {
            $failed += $case
            Write-Warning "Failed (exit $code): $case"
            & $adb -s $Device logcat -b crash -d -t 150
        }
    }
    Write-Host "Passed: $($cases.Count - $failed.Count)/$($cases.Count)"
    if ($failed.Count -gt 0) { $failed | ForEach-Object { Write-Warning $_ }; exit 1 }
} finally { Pop-Location }
