<#
.SYNOPSIS
Install the runnerpool command on Windows (amd64).

.DESCRIPTION
Downloads SHA256SUMS.txt and the matching release zip, checks the SHA-256, and
only then installs into %LOCALAPPDATA%\Runnerpool\bin and adds that folder to
the user PATH. No administrator rights needed. Works in Windows PowerShell 5.1.

.EXAMPLE
.\install.ps1 -DryRun

.EXAMPLE
.\install.ps1 -Version v0.2.0
#>
[CmdletBinding()]
param(
    [switch]$DryRun,
    [string]$Version = '',
    [string]$InstallDir = '',
    [string]$BaseUrl = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Add-UserPath([string]$Folder) {
    # Read the raw value so entries like %USERPROFILE%\bin stay unexpanded.
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    try {
        $current = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $parts = @($current -split ';' | Where-Object { $_ -ne '' })
        if ($parts | Where-Object { $_.TrimEnd('\') -ieq $Folder.TrimEnd('\') }) {
            return
        }
        $key.SetValue('Path', ((@($parts) + $Folder) -join ';'), [Microsoft.Win32.RegistryValueKind]::ExpandString)
    }
    finally {
        $key.Close()
    }
    # Setting and removing any user variable tells running programs to re-read the environment.
    [Environment]::SetEnvironmentVariable('RUNNERPOOL_PATH_REFRESH', '1', 'User')
    [Environment]::SetEnvironmentVariable('RUNNERPOOL_PATH_REFRESH', $null, 'User')
    Write-Host "Added $Folder to your PATH. Open a new terminal to use it."
}

$arch = $env:PROCESSOR_ARCHITEW6432
if (-not $arch) { $arch = $env:PROCESSOR_ARCHITECTURE }
if ($arch -ne 'AMD64') {
    throw "install.ps1: unsupported processor '$arch'; only amd64 is released for Windows"
}

$tag = ''
if ($Version) {
    $tag = 'v' + ($Version -replace '^v', '')
    if ($tag -notmatch '^v[0-9A-Za-z.\-]+$') { throw "install.ps1: invalid version '$Version'" }
}

if (-not $BaseUrl) { $BaseUrl = $env:RUNNERPOOL_RELEASE_BASE_URL }
if (-not $BaseUrl) {
    $releases = 'https://github.com/consolelabs/runnerpool/releases'
    if ($tag) { $BaseUrl = "$releases/download/$tag" } else { $BaseUrl = "$releases/latest/download" }
}
$BaseUrl = $BaseUrl.TrimEnd('/')
if ($BaseUrl -notmatch '^(https://|http://(127\.0\.0\.1|localhost):)') {
    throw "install.ps1: refusing a download address that is not https: $BaseUrl"
}

if (-not $InstallDir) { $InstallDir = $env:RUNNERPOOL_INSTALL_DIR }
if (-not $InstallDir) { $InstallDir = Join-Path $env:LOCALAPPDATA 'Runnerpool\bin' }
$InstallDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($InstallDir)
$target = Join-Path $InstallDir 'runnerpool.exe'

$shownVersion = 'latest'
if ($tag) { $shownVersion = $tag }
Write-Host "System:      Windows (windows/amd64)"
Write-Host "Download:    $BaseUrl"
Write-Host "Version:     $shownVersion"
Write-Host "Install to:  $target"
if ($DryRun) {
    Write-Host 'Dry run: nothing was downloaded or written.'
    return
}

[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('runnerpool-install-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    $sums = Join-Path $tmp 'SHA256SUMS.txt'
    Invoke-WebRequest -UseBasicParsing -Uri "$BaseUrl/SHA256SUMS.txt" -OutFile $sums

    $pattern = '^runnerpool_[0-9A-Za-z.\-]+_windows_amd64\.zip$'
    if ($tag) { $pattern = '^' + [regex]::Escape("runnerpool_$($tag.Substring(1))_windows_amd64.zip") + '$' }
    $found = @(
        foreach ($line in Get-Content -LiteralPath $sums) {
            $fields = @($line.Trim() -split '\s+')
            if ($fields.Count -eq 2 -and $fields[1].TrimStart('*') -match $pattern) {
                [pscustomobject]@{ Hash = $fields[0]; Name = $fields[1].TrimStart('*') }
            }
        }
    )
    if ($found.Count -ne 1) {
        throw "install.ps1: SHA256SUMS.txt lists $($found.Count) archives for windows/amd64, need exactly one"
    }
    $asset = $found[0]

    $zip = Join-Path $tmp $asset.Name
    Invoke-WebRequest -UseBasicParsing -Uri "$BaseUrl/$($asset.Name)" -OutFile $zip
    $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash
    if ($actual -ine $asset.Hash) {
        throw "install.ps1: CHECKSUM MISMATCH for $($asset.Name): expected $($asset.Hash), got $actual. Nothing was installed."
    }
    Write-Host "Checksum:    OK ($($asset.Name))"

    $unpacked = Join-Path $tmp 'unpacked'
    Expand-Archive -LiteralPath $zip -DestinationPath $unpacked
    $binary = Join-Path $unpacked 'runnerpool.exe'
    if (-not (Test-Path -LiteralPath $binary -PathType Leaf)) {
        throw 'install.ps1: the archive holds no runnerpool.exe'
    }

    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
    Copy-Item -LiteralPath $binary -Destination $target -Force
    Write-Host "Installed:   $target"
    Add-UserPath $InstallDir
    Write-Host 'Next:        runnerpool init, then runnerpool up'
}
finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
