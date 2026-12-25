# Refreshes the extension catalogue built into the app
# (internal\extcat\builtin.json) from the published one, and tests that the
# app can read it. Run it before each release and commit the result.
$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $Root
if (Test-Path "$Root\.tools\go\bin\go.exe") { $env:PATH = "$Root\.tools\go\bin;$env:PATH" }
$env:CGO_ENABLED = '0'

$File = Join-Path $Root 'internal\extcat\builtin.json'
$New = "$File.new"
try {
    Invoke-WebRequest 'https://github.com/WhiteBr1ck/MyPlayerGO/releases/download/extensions/extensions.json' -OutFile $New
    if (-not (Get-Content -Raw -LiteralPath $New | ConvertFrom-Json).extensions) { throw 'the published manifest lists nothing' }
    Move-Item -Force -LiteralPath $New -Destination $File
} finally {
    Remove-Item -LiteralPath $New -ErrorAction SilentlyContinue
}
& go test ./internal/extcat
if ($LASTEXITCODE -ne 0) { throw 'the app cannot use this manifest' }
git status --short -- internal/extcat/builtin.json
