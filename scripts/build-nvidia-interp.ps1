param(
    # llvm-mingw's compiler (https://github.com/mstorsjo/llvm-mingw).
    [string]$ClangXX = 'x86_64-w64-mingw32-clang++',
    # Where downloads are kept.
    [string]$Cache = '',
    [string]$Out = ''
)
# Assembles the folder of the NVIDIA AI 插帧 extension in dist\nvidia-interp:
# our filter and worker, and just the parts of Python and VapourSynth they
# need (vapoursynth-runtime.ps1). scripts\build-extensions.ps1 packs it.
# NVIDIA's libraries are not among them.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'vapoursynth-runtime.ps1')
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not $Out) { $Out = Join-Path $Root 'dist\nvidia-interp' }
if (-not $Cache) { $Cache = Join-Path $Root 'dist\nvidia-interp-cache' }
$Tool = Join-Path $Root 'build\tools\vsvfx'

New-Item -ItemType Directory -Force -Path $Cache | Out-Null
if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Recurse -Force }
New-Item -ItemType Directory -Force -Path "$Out\licenses" | Out-Null

$built = Join-Path $Root 'dist\vsvfx'
& (Join-Path $Tool 'build.ps1') -ClangXX $ClangXX -Out $built
Copy-Item "$built\vsvfx.dll", "$built\vfg-worker.exe", "$Tool\vfg.vpy", "$Tool\NOTICE.txt" $Out
Copy-Item "$Tool\LICENSE.txt" "$Out\licenses\vsvfx.txt"
# The headers' licence is their first comment.
$h = Get-Content -Raw "$built\include\nvvfx\nvVideoEffects.h"
[IO.File]::WriteAllText("$Out\licenses\nvidia-headers.txt", $h.Substring(0, $h.IndexOf('*/') + 2) + "`r`n")

Add-VapourSynth $Out $Cache
