# Run validated SDL2 game with an isolated persistent settings profile.
param([ValidateSet('1','2','3','4')][string]$Choice)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$target = Join-Path $root 'Game-KR-v1.1'
$exe = Join-Path $target 'dunelegacy.exe'
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Game-KR-v1.1 not found. Run INSTALL-KR.cmd first.' }
if (Get-Process dunelegacy -ErrorAction SilentlyContinue) { throw 'Close all Dune Legacy instances first.' }
if (!$choice) { $choice = (Read-Host '1 Korean (default), 2 English baseline, 3 Korean fullscreen, 4 Korean window').Trim() }
if (!$choice) { $choice = '1' }
if ($choice -notin @('1','2','3','4')) { throw 'Select 1, 2, 3 or 4.' }
$lang = 'ko'; $font = 'DesertKR.otf'
if ($choice -eq '2') { $lang = 'en'; $font = 'default' }
$profile = Join-Path $root ("KR-v11-settings-" + $lang + ".ini")
$dir = Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'dunelegacy'
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$ini = Join-Path $dir 'Dune Legacy.ini'
$log = Join-Path $dir 'Dune Legacy.log'
. (Join-Path $root 'Config-Recovery.ps1')
$lock = $null
try {
    $lock = [IO.File]::Open((Join-Path $dir 'KR-launch.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
} catch { throw 'Another KR launcher is active, or its lock could not be opened.' }
try {
    if (Get-Process dunelegacy -ErrorAction SilentlyContinue) { throw 'Close all Dune Legacy instances first.' }
    Repair-KRConfig $ini
$readProfile = $profile
if (!(Test-Path -LiteralPath $readProfile -PathType Leaf)) {
    foreach ($old in @((Join-Path $root "KR-v102-settings-$lang.ini"), (Join-Path $root "KR-v101-settings-$lang.ini"))) {
        if (Test-Path -LiteralPath $old -PathType Leaf) { $readProfile = $old; break }
    }
}
if (Test-Path -LiteralPath $readProfile -PathType Leaf) {
    $config = [IO.File]::ReadAllText($readProfile)
    # Ensure the launcher's requested language and matching font, retain all other choices.
    $config = [regex]::Replace($config, '(?im)^[ \t]*Language[ \t]*=[^\r\n]*', "Language = $lang")
    $config = [regex]::Replace($config, '(?im)^[ \t]*Typeface[ \t]*=[^\r\n]*', "Typeface = $font")
} else {
    # Prefer a 2x 4:3 window on desktop displays, but choose a fitting size.
    $w = 960; $h = 720
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $area = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
        if ($area.Width -ge 1300 -and $area.Height -ge 1000) { $w=1280; $h=960 }
        elseif ($area.Width -lt 980 -or $area.Height -lt 760) { $w=800; $h=600 }
        if ($area.Width -lt 820 -or $area.Height -lt 640) { $w=640; $h=480 }
    } catch { }
    $logicalW = $w; $logicalH = $h
    if ($w -ge 1280 -and $h -ge 960) { $logicalW = [int]($w/2); $logicalH = [int]($h/2) }
    $config = @"
[General]
Play Intro = true
Player Name = Player
Language = $lang
Scroll Speed = 50
Show Tutorial Hints = true

[Video]
Width = $logicalW
Height = $logicalH
Physical Width = $w
Physical Height = $h
Fullscreen = false
FrameLimit = true
Renderer = direct3d11
Typeface = $font

[Audio]
Play Music = true
Play SFX = true
"@
}
if ($choice -eq '3') { $config = [regex]::Replace($config,'(?im)^[ \t]*Fullscreen[ \t]*=[^\r\n]*','Fullscreen = true') }
if ($choice -eq '4') { $config = [regex]::Replace($config,'(?im)^[ \t]*Fullscreen[ \t]*=[^\r\n]*','Fullscreen = false') }
Start-KRConfigTransaction $ini
try {
    [IO.File]::WriteAllText($ini, $config, [Text.UTF8Encoding]::new($false))
    $process = Start-Process -FilePath $exe -WorkingDirectory $target -PassThru -Wait
    Write-Host "Game exit code: $($process.ExitCode)"
    if ($process.ExitCode -eq 0 -and (Test-Path -LiteralPath $ini -PathType Leaf)) {
        # Preserve settings only after clean exit; crash recovery keeps last good profile.
        $tempProfile = "$profile.tmp"
        Copy-Item -LiteralPath $ini -Destination $tempProfile -Force
        Move-Item -LiteralPath $tempProfile -Destination $profile -Force
    }
    if (Test-Path -LiteralPath $log) { Copy-Item -LiteralPath $log -Destination (Join-Path $root "KR-v11-$lang.log") -Force }
} finally {
    Complete-KRConfigTransaction $ini
}
} finally {
    if ($null -ne $lock) { $lock.Dispose() }
}
