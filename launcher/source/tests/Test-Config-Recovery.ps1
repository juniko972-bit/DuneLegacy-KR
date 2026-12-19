param([string]$PackageRoot = (Join-Path $PSScriptRoot '..\..'))
$ErrorActionPreference = 'Stop'
. (Join-Path $PackageRoot 'Config-Recovery.ps1')
function Assert([bool]$condition, [string]$message) { if (!$condition) { throw $message } }
function Put([string]$path, [string]$value) { [IO.File]::WriteAllText($path,$value) }
function Get-Contents([string]$path) { [IO.File]::ReadAllText($path) }
function New-Case([string]$name) {
    $dir = Join-Path $testRoot $name
    New-Item -ItemType Directory -Path $dir | Out-Null
    Join-Path $dir 'Dune Legacy.ini'
}
foreach ($script in @('Config-Recovery.ps1','Install-KR.ps1','Run-KR.ps1')) {
    $tokens = $null; $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PackageRoot $script),[ref]$tokens,[ref]$errors)
    Assert ($errors.Count -eq 0) ("Parse error in $script : " + ($errors -join ';'))
}
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ("KR-test-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testRoot | Out-Null
try {
    $ini = New-Case 'normal'
    Put $ini 'original'
    Start-KRConfigTransaction $ini
    Put $ini 'temporary'
    Complete-KRConfigTransaction $ini
    Assert ((Get-Contents $ini) -ceq 'original') 'Normal restore failed'
    Assert (!(Test-Path -LiteralPath "$ini.kr-v11.bak")) 'Backup still exists'
    $ini = New-Case 'absent'
    Start-KRConfigTransaction $ini
    Put $ini 'temporary'
    Complete-KRConfigTransaction $ini
    Assert (!(Test-Path -LiteralPath $ini)) 'Original absence not restored'
    $ini = New-Case 'interrupted'
    Put $ini 'original'
    Start-KRConfigTransaction $ini
    Put $ini 'temporary'
    Repair-KRConfig $ini
    Assert ((Get-Contents $ini) -ceq 'original') 'Interrupted restore failed'
    $archive = @(Get-ChildItem -LiteralPath ([IO.Path]::GetDirectoryName($ini)) -Directory -Filter 'KR-Recovery-*')
    Assert ($archive.Count -eq 1) 'Recovery archive not created'
    Assert ((Get-Contents (Join-Path $archive[0].FullName 'Dune Legacy.ini')) -ceq 'temporary') 'Interrupted INI not preserved'
    Repair-KRConfig $ini
    $ini = New-Case 'legacy'
    Put $ini 'temporary'
    Put "$ini.kr-v101.bak" 'old'
    Put "$ini.kr-v102.bak" 'newer'
    $save = Join-Path ([IO.Path]::GetDirectoryName($ini)) 'save.sav'
    Put $save 'saved-game'
    Repair-KRConfig $ini
    Assert ((Get-Contents $ini) -ceq 'newer') 'Legacy priority wrong'
    Assert ((Get-Contents $save) -ceq 'saved-game') 'Saved game altered'
    $archive = @(Get-ChildItem -LiteralPath ([IO.Path]::GetDirectoryName($ini)) -Directory -Filter 'KR-Recovery-*')
    Assert ((Get-Contents (Join-Path $archive[0].FullName 'Dune Legacy.ini.kr-v101.bak')) -ceq 'old') 'Older backup not archived'
    Assert ((Get-KRConfigState $ini).Backups.Count -eq 0) 'Legacy marker still exists'
    $ini = New-Case 'interrupted-absent'
    Start-KRConfigTransaction $ini
    Put $ini 'temporary'
    Repair-KRConfig $ini
    Assert (!(Test-Path -LiteralPath $ini)) 'Interrupted first launch not recovered'
    $ini = New-Case 'conflict'
    Put $ini 'temporary'
    Put "$ini.kr-v11.bak" 'original'
    Put "$ini.kr-v11.absent" 'conflict'
    $rejected = $false
    try { Repair-KRConfig $ini } catch { $rejected = $true }
    Assert $rejected 'Conflicting transaction not rejected'
    Assert ((Get-Contents $ini) -ceq 'temporary') 'Conflict changed INI'
    Assert ((Test-Path -LiteralPath "$ini.kr-v11.bak") -and (Test-Path -LiteralPath "$ini.kr-v11.absent")) 'Conflict removed marker'
    Write-Host 'All six configuration scenarios and three PowerShell syntax checks passed.'
} finally { Remove-Item -LiteralPath $testRoot -Recurse -Force }
