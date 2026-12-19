# Configuration transaction helpers; never touch saved games.
function Get-KRConfigState([string]$ini) {
    $suffixes = @('kr-v11.bak','kr-v102.bak','kr-v101.bak','kr-v1.bak','kr-stable.bak','kr-v01.bak')
    $backups = @($suffixes | ForEach-Object { "$ini.$_" } | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })
    $absent = "$ini.kr-v11.absent"
    return @{ Backups = $backups; Absent = $absent; WasAbsent = (Test-Path -LiteralPath $absent -PathType Leaf) }
}

function Copy-KRVerified([string]$from, [string]$to) {
    Copy-Item -LiteralPath $from -Destination $to -ErrorAction Stop
    if ((Get-FileHash -LiteralPath $from -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $to -Algorithm SHA256).Hash) {
        throw "Config copy verification failed: $to"
    }
}

function Restore-KRConfig([string]$ini, [string]$from) {
    $next = "$ini.kr-restore-$([guid]::NewGuid().ToString('N')).tmp"
    Copy-KRVerified $from $next
    # Atomic replacement on the same filesystem; retain the original on error.
    if (Test-Path -LiteralPath $ini -PathType Leaf) {
        $displaced = "$ini.kr-displaced-$([guid]::NewGuid().ToString('N')).tmp"
        [IO.File]::Replace($next, $ini, $displaced)
        Remove-Item -LiteralPath $displaced -ErrorAction Stop
    } else {
        [IO.File]::Move($next, $ini)
    }
}

function Repair-KRConfig([string]$ini) {
    $state = Get-KRConfigState $ini
    if ($state.Backups.Count -eq 0 -and !$state.WasAbsent) { return }
    if ($state.WasAbsent -and $state.Backups.Count -gt 0) {
        throw 'Conflicting recovery markers. No files changed; keep all backups.'
    }
    $archive = Join-Path ([IO.Path]::GetDirectoryName($ini)) ("KR-Recovery-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + "-" + [guid]::NewGuid().ToString('N').Substring(0,8))
    New-Item -ItemType Directory -Path $archive | Out-Null
    $originals = @($state.Backups)
    if ($state.WasAbsent) { $originals += $state.Absent }
    if (Test-Path -LiteralPath $ini -PathType Leaf) { $originals += $ini }
    foreach ($path in $originals) {
        Copy-KRVerified $path (Join-Path $archive ([IO.Path]::GetFileName($path)))
    }
    if ($state.WasAbsent) {
        if (Test-Path -LiteralPath $ini -PathType Leaf) { Remove-Item -LiteralPath $ini -ErrorAction Stop }
        Remove-Item -LiteralPath $state.Absent -ErrorAction Stop
    } else {
        # Prefer the latest launcher generation, not file mtime (copies preserve it).
        $selected = $state.Backups[0]
        Restore-KRConfig $ini (Join-Path $archive ([IO.Path]::GetFileName($selected)))
        # Remove older markers first; if interrupted, the selected marker survives.
        for ($i = $state.Backups.Count - 1; $i -ge 0; $i--) {
            Remove-Item -LiteralPath $state.Backups[$i] -ErrorAction Stop
        }
    }
    Write-Host "Recovered configuration. All prior settings archived at: $archive"
}

function Start-KRConfigTransaction([string]$ini) {
    $state = Get-KRConfigState $ini
    if ($state.Backups.Count -gt 0 -or $state.WasAbsent) { throw 'Unresolved config transaction.' }
    if (Test-Path -LiteralPath $ini -PathType Leaf) {
        $tmp = "$ini.kr-v11-$([guid]::NewGuid().ToString('N')).tmp"
        Copy-KRVerified $ini $tmp
        [IO.File]::Move($tmp, "$ini.kr-v11.bak")
    } else {
        [IO.File]::WriteAllText("$ini.kr-v11.absent", 'No config existed before launch.')
    }
}

function Complete-KRConfigTransaction([string]$ini) {
    $bak = "$ini.kr-v11.bak"
    $absent = "$ini.kr-v11.absent"
    if (Test-Path -LiteralPath $bak -PathType Leaf) {
        Restore-KRConfig $ini $bak
        Remove-Item -LiteralPath $bak -ErrorAction Stop
    } elseif (Test-Path -LiteralPath $absent -PathType Leaf) {
        if (Test-Path -LiteralPath $ini -PathType Leaf) { Remove-Item -LiteralPath $ini -ErrorAction Stop }
        Remove-Item -LiteralPath $absent -ErrorAction Stop
    } else { throw 'Config transaction marker missing.' }
}
