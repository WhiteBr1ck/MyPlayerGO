# The parts of Python and VapourSynth that the 插帧 extensions bring for our
# filter (vsvfx.dll), and the C++ runtime. Dot-sourced by
# build-nvidia-interp.ps1 and build-xess-interp.ps1. Downloads are checked
# against the SHA-256 below.
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

$Python = @('https://www.python.org/ftp/python/3.15.2/python-3.15.2-embed-amd64.zip', 'd012f3aa29cf07436dae8aea1fec0fd195c2612a0b059b1f915ae0afb9ad1f62')
$VapourSynth = @('https://files.pythonhosted.org/packages/09/d7/f67e68a7bf35dc24bdff34b30d14baee5b726790c0bed8cba449790dbc33/vapoursynth-82-cp312-abi3-win_amd64.whl', 'dbde9930d4e85de4eb220e05a0314edb7469b9016c5c58a279844b90da4a32b1')
$CppRuntime = @('https://files.pythonhosted.org/packages/0e/1e/8a9d623ee1e25c9ad2070e2a03ee643ff46a16df0eabbc299323cb7fef82/msvc_runtime-14.51.36231-cp315-cp315-win_amd64.whl', '41060d877f76a259700d7f96f673c0873109a01d4e68c6712c48146b81772c61')

# What importing vapoursynth loads of Python's library.
$Modules = @('__future__', '_collections_abc', '_opcode_metadata', '_py_warnings', '_weakrefset', 'abc', 'annotationlib', 'ast', 'codecs', 'codeop',
    'contextlib', 'copyreg', 'dis', 'enum', 'fractions', 'functools', 'genericpath', 'inspect', 'io', 'keyword', 'linecache', 'ntpath', 'numbers',
    'opcode', 'operator', 'os', 'posixpath', 'reprlib', 'site', 'stat', 'struct', 'textwrap', 'threading', 'token', 'tokenize', 'traceback', 'types',
    'typing', 'warnings', 'weakref', 'zipimport')
$ModuleFolders = @('collections', 'concurrent', 'ctypes', 'encodings', 'importlib', 'json', 'logging', 'pathlib', 're', 'string', 'tomllib')

function Get-Checked($Source, $Cache) {
    $url, $sha = $Source
    $file = Join-Path $Cache ($url -split '/')[-1]
    if (-not (Test-Path -LiteralPath $file)) { Invoke-WebRequest -UseBasicParsing $url -OutFile $file }
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $sha) { throw "wrong SHA-256: $file" }
    $file
}

# Copies entries of a zip: each source name to a path under $Out.
function Copy-Entries($Zip, $Map, $Out) {
    $z = [IO.Compression.ZipFile]::OpenRead($Zip)
    try {
        foreach ($name in $Map.Keys) {
            $e = $z.GetEntry($name)
            if (-not $e) { throw "$Zip has no $name" }
            $to = Join-Path $Out $Map[$name]
            New-Item -ItemType Directory -Force -Path (Split-Path $to) | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $to, $true)
        }
    } finally { $z.Dispose() }
}

# Puts them into $Out, tries them, and lists what the folder holds.
function Add-VapourSynth($Out, $Cache) {
    $zip = Get-Checked $Python $Cache
    $map = @{ 'LICENSE.txt' = 'licenses\python.txt' }
    foreach ($n in 'python.exe', 'python3.dll', 'python315.dll', '_ctypes.pyd', 'libffi-8.dll') { $map[$n] = $n }
    $map['python315.zip'] = 'python315.full.zip'
    Copy-Entries $zip $map $Out
    $from = [IO.Compression.ZipFile]::OpenRead("$Out\python315.full.zip")
    $to = [IO.Compression.ZipFile]::Open("$Out\python315.zip", 'Create')
    try {
        foreach ($e in $from.Entries) {
            $keep = if ($e.FullName -match '/') { ($e.FullName -split '/')[0] -in $ModuleFolders } else { [IO.Path]::GetFileNameWithoutExtension($e.FullName) -in $Modules }
            if (-not $keep -or $e.FullName.EndsWith('/')) { continue }
            # Stored: the extension's own zip compresses it.
            $w = $to.CreateEntry($e.FullName, 'NoCompression')
            $w.LastWriteTime = $e.LastWriteTime
            $a = $e.Open(); $b = $w.Open()
            try { $a.CopyTo($b) } finally { $a.Dispose(); $b.Dispose() }
        }
    } finally { $from.Dispose(); $to.Dispose() }
    Remove-Item "$Out\python315.full.zip"
    [IO.File]::WriteAllText("$Out\python315._pth", "python315.zip`r`n.`r`nLib\site-packages`r`n")

    $vs = 'Lib\site-packages\vapoursynth'
    $zip = Get-Checked $VapourSynth $Cache
    $map = @{ 'vapoursynth-82.dist-info/licenses/COPYING.LESSER' = 'licenses\vapoursynth.txt' }
    foreach ($n in '__init__.py', '_shell.py', '_utils.py', 'vapoursynth.pyd', 'libvapoursynth.dll', 'libvapoursynthfilters.dll', 'vsscript.dll') { $map["vapoursynth/$n"] = "$vs\$n" }
    Copy-Entries $zip $map $Out

    # Beside vsscript.dll, the first to be loaded: Windows may not have them.
    $zip = Get-Checked $CppRuntime $Cache
    $dir = 'msvc_runtime-14.51.36231.data/data'
    Copy-Entries $zip @{ "$dir/msvcp140.dll" = "$vs\msvcp140.dll"; "$dir/Scripts/vcruntime140.dll" = "$vs\vcruntime140.dll"; "$dir/Scripts/vcruntime140_1.dll" = "$vs\vcruntime140_1.dll" } $Out

    # The lot has to import on its own.
    & "$Out\python.exe" -c 'import vapoursynth; vapoursynth.core.std'
    if ($LASTEXITCODE -ne 0) { throw 'the bundle does not work' }
    Get-ChildItem -LiteralPath $Out -Recurse -Directory -Filter __pycache__ | Remove-Item -Recurse -Force
    Get-ChildItem -LiteralPath $Out -Recurse -File | ForEach-Object {
        [pscustomobject]@{ File = $_.FullName.Substring($Out.Length + 1); Bytes = $_.Length; SHA256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLower() }
    } | Format-Table -AutoSize | Out-String -Width 220
}
