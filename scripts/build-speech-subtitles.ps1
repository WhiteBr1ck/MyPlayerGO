param(
    [string]$Out = '',
    # Where downloads are kept.
    [string]$Cache = ''
)
# Assembles the 实时生成字幕 extension: the official sherpa-onnx library, the
# SenseVoice model and the Silero voice detector, unchanged, with their
# licences, one folder for each platform in dist\speech-subtitles.
# scripts\build-extensions.ps1 packs them.
#
# A new version of the library or the model: change it and its SHA-256 here
# (GitHub shows them beside the files), run go test ./internal/speech, make
# subtitles for a film in the app, then publish with a new extension version.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not $Out) { $Out = Join-Path $Root 'dist\speech-subtitles' }
if (-not $Cache) { $Cache = Join-Path $Root 'dist\speech-subtitles-cache' }

$Version = 'v2.0.4'
$Repo = 'https://github.com/k2-fsa/sherpa-onnx'
$Builds = @(
    @{ Platform = 'windows-amd64'; Name = 'win-x64-shared-MT-Release-no-tts-lib'; Files = 'sherpa-onnx-c-api.dll', 'onnxruntime.dll'; SHA256 = 'cb82aa455d4058ab68b64ba0db79f35aabc407c93b679608116555ea1b6a18ae' }
    @{ Platform = 'darwin-arm64'; Name = 'osx-arm64-shared-no-tts-lib'; Files = 'libsherpa-onnx-c-api.dylib', 'libonnxruntime.dylib'; SHA256 = '2862e2cbd00c5a94e1a939b48f56b9d15f3a7361535e63deb92937d1928539b5' }
    @{ Platform = 'darwin-amd64'; Name = 'osx-x64-shared-no-tts-lib'; Files = 'libsherpa-onnx-c-api.dylib', 'libonnxruntime.dylib'; SHA256 = '103ce1db60b4e30a4b2c52a9c852f8fb3c3376ebe808eff69f6063cd2bc377a4' }
    @{ Platform = 'linux-amd64'; Name = 'linux-x64-shared-no-tts-lib'; Files = 'libsherpa-onnx-c-api.so', 'libonnxruntime.so'; SHA256 = 'dcf27991f0c4becbc631087df6bb7459ebd9a87cbf7d92d5fbd4c77a7ba61293' }
)
$Model = 'sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2024-07-17'
$ModelSHA256 = '7d1efa2138a65b0b488df37f8b89e3d91a60676e416f515b952358d83dfd347e'
$VoiceSHA256 = '9e2449e1087496d8d4caba907f23e0bd3f78d91fa552479bb9c23ac09cbb1fd6'
$Licences = @(
    @{ As = 'LICENSE-SenseVoice.txt'; Url = 'https://raw.githubusercontent.com/modelscope/FunASR/a9eb1a7c89226118a09e79da4226585e601019bf/MODEL_LICENSE'; SHA256 = '31cd43b90a6deee4effd002a4f76f5d591e5b3903992472858b97836acc9d1e5' }
    @{ As = 'LICENSE-sherpa-onnx.txt'; Url = "https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/$Version/LICENSE"; SHA256 = 'cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30' }
    @{ As = 'LICENSE-silero-vad.txt'; Url = 'https://raw.githubusercontent.com/snakers4/silero-vad/caddb3b7ce1dee88a14d5621a0e9a8fdeb2c2c48/LICENSE'; SHA256 = '2e63e9a38b6e8fc0c7bc37ce174caca1862870856c6daf5697cfb785e925520b' }
)
$Tar = "$env:SystemRoot\System32\tar.exe" # reads tar.bz2

function Get-Checked([string]$Url, [string]$SHA256, [string]$Name) {
    $file = Join-Path $Cache $Name
    if (-not (Test-Path -LiteralPath $file)) {
        New-Item -ItemType Directory -Force -Path (Split-Path $file) | Out-Null
        Invoke-WebRequest -UseBasicParsing $Url -OutFile $file
    }
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $SHA256) { throw "wrong SHA-256: $file" }
    $file
}

if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Recurse -Force }
$modelTar = Get-Checked "$Repo/releases/download/asr-models/$Model.tar.bz2" $ModelSHA256 "models\$Model.tar.bz2"
$voice = Get-Checked "$Repo/releases/download/asr-models/silero_vad.onnx" $VoiceSHA256 'models\silero_vad.onnx'
foreach ($b in $Builds) {
    $n = "sherpa-onnx-$Version-$($b.Name)"
    $file = Get-Checked "$Repo/releases/download/$Version/$n.tar.bz2" $b.SHA256 "$Version\$n.tar.bz2"
    $dir = Join-Path $Out $b.Platform
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    & $Tar -xf $file -C $dir --strip-components 2 ($b.Files | ForEach-Object { "$n/lib/$_" })
    if ($LASTEXITCODE -ne 0) { throw "could not unpack $file" }
    & $Tar -xf $modelTar -C $dir --strip-components 1 "$Model/model.int8.onnx" "$Model/tokens.txt"
    if ($LASTEXITCODE -ne 0) { throw "could not unpack $modelTar" }
    Copy-Item -LiteralPath $voice -Destination $dir
    foreach ($l in $Licences) { Copy-Item -LiteralPath (Get-Checked $l.Url $l.SHA256 "licences\$($l.SHA256.Substring(0, 8))-$($l.As)") -Destination (Join-Path $dir $l.As) }
    [IO.File]::WriteAllText((Join-Path $dir 'NOTICE.txt'), @"
实时生成字幕 for MyPlayerGO

model.int8.onnx and tokens.txt are SenseVoice (SenseVoiceSmall) by the FunASR
team of Alibaba Group, https://github.com/FunAudioLLM/SenseVoice, converted to
ONNX by the sherpa-onnx project ($Model), unchanged.
License: FunASR Model Open Source License Agreement (LICENSE-SenseVoice.txt)

$($b.Files[0]) is sherpa-onnx $Version by the k2-fsa project,
$Repo, the official build for $($b.Platform), unchanged.
License: Apache License 2.0 (LICENSE-sherpa-onnx.txt)

$($b.Files[1]) is ONNX Runtime, Copyright (c) Microsoft Corporation,
https://github.com/microsoft/onnxruntime, as sherpa-onnx ships it.
License: MIT, the same terms as in LICENSE-silero-vad.txt

silero_vad.onnx is Silero VAD by the Silero Team,
https://github.com/snakers4/silero-vad.
License: MIT (LICENSE-silero-vad.txt)

MyPlayerGO is not made by the authors of any of these.
"@.Replace("`r`n", "`n"))
}
Get-ChildItem -LiteralPath $Out -Recurse -File | Format-Table @{ n = 'File'; e = { $_.FullName.Substring($Out.Length + 1) } }, Length -AutoSize
