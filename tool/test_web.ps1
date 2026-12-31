# Flutter 3.50 on Windows can return 404s for the test runner's CanvasKit
# assets. Its fallback file server serves the test directory correctly.
# Use the installed SDK's own assets for the duration of the tests.
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path -Parent $PSScriptRoot)
$staged = @()
try {
    $flutterBin = Split-Path -Parent (Get-Command flutter).Source
    $sdkAssets = Join-Path $flutterBin 'cache\flutter_web_sdk\canvaskit'
    $paths = 'canvaskit.js', 'canvaskit.wasm', 'chromium\canvaskit.js', 'chromium\canvaskit.wasm'
    foreach ($relative in $paths) {
        $source = Join-Path $sdkAssets $relative
        $target = Join-Path 'test\canvaskit' $relative
        if (Test-Path -LiteralPath $target) { continue }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
        Copy-Item -LiteralPath $source -Destination $target
        $staged += $target
    }
    flutter test --platform chrome @args
    if ($LASTEXITCODE -ne 0) { throw 'Flutter web tests failed.' }
} finally {
    foreach ($file in $staged) {
        Remove-Item -LiteralPath $file
    }
    Pop-Location
}
