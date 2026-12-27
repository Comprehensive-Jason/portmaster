# Tests a release before it is published: installs the official Portmaster, updates it to the fork
# with the real UniGetUI, checks the result and the app, and goes back to the official version.
# Changes the computer it runs on, so only use it on a throwaway Windows machine, as administrator.
param(
    [Parameter(Mandatory)][string]$Release,   # folder with the installer and index.json
    [Parameter(Mandatory)][string]$Base,      # official version, e.g. 2.2.9
    [Parameter(Mandatory)][string]$Version    # version of the fork, e.g. 2.2.9.1
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$uniGetUI = '2027.1.0'
$pm     = Join-Path $env:ProgramFiles 'Portmaster'
$data   = Join-Path $env:ProgramData 'Portmaster'
$icon   = Join-Path $env:PUBLIC 'Desktop\Portmaster.lnk'
$work   = (New-Item -ItemType Directory -Force (Join-Path ([IO.Path]::GetTempPath()) 'fork-test')).FullName
$failed = [Collections.Generic.List[string]]::new()

function Step($text) { Write-Host "`n== $(Get-Date -Format HH:mm:ss) $text" }
function Check($what, $ok, $detail) {
    Write-Host "$(if ($ok) { 'ok    ' } else { 'FAILED' }) $what $(if ($detail) { "($detail)" })"
    if (-not $ok) { $failed.Add($what) }
}
function CoreVersion { ((& "$pm\portmaster-core.exe" version) | Select-Object -First 1).Trim() }
function ServiceStatus { "$((Get-Service PortmasterCore -ErrorAction SilentlyContinue).Status)" }
function WaitForService {
    for ($i = 0; $i -lt 180 -and (ServiceStatus) -eq 'StartPending'; $i++) { Start-Sleep 1 }
    ServiceStatus
}
function LatestLog { Get-ChildItem "$data\logs" -Recurse -File | Sort-Object LastWriteTime | Select-Object -Last 1 }
function InstallOfficial {
    $p = Start-Process "$work\official.exe" -ArgumentList '/S' -PassThru -Wait
    if ($p.ExitCode) { throw "The official installer failed with $($p.ExitCode)" }
}
function UniGet([string[]]$arguments) {
    $text = & "$work\UniGetUI\uniget.exe" @arguments 2>&1 | Out-String
    Write-Host "> uniget $arguments (exit $LASTEXITCODE)`n$text"
    $text
}

Step "Install the official Portmaster $Base"
Invoke-WebRequest "https://updates.safing.io/latest/windows_amd64/packages/Portmaster_${Base}_x64-setup.exe" -OutFile "$work\official.exe"
Invoke-WebRequest "https://github.com/Devolutions/UniGetUI/releases/download/v$uniGetUI/UniGetUI.x64.zip" -OutFile "$work\UniGetUI.zip"
Expand-Archive "$work\UniGetUI.zip" "$work\UniGetUI" -Force
New-Item -ItemType Directory -Force $data | Out-Null
'{"core":{"expertiseLevel":"expert","apiKeys":["fork-test?read=admin&write=admin"]}}' | Set-Content "$data\config.json"
InstallOfficial
Write-Host "Service after a silent official install: $(ServiceStatus)"
Start-Service PortmasterCore -ErrorAction SilentlyContinue
Check 'official version runs' ((WaitForService) -eq 'Running') (CoreVersion)
Remove-Item $icon -ErrorAction SilentlyContinue           # a user who deleted the shortcut
'{}' | Set-Content "$pm\index.json"                       # left behind by the official self-updater

Step 'Add the source to UniGetUI'
& "$PSScriptRoot\setup-unigetui.ps1"
$catalog = Join-Path $env:ProgramData 'Devolutions\UniGetUI\SoftwareCatalog.json'
$json = Get-Content $catalog -Raw
Check 'source uses the releases of the fork' ($json -match 'github\.com/Comprehensive-Jason/portmaster/releases/latest/download/')
# The release is not published yet, so serve it from here.
$json -replace 'https://github\.com/[^"]+', 'http://127.0.0.1:8123/' | Set-Content $catalog
$server = Start-Process python -ArgumentList '-m', 'http.server', '8123', '--bind', '127.0.0.1', '--directory', "`"$((Resolve-Path $Release).Path)`"" -PassThru -WindowStyle Hidden
$uni = Start-Process "$work\UniGetUI\UniGetUI.exe" -ArgumentList '--headless' -PassThru -WindowStyle Hidden
for ($i = 0; $i -lt 90; $i++) {
    if ((& "$work\UniGetUI\uniget.exe" status 2>&1 | Out-String) -match '"running": true') { break }
    Start-Sleep 1
}

Step "Update to the fork $Version with UniGetUI"
$id = 'Comprehensive-Jason.Portmaster'
$updates = UniGet 'package', 'updates', '--manager', 'installer'
Check 'update is offered' ($updates -match [regex]::Escape("`"newVersion`": `"$Version`""))
$null = UniGet 'package', 'update', '--manager', 'installer', '--id', $id
Check 'update succeeds' ($LASTEXITCODE -eq 0)
$status = ServiceStatus
Check 'service was started' ($status -in 'Running', 'StartPending') $status
Check 'service runs' ((WaitForService) -eq 'Running')
Check 'core is the fork' ((CoreVersion) -eq "Portmaster $Version") (CoreVersion)
Check 'old file index is gone' (-not (Test-Path "$pm\index.json"))
Check 'deleted shortcut stays deleted' (-not (Test-Path $icon))
Check 'settings are kept' ((Get-Content "$data\config.json" -Raw) -match '"expertiseLevel":\s*"expert"')
$ui = Get-CimInstance Win32_Process -Filter "Name='portmaster.exe'"
Write-Host "App: $($ui.CommandLine)"
$installed = UniGet 'package', 'installed', '--manager', 'installer'
Check 'installed version is known' ($installed -match [regex]::Escape("`"version`": `"$Version`""))
$updates = UniGet 'package', 'updates', '--manager', 'installer'
Check 'update is not offered again' ($updates -notmatch [regex]::Escape($id))

Step 'Use the app'
$screenshots = (New-Item -ItemType Directory -Force screenshots).FullName
try { . "$PSScriptRoot\test-ui.ps1" -Screenshots $screenshots } catch { Check 'app test finishes' $false "$_ $($_.ScriptStackTrace)" }

Step 'Check that the core does not look for official updates'
Start-Sleep 30   # the official version looks 15 seconds after it started
$log = Get-Content (LatestLog).FullName
Check 'intelligence data is updated' (@($log -match 'updates/Portmaster Intel').Count -gt 0)
Check 'software is not updated' (@($log -match 'updates/Portmaster Binaries').Count -eq 0)

Step 'Go back to the official version'
InstallOfficial
Check 'core is official' ((CoreVersion) -eq "Portmaster $Base") (CoreVersion)
Check 'settings are still kept' ((Get-Content "$data\config.json" -Raw) -match '"expertiseLevel":\s*"expert"')

$server, $uni | Stop-Process -Force -ErrorAction SilentlyContinue
if ($failed) { throw "Failed: $($failed -join ', ')" }
Write-Host "`nAll checks passed."
