[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Push-Location (Split-Path -Parent $PSScriptRoot)
$previousOutput = $env:STUDYKING_SCREENSHOT_OUTPUT
try {
    $tests = @(Get-ChildItem -LiteralPath test -Recurse -File -Filter '*_golden_test.dart' |
        Sort-Object FullName | Select-Object -ExpandProperty FullName)
    $extra = @(
        'test/features/screen_golden_matrix_test.dart',
        'test/features/languages_screens_test.dart',
        'test/features/r99_screens_test.dart',
        'test/features/n77_screens_test.dart',
        'test/core/theme/r99_controls_test.dart'
    ) | Where-Object { Test-Path -LiteralPath $_ } |
        ForEach-Object { (Resolve-Path -LiteralPath $_).Path }
    if ($extra) {
        $tests = @(@($tests) + @($extra) | Sort-Object -Unique)
    }
    if ($tests.Count -eq 0) {
        throw 'No screenshot tests were found.'
    }

    $runName = '{0}-{1}' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), ([guid]::NewGuid().ToString('N').Substring(0, 8))
    $output = New-Item -ItemType Directory -Path (Join-Path 'build/screenshots' $runName)
    $env:STUDYKING_SCREENSHOT_OUTPUT = $output.FullName

    & flutter test --reporter expanded @tests
    if ($LASTEXITCODE -ne 0) {
        throw "Screenshot tests failed (exit $LASTEXITCODE). Partial output: $($output.FullName)"
    }

    $count = @(Get-ChildItem -LiteralPath $output.FullName -Recurse -File -Filter '*.png').Count
    if ($count -eq 0) {
        throw "The screenshot tests produced no PNGs in $($output.FullName)."
    }
    Write-Output "Exported $count PNGs to $($output.FullName)"
} finally {
    $env:STUDYKING_SCREENSHOT_OUTPUT = $previousOutput
    Pop-Location
}
