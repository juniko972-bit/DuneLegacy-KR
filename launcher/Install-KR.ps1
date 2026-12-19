$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$target = Join-Path $root 'Game-KR-v1.1'
if (Get-Process dunelegacy -ErrorAction SilentlyContinue) { throw 'Close Dune Legacy first.' }
if (Test-Path -LiteralPath $target) { throw 'Game-KR-v1.1 already exists. Run RUN-KR.cmd, or move the game folder elsewhere before reinstalling.' }
function Hash([string]$path) { (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() }
$files = Get-Content -LiteralPath (Join-Path $root 'package-sha256.json') -Raw -Encoding UTF8 | ConvertFrom-Json
foreach ($item in $files.PSObject.Properties) {
    $path = Join-Path $root $item.Name
    if (!(Test-Path -LiteralPath $path -PathType Leaf) -or (Hash $path) -ne $item.Value) { throw "Package verification failed: $($item.Name)" }
}
$manifest = Get-Content -LiteralPath (Join-Path $root 'patch\pak-sha256.json') -Raw -Encoding UTF8 | ConvertFrom-Json
function Verify-PAKs([string]$folder) {
    foreach ($item in $manifest.PSObject.Properties) {
        $path = Join-Path $folder $item.Name
        if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing original game file: $($item.Name)" }
        if ((Hash $path) -ne $item.Value) { throw "Unsupported PAK version: $($item.Name)" }
    }
}
$orig = $null
foreach ($candidate in @((Join-Path $root 'Game-KR-v1.0.2'), (Join-Path (Split-Path $root -Parent) 'Game-KR-v1.0.2'), (Join-Path $root 'Game-KR-v1.0.1'), (Join-Path (Split-Path $root -Parent) 'Game-KR-v1.0.1'), (Join-Path $root 'Game-KR-v1.0'), (Join-Path (Split-Path $root -Parent) 'Game-KR-v1.0'), (Join-Path $root 'Game-KR-Stable'), (Join-Path (Split-Path $root -Parent) 'Game-KR-Stable'), (Join-Path $root 'Game-KR-v01'), $root)) {
    if (Test-Path -LiteralPath (Join-Path $candidate 'ENGLISH.PAK') -PathType Leaf) {
        try { Verify-PAKs $candidate; $orig = $candidate; break }
        catch { Write-Host "Skipping unsupported or incomplete data: $candidate" }
    }
}
if (!$orig) { $orig = (Read-Host 'Enter original Dune Legacy game folder containing ENGLISH.PAK').Trim().Trim('"') }
if ([string]::IsNullOrWhiteSpace($orig) -or !(Test-Path -LiteralPath $orig -PathType Container)) { throw 'Original game folder not found.' }
$orig = (Resolve-Path -LiteralPath $orig).Path
Verify-PAKs $orig
$stage = Join-Path $root ('.KR-install-' + [guid]::NewGuid())
$base = Join-Path ([IO.Path]::GetTempPath()) ('DuneKR-' + [guid]::NewGuid())
try {
    New-Item -ItemType Directory -Path $stage,$base | Out-Null
    $template = $null
    $origExe = Join-Path $orig 'dunelegacy.exe'
    # Reuse exact v0.9 through v1.0.2 engine support files.
    if ((Test-Path -LiteralPath $origExe -PathType Leaf) -and (Hash $origExe) -in @('9e70643fec1d977b08d4fab8f90325a9ac20dde8e2c1c7ef73737d36755c3387', '7a6b6da1ea5a6b5b75683180fcb6f340da489d49d1120776033d585b6be1f2e2', $files.'patch/dunelegacy.exe')) {
        $required = @('LEGACY.PAK','GFXHD.PAK','OPENSD2.PAK','locale','maps')
        $missing = @($required | Where-Object { !(Test-Path -LiteralPath (Join-Path $orig $_)) })
        if ($missing.Count -eq 0) { $template = $orig }
    }
    if (!$template) {
        $release = 'dunelegacy-x64-v0.96.4-0.1.4.zip'
        $zip = Join-Path $root $release
        if (!(Test-Path -LiteralPath $zip -PathType Leaf)) {
            $zip = Join-Path $base $release
            Write-Host 'Downloading official SDL2 engine support files...'
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            Invoke-WebRequest -Uri "https://github.com/henricj/dunelegacy/releases/download/v0.96.4-0.1.4/$release" -OutFile $zip -UseBasicParsing
        }
        if ((Get-Item -LiteralPath $zip).Length -ne 3586701) { throw 'Unexpected upstream ZIP size.' }
        Write-Host "Official ZIP SHA256: $(Hash $zip)"
        $expanded = Join-Path $base 'engine'
        Expand-Archive -LiteralPath $zip -DestinationPath $expanded
        $exes = @(Get-ChildItem -LiteralPath $expanded -Recurse -File -Filter 'dunelegacy.exe')
        if ($exes.Count -ne 1) { throw 'Unexpected upstream ZIP layout.' }
        $template = $exes[0].Directory.FullName
    }
    foreach ($name in @('LEGACY.PAK','GFXHD.PAK','OPENSD2.PAK','locale','maps')) {
        $path = Join-Path $template $name
        if (!(Test-Path -LiteralPath $path)) { throw "Missing engine support file: $name" }
        Copy-Item -LiteralPath $path -Destination (Join-Path $stage $name) -Recurse
    }
    foreach ($item in $manifest.PSObject.Properties) {
        Copy-Item -LiteralPath (Join-Path $orig $item.Name) -Destination (Join-Path $stage $item.Name)
    }
    Copy-Item -LiteralPath (Join-Path $root 'patch\dunelegacy.exe') -Destination (Join-Path $stage 'dunelegacy.exe')
    Copy-Item -LiteralPath (Join-Path $root 'patch\Korean.ko.po') -Destination (Join-Path $stage 'locale\Korean.ko.po') -Force
    Copy-Item -LiteralPath (Join-Path $root 'font\DesertKR.otf') -Destination (Join-Path $stage 'DesertKR.otf')
    Copy-Item -LiteralPath (Join-Path $root 'font\FONT-LICENSE.txt') -Destination (Join-Path $stage 'DesertKR-LICENSE.txt')
    Copy-Item -LiteralPath (Join-Path $root 'source\COPYING') -Destination (Join-Path $stage 'COPYING.txt')
    Verify-PAKs $stage
    foreach ($pair in @(@('patch/dunelegacy.exe','dunelegacy.exe'), @('patch/Korean.ko.po','locale\Korean.ko.po'), @('font/DesertKR.otf','DesertKR.otf'))) {
        if ((Hash (Join-Path $stage $pair[1])) -ne $files.($pair[0])) { throw "Installed hash mismatch: $($pair[1])" }
    }
    if (Test-Path -LiteralPath $target) { throw 'Destination appeared during installation. No overwrite.' }
    Move-Item -LiteralPath $stage -Destination $target
    Write-Host 'Dune Legacy KR v1.1 installed. Run RUN-KR.cmd.'
} finally {
    foreach ($path in @($stage,$base)) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
    }
}
