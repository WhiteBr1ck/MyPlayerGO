param(
    # llvm-mingw's compiler for 64-bit Windows (https://github.com/mstorsjo/llvm-mingw).
    [string]$ClangXX = 'x86_64-w64-mingw32-clang++',
    [string]$Out = ''
)
# Builds xefg-worker.exe (Intel XeSS Frame Generation) and its speed test
# xefg-bench.exe into -Out, by default dist\xefg. Intel's SDK is downloaded
# from Intel's own release and checked; its headers are built with, its two
# libraries go to -Out\intel with their licence. None of it is in git.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if (-not $Out) { $Out = Join-Path $PSScriptRoot '..\..\..\dist\xefg' }
$Url = 'https://github.com/intel/xess/releases/download/v3.0.2/XeSS_SDK_3.0.2.zip'
$Sha = '88b8a373f30e33f3558a77a93e634f11b8132fc3047ea1a8edeead32b8471990'
New-Item -ItemType Directory -Force -Path "$Out\intel", "$Out\include" | Out-Null
$Zip = Join-Path $Out 'XeSS_SDK_3.0.2.zip'
if (-not (Test-Path -LiteralPath $Zip)) {
    curl.exe -fsSL --retry 5 $Url -o $Zip
    if ($LASTEXITCODE -ne 0) { throw "download failed: $Url" }
}
if ((Get-FileHash -LiteralPath $Zip -Algorithm SHA256).Hash -ne $Sha) { throw "wrong SHA-256: $Zip" }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$z = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $Zip).Path)
try {
    foreach ($e in $z.Entries) {
        $n = $e.FullName -replace '\\', '/'
        $to = if ($n -match '(^|/)bin/(libxess_fg|libxell)\.dll$') { "$Out\intel\$($e.Name)" }
        elseif ($n -match '^(LICENSE|third-party-programs)\.txt$') { "$Out\intel\$($e.Name)" }
        elseif ($n -match '^inc/(xell|xess_fg)/[^/]+\.h$') { "$Out\include\$($n.Substring(4))" }
        else { continue }
        New-Item -ItemType Directory -Force -Path (Split-Path $to) | Out-Null
        [IO.Compression.ZipFileExtensions]::ExtractToFile($e, [IO.Path]::GetFullPath($to), $true)
    }
} finally { $z.Dispose() }
$Flags = @('-O2', '-s', '-std=c++17', '-Wall', '-Wextra', "-I$Out\include", '-static', '-municode')
& $ClangXX @Flags -mwindows "$PSScriptRoot\xefg_worker.cpp" -o "$Out\xefg-worker.exe" -ld3d12 -ldxgi -ldxguid
if ($LASTEXITCODE -ne 0) { throw 'xefg-worker.exe failed' }
& $ClangXX @Flags "$PSScriptRoot\xefg_bench.cpp" -o "$Out\xefg-bench.exe" -ldxgi -ldxguid
if ($LASTEXITCODE -ne 0) { throw 'xefg-bench.exe failed' }
Get-ChildItem -LiteralPath $Out -File | Format-Table Name, Length -AutoSize
