param(
    [string]$Out = '',
    # Where downloads are kept.
    [string]$Cache = ''
)
# Assembles the 字幕自动对轴 extension: the official LAPSE program, unchanged,
# with its licence and where its source is, one folder for each platform in
# dist\subtitle-sync. scripts\build-extensions.ps1 packs them.
#
# A new LAPSE version: change $Version and the SHA-256 (GitHub shows them
# beside the files), run scripts\test-subtitle-sync.ps1 -WithLapse -WithPlayer,
# then publish with a new extension version.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not $Out) { $Out = Join-Path $Root 'dist\subtitle-sync' }
if (-not $Cache) { $Cache = Join-Path $Root 'dist\subtitle-sync-cache' }

$Version = 'v2.6.1'
$Builds = @(
    @{ Platform = 'windows-amd64'; File = 'lapse-windows-x64.zip'; Files = 'lapse.exe', 'onnxruntime.dll', 'silero_vad.onnx'; SHA256 = '3d66a7c47cc57df1e0a50c991090fc24e1a958252d2b74d49b118e527f4a5615' }
    @{ Platform = 'darwin-arm64'; File = 'lapse-macos-arm64.tar.gz'; Files = 'lapse', 'libonnxruntime.dylib', 'silero_vad.onnx'; SHA256 = 'e0dacdf59e63725575a0a1d8a5ebef458fa270a6c711aa32f3ad63ab2e3a05be' }
    @{ Platform = 'darwin-amd64'; File = 'lapse-macos-x86_64.tar.gz'; Files = 'lapse', 'libonnxruntime.dylib', 'silero_vad.onnx'; SHA256 = 'f7d97729f1b45fba5d714166e8c5eed138775ce3a6e9fdccf3ef09cf26120d7f' }
    @{ Platform = 'linux-amd64'; File = 'lapse-linux-amd64.tar.gz'; Files = 'lapse', 'libonnxruntime.so', 'silero_vad.onnx'; SHA256 = 'd5262236f418312d63848d32484843037f8ea65a497eda40b3890ababa6c6460' }
)
$Repo = 'https://github.com/Schwponaco-org/lapse'
# onnxruntime.dll needs Microsoft's C++ runtime, which Windows may not have.
$CppRuntime = 'https://files.pythonhosted.org/packages/98/33/be9ef68901200813fc174a06758b4ae48ca4eb58fa783280dd879d5fd048/msvc_runtime-14.51.36231-cp312-cp312-win_amd64.whl'
$CppRuntimeSHA256 = '89f70d1a37bb64164cdb09d02dd82d6b1400e1310be2995b4ed5a9f23efe2222'
$Tar = "$env:SystemRoot\System32\tar.exe" # reads zip and tar.gz

function Get-Checked([string]$Url, [string]$SHA256) {
    $file = Join-Path $Cache "$Version\$(($Url -split '/')[-1])"
    if (-not (Test-Path -LiteralPath $file)) { Invoke-WebRequest -UseBasicParsing $Url -OutFile $file }
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $SHA256) { throw "wrong SHA-256: $file" }
    $file
}

New-Item -ItemType Directory -Force -Path (Join-Path $Cache $Version) | Out-Null
if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Recurse -Force }
foreach ($b in $Builds) {
    $file = Get-Checked "$Repo/releases/download/$Version/$($b.File)" $b.SHA256
    $dir = Join-Path $Out $b.Platform
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    & $Tar -xf $file -C $dir --strip-components 1
    if ($LASTEXITCODE -ne 0) { throw "could not unpack $file" }
    foreach ($n in $b.Files) { if (-not (Test-Path -LiteralPath (Join-Path $dir $n) -PathType Leaf)) { throw "$file has no $n" } }
    Remove-Item -LiteralPath (Join-Path $dir 'README.md')
    Rename-Item -LiteralPath (Join-Path $dir 'LICENSE') 'LICENSE.txt'
    $cpp = ''
    if ($b.Platform -like 'windows-*') {
        $whl = Get-Checked $CppRuntime $CppRuntimeSHA256
        $data = 'msvc_runtime-14.51.36231.data/data'
        & $Tar -xf $whl -C $dir --strip-components 2 "$data/msvcp140.dll" "$data/msvcp140_1.dll"
        & $Tar -xf $whl -C $dir --strip-components 3 "$data/Scripts/vcruntime140.dll" "$data/Scripts/vcruntime140_1.dll"
        foreach ($n in 'msvcp140.dll', 'msvcp140_1.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') { if (-not (Test-Path -LiteralPath (Join-Path $dir $n))) { throw "the C++ runtime has no $n" } }
        $cpp = "`nmsvcp140*.dll and vcruntime140*.dll are the Microsoft Visual C++ runtime`n(redistributable files), unchanged.`n"
    }
    [IO.File]::WriteAllText((Join-Path $dir 'NOTICE.txt'), @"
字幕自动对轴 for MyPlayerGO

$($b.Files[0]) is LAPSE $Version by Rasmus Stisen Jensen, the official program for
$($b.Platform), unchanged. MyPlayerGO runs it as a program of its own.
MyPlayerGO is not made by the authors of LAPSE.

License:     GNU General Public License v3.0 (LICENSE.txt)
Source code: $Repo/tree/$Version
             $Repo/archive/refs/tags/$Version.tar.gz

$($b.Files[1]) is ONNX Runtime by Microsoft, MIT License
(https://github.com/microsoft/onnxruntime). silero_vad.onnx is Silero VAD by
the Silero Team, MIT License (https://github.com/snakers4/silero-vad).
$cpp
"@.Replace("`r`n", "`n"))
}
Get-ChildItem -LiteralPath $Out -Recurse -File | Format-Table @{ n = 'File'; e = { $_.FullName.Substring($Out.Length + 1) } }, Length -AutoSize
