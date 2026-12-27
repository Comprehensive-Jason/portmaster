# Writes the index.json that lets UniGetUI offer the installer in this folder as an update.
# Format: https://github.com/Devolutions/UniGetUI/blob/main/docs/WINDOWS_INSTALLER_FEEDS.md
param(
    [Parameter(Mandatory)][string]$Folder,
    [Parameter(Mandatory)][string]$Installer,
    [Parameter(Mandatory)][string]$Version
)
$ErrorActionPreference = 'Stop'
$file = Get-Item (Join-Path $Folder $Installer)
[ordered]@{
    version         = 1
    packages        = @()
    windowsPackages = @(
        [ordered]@{
            id            = 'Comprehensive-Jason.Portmaster'
            name          = 'Portmaster (fork)'
            version       = $Version
            file          = $file.Name
            sha256        = (Get-FileHash $file -Algorithm SHA256).Hash.ToLowerInvariant()
            size          = $file.Length
            architectures = @('x64')
            icon          = 'portmaster.png'
            windows       = [ordered]@{
                installer          = 'nsis'
                uninstallKey       = 'Portmaster'
                # Silent, then start the app in the tray again, as Windows does at sign-in.
                installArguments   = '/S /R /ARGS --with-prompts --with-notifications --background'
                uninstallArguments = '/S'
                scope              = 'machine'
            }
        }
    )
} | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $Folder 'index.json') -Encoding utf8NoBOM
