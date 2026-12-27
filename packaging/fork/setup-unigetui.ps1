# Adds this fork as a package source to UniGetUI, so that it can install and update Portmaster.
# Run once in PowerShell as administrator. Running it again changes nothing.
$ErrorActionPreference = 'Stop'
$feed = 'https://github.com/Comprehensive-Jason/portmaster/releases/latest/download/'
$dir  = Join-Path $env:ProgramData 'Devolutions\UniGetUI'
$path = Join-Path $dir 'SoftwareCatalog.json'

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrators')
if (-not $admin) { throw 'Open PowerShell as administrator first.' }

if (-not (Test-Path $dir)) {
    # Same access as UniGetUI gives this folder: only administrators can change it, everyone can read it.
    New-Item -ItemType Directory $dir | Out-Null
    icacls $dir /setowner '*S-1-5-32-544' /Q | Out-Null
    icacls $dir /inheritance:r /grant '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(CI)RX' '*S-1-5-32-545:(OI)(IO)R' /Q | Out-Null
    if ($LASTEXITCODE) { throw "Could not set the permissions of $dir" }
}

$file = if (Test-Path $path) { [IO.File]::ReadAllText($path) | ConvertFrom-Json } else { [pscustomobject]@{ version = 1; catalogs = @() } }
if (@($file.catalogs).id -contains 'portmaster-fork') {
    Write-Host 'UniGetUI already has this source.'
    return
}
$file.catalogs = @($file.catalogs) + [pscustomobject]@{
    id                    = 'portmaster-fork'
    name                  = 'Portmaster fork'
    packages              = @()
    pkgFeed               = $feed
    allowUnsignedPackages = $true   # the installer is not signed, but UniGetUI checks its SHA-256
}
if (Test-Path $path) { Copy-Item $path "$path.bak" -Force }
[IO.File]::WriteAllText($path, ($file | ConvertTo-Json -Depth 20))
Write-Host 'Done. Restart UniGetUI, then look for "Portmaster (fork)".'
