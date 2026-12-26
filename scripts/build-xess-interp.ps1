param(
    # llvm-mingw's compiler (https://github.com/mstorsjo/llvm-mingw).
    [string]$ClangXX = 'x86_64-w64-mingw32-clang++',
    # Where downloads are kept.
    [string]$Cache = '',
    [string]$Out = ''
)
# Assembles the folder of the XeSS 插帧 extension in dist\xess-interp: our
# filter and worker, Intel's two libraries as Intel released them, and the
# parts of Python and VapourSynth the filter needs (vapoursynth-runtime.ps1).
# scripts\build-extensions.ps1 packs it.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'vapoursynth-runtime.ps1')
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not $Out) { $Out = Join-Path $Root 'dist\xess-interp' }
if (-not $Cache) { $Cache = Join-Path $Root 'dist\nvidia-interp-cache' }
$Vsvfx = Join-Path $Root 'build\tools\vsvfx'
$Xefg = Join-Path $Root 'build\tools\xefg'

New-Item -ItemType Directory -Force -Path $Cache | Out-Null
if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Recurse -Force }
New-Item -ItemType Directory -Force -Path "$Out\licenses", "$Out\intel" | Out-Null

$filter = Join-Path $Root 'dist\vsvfx'
& (Join-Path $Vsvfx 'build.ps1') -ClangXX $ClangXX -Out $filter
$worker = Join-Path $Root 'dist\xefg'
& (Join-Path $Xefg 'build.ps1') -ClangXX $ClangXX -Out $worker
Copy-Item "$filter\vsvfx.dll", "$worker\xefg-worker.exe", "$Xefg\xefg.vpy", "$Xefg\NOTICE.txt" $Out
Copy-Item "$worker\intel\libxess_fg.dll", "$worker\intel\libxell.dll", "$worker\intel\LICENSE.txt", "$worker\intel\third-party-programs.txt" "$Out\intel"
Copy-Item "$Vsvfx\LICENSE.txt" "$Out\licenses\vsvfx.txt"

Add-VapourSynth $Out $Cache
