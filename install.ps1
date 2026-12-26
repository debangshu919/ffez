#Requires -Version 5.1

<#
.SYNOPSIS
    Install ffez on Windows from a GitHub Release.

.DESCRIPTION
    Downloads the matching Windows zip from GitHub Releases, verifies SHA256,
    copies ffez.exe into a user install directory, and adds that directory to
    the current user's PATH. If FFmpeg is missing, the script can install it
    with winget after asking, or print other install methods when winget is
    not available.

.PARAMETER Version
    Release version to install, for example 0.2.0 or v0.2.0. Defaults to the
    latest GitHub Release.

.PARAMETER InstallDir
    Directory that will receive ffez.exe. Defaults to
    %LOCALAPPDATA%\ffez\bin.

.PARAMETER Force
    Skip the FFmpeg prompt and install FFmpeg with winget when it is missing.

.EXAMPLE
    PS> .\install.ps1

.EXAMPLE
    PS> .\install.ps1 -Version 0.2.0

.EXAMPLE
    PS> .\install.ps1 -InstallDir "$env:LOCALAPPDATA\ffez\bin" -Force
#>

[CmdletBinding()]
param(
    [Parameter()]
    [string]$Version,

    [Parameter()]
    [string]$InstallDir,

    [Parameter()]
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$InformationPreference = 'Continue'

$script:RepoOwner = 'debangshu919'
$script:RepoName = 'ffez'
$script:GitHubApiRoot = "https://api.github.com/repos/$($script:RepoOwner)/$($script:RepoName)"
$script:GitHubDownloadRoot = "https://github.com/$($script:RepoOwner)/$($script:RepoName)/releases/download"
$script:UserAgent = 'ffez-windows-installer'

function Test-UseColor {
    if ($env:CI -eq 'true') {
        return $false
    }

    if (-not [string]::IsNullOrWhiteSpace($env:NO_COLOR)) {
        return $false
    }

    try {
        if ($Host.UI -and $Host.UI.RawUI) {
            return $true
        }
    }
    catch {
        return $false
    }

    return $false
}

function Write-InstallText {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Message,

        [Parameter()]
        [ConsoleColor]$Color = [ConsoleColor]::Gray,

        [Parameter()]
        [switch]$NoNewline
    )

    if (Test-UseColor) {
        if ($NoNewline) {
            Write-Host $Message -ForegroundColor $Color -NoNewline
        }
        else {
            Write-Host $Message -ForegroundColor $Color
        }
    }
    else {
        Write-Information $Message
    }
}

function Write-InstallBanner {
    Write-InstallText ''
    Write-InstallText '  ffez' -Color Cyan
    Write-InstallText '  Windows installer' -Color DarkCyan
    Write-InstallText ''
}

function Write-InstallStep {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message
    )

    if (Test-UseColor) {
        Write-Host '  -> ' -ForegroundColor DarkCyan -NoNewline
        Write-Host $Message -ForegroundColor Gray
    }
    else {
        Write-Information $Message
    }
}

function Write-InstallSuccess {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message
    )

    if (Test-UseColor) {
        Write-Host '  ok ' -ForegroundColor Green -NoNewline
        Write-Host $Message -ForegroundColor Green
    }
    else {
        Write-Information $Message
    }
}

function Write-InstallFailure {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message
    )

    if (Test-UseColor) {
        Write-Host $Message -ForegroundColor Red
    }
    else {
        Write-Information $Message
    }
}

function Test-IsWindowsHost {
    if ($PSVersionTable.PSVersion.Major -ge 6) {
        return [bool]$IsWindows
    }

    return $env:OS -eq 'Windows_NT'
}

function Enable-Tls12 {
    if ($PSVersionTable.PSVersion.Major -lt 6) {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    }
}

function Get-WindowsTarget {
    $architecture = $env:PROCESSOR_ARCHITECTURE
    if (-not [string]::IsNullOrWhiteSpace($env:PROCESSOR_ARCHITEW6432)) {
        $architecture = $env:PROCESSOR_ARCHITEW6432
    }

    switch ($architecture) {
        'AMD64' { return 'x86_64-pc-windows-msvc' }
        'ARM64' { return 'aarch64-pc-windows-msvc' }
        default {
            throw "Unsupported CPU architecture '$architecture'. ffez Windows builds are available for x86_64 and ARM64."
        }
    }
}

function Get-NormalizedTag {
    param(
        [Parameter()]
        [string]$RequestedVersion
    )

    if ([string]::IsNullOrWhiteSpace($RequestedVersion)) {
        return $null
    }

    $trimmed = $RequestedVersion.Trim()
    if ($trimmed.StartsWith('v')) {
        return $trimmed
    }

    return "v$trimmed"
}

function Invoke-GitHubJson {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Uri
    )

    $headers = @{
        'User-Agent' = $script:UserAgent
        'Accept'     = 'application/vnd.github+json'
    }

    $token = $env:GITHUB_TOKEN
    if ([string]::IsNullOrWhiteSpace($token)) {
        $token = $env:GH_TOKEN
    }
    if (-not [string]::IsNullOrWhiteSpace($token)) {
        $headers['Authorization'] = "Bearer $token"
    }

    try {
        return Invoke-RestMethod -Uri $Uri -Headers $headers
    }
    catch {
        throw "Could not read GitHub release metadata from $Uri. $($_.Exception.Message)"
    }
}

function Get-ReleaseTag {
    param(
        [Parameter()]
        [string]$RequestedVersion
    )

    $normalized = Get-NormalizedTag -RequestedVersion $RequestedVersion
    if ($null -eq $normalized) {
        Write-Verbose 'Resolving the latest GitHub Release.'
        $release = Invoke-GitHubJson -Uri "$($script:GitHubApiRoot)/releases/latest"
    }
    else {
        Write-Verbose "Resolving GitHub Release $normalized."
        $release = Invoke-GitHubJson -Uri "$($script:GitHubApiRoot)/releases/tags/$normalized"
    }

    if ($null -eq $release -or [string]::IsNullOrWhiteSpace($release.tag_name)) {
        throw 'GitHub did not return a release tag.'
    }

    return [string]$release.tag_name
}

function Save-RemoteFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Uri,

        [Parameter(Mandatory = $true)]
        [string]$Destination
    )

    $previousProgress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        Invoke-WebRequest -Uri $Uri -OutFile $Destination -Headers @{ 'User-Agent' = $script:UserAgent } -UseBasicParsing
    }
    catch {
        throw "Download failed: $Uri. $($_.Exception.Message)"
    }
    finally {
        $ProgressPreference = $previousProgress
    }

    if (-not (Test-Path -LiteralPath $Destination)) {
        throw "Download did not create $Destination."
    }
}

function Get-ExpectedSha256 {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ChecksumFile,

        [Parameter(Mandatory = $true)]
        [string]$AssetName
    )

    $lines = Get-Content -LiteralPath $ChecksumFile
    foreach ($line in $lines) {
        if ([string]::IsNullOrWhiteSpace($line)) {
            continue
        }

        $parts = $line.Trim() -split '\s+', 2
        if ($parts.Count -lt 2) {
            continue
        }

        $hash = $parts[0].Trim()
        $name = $parts[1].Trim().TrimStart('*')
        if ($name -eq $AssetName) {
            if ($hash -notmatch '^[A-Fa-f0-9]{64}$') {
                throw "SHA256SUMS.txt has an invalid hash for $AssetName."
            }

            return $hash.ToLowerInvariant()
        }
    }

    throw "SHA256SUMS.txt does not contain an entry for $AssetName."
}

function Assert-FileSha256 {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$ExpectedHash
    )

    $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $ExpectedHash.ToLowerInvariant()) {
        throw "SHA256 mismatch for $(Split-Path -Leaf $Path). Expected $ExpectedHash, got $actual."
    }
}

function Get-ExtractedBinary {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExtractRoot
    )

    $binary = Get-ChildItem -LiteralPath $ExtractRoot -Filter 'ffez.exe' -Recurse -File |
        Select-Object -First 1

    if ($null -eq $binary) {
        throw 'The release zip did not contain ffez.exe.'
    }

    return $binary.FullName
}

function Get-DefaultInstallDir {
    return Join-Path (Join-Path $env:LOCALAPPDATA 'ffez') 'bin'
}

function Resolve-InstallDirectory {
    param(
        [Parameter()]
        [string]$RequestedDir
    )

    if ([string]::IsNullOrWhiteSpace($RequestedDir)) {
        return Get-DefaultInstallDir
    }

    return [System.IO.Path]::GetFullPath($RequestedDir)
}

function Test-PathEntry {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PathValue,

        [Parameter(Mandatory = $true)]
        [string]$Directory
    )

    if ([string]::IsNullOrWhiteSpace($PathValue)) {
        return $false
    }

    $wanted = [System.IO.Path]::GetFullPath($Directory).TrimEnd('\')
    foreach ($entry in $PathValue.Split(';')) {
        if ([string]::IsNullOrWhiteSpace($entry)) {
            continue
        }

        try {
            $existing = [System.IO.Path]::GetFullPath($entry.Trim()).TrimEnd('\')
        }
        catch {
            $existing = $entry.Trim().TrimEnd('\')
        }

        if ($existing -ieq $wanted) {
            return $true
        }
    }

    return $false
}

function Add-UserPathDirectory {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Directory
    )

    $normalized = [System.IO.Path]::GetFullPath($Directory).TrimEnd('\')
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')

    if (Test-PathEntry -PathValue $userPath -Directory $normalized) {
        return $false
    }

    if ([string]::IsNullOrWhiteSpace($userPath)) {
        $updated = $normalized
    }
    else {
        $updated = $userPath.TrimEnd(';') + ';' + $normalized
    }

    [Environment]::SetEnvironmentVariable('Path', $updated, 'User')
    return $true
}

function Get-EnvironmentPath {
    $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    return (@($machinePath, $userPath) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join ';'
}

function Test-CommandAvailable {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    return $null -ne (Get-Command -Name $Name -ErrorAction SilentlyContinue)
}

function Test-FfmpegReady {
    return (Test-CommandAvailable -Name 'ffmpeg') -and (Test-CommandAvailable -Name 'ffprobe')
}

function Write-FfmpegFallback {
    Write-Warning 'ffez needs ffmpeg and ffprobe on PATH.'
    Write-InstallText '  Install FFmpeg with one of these methods:' -Color Yellow
    if (Test-UseColor) {
        Write-Host '    Chocolatey: ' -ForegroundColor DarkYellow -NoNewline
        Write-Host 'choco install ffmpeg' -ForegroundColor White
        Write-Host '    Scoop:      ' -ForegroundColor DarkYellow -NoNewline
        Write-Host 'scoop install ffmpeg' -ForegroundColor White
        Write-Host '    Manual:     ' -ForegroundColor DarkYellow -NoNewline
        Write-Host 'https://www.gyan.dev/ffmpeg/builds/' -ForegroundColor Cyan
        Write-InstallText '                extract it, then add the folder that contains ffmpeg.exe and ffprobe.exe to PATH.' -Color DarkGray
    }
    else {
        Write-Information '  Chocolatey: choco install ffmpeg'
        Write-Information '  Scoop:      scoop install ffmpeg'
        Write-Information '  Manual:     download a Windows build from https://www.gyan.dev/ffmpeg/builds/'
        Write-Information '              extract it, then add the folder that contains ffmpeg.exe and ffprobe.exe to PATH.'
    }
}

function Test-CanPrompt {
    if ($env:CI -eq 'true') {
        return $false
    }

    if (-not [Environment]::UserInteractive) {
        return $false
    }

    try {
        if ([Console]::IsInputRedirected) {
            return $false
        }
    }
    catch {
        return $false
    }

    return $true
}

function Read-YesNo {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Prompt
    )

    if (-not (Test-CanPrompt)) {
        return $false
    }

    try {
        $answer = Read-Host $Prompt
    }
    catch {
        return $false
    }

    if ([string]::IsNullOrWhiteSpace($answer)) {
        return $true
    }

    $normalized = $answer.Trim()
    if ($normalized -match '^(n|no)$') {
        return $false
    }

    return $normalized -match '^(y|yes)$'
}

function Install-FfmpegWithWinget {
    Write-InstallStep 'Installing FFmpeg with winget...'
    & winget install --id Gyan.FFmpeg -e --accept-package-agreements --accept-source-agreements --disable-interactivity
    $exitCode = $LASTEXITCODE

    # 0x8A15002B means the package is already installed.
    $alreadyInstalled = -1978335189
    if ($exitCode -ne 0 -and $exitCode -ne $alreadyInstalled) {
        throw "winget failed with exit code $exitCode."
    }

    $env:Path = Get-EnvironmentPath
}

function Install-FfmpegIfNeeded {
    param(
        [Parameter()]
        [switch]$SkipPrompt
    )

    $env:Path = Get-EnvironmentPath
    if (Test-FfmpegReady) {
        Write-InstallSuccess 'FFmpeg and ffprobe are already on PATH.'
        return
    }

    $hasWinget = Test-CommandAvailable -Name 'winget'
    if (-not $hasWinget) {
        Write-FfmpegFallback
        return
    }

    $shouldInstall = [bool]$SkipPrompt
    if (-not $shouldInstall) {
        $shouldInstall = Read-YesNo -Prompt 'FFmpeg was not found. Install it with winget? [Y/n]'
    }

    if (-not $shouldInstall) {
        Write-FfmpegFallback
        return
    }

    try {
        Install-FfmpegWithWinget
    }
    catch {
        Write-Warning $_.Exception.Message
        Write-FfmpegFallback
        return
    }

    if (Test-FfmpegReady) {
        Write-InstallSuccess 'FFmpeg and ffprobe are now available.'
    }
    else {
        Write-Warning 'winget finished, but ffmpeg or ffprobe is still missing from PATH. Open a new terminal, or use another install method.'
        Write-FfmpegFallback
    }
}

$tempRoot = $null
$pathUpdated = $false

try {
    if (-not (Test-IsWindowsHost)) {
        throw 'This installer only supports Windows.'
    }

    Enable-Tls12

    $target = Get-WindowsTarget
    $resolvedInstallDir = Resolve-InstallDirectory -RequestedDir $InstallDir
    $tag = Get-ReleaseTag -RequestedVersion $Version
    $assetName = "ffez-$tag-$target.zip"
    $downloadRoot = "$($script:GitHubDownloadRoot)/$tag"
    $zipUri = "$downloadRoot/$assetName"
    $checksumUri = "$downloadRoot/SHA256SUMS.txt"

    Write-InstallBanner
    Write-InstallStep "Installing ffez $tag for $target"

    $tempRoot = Join-Path $env:TEMP ("ffez-install-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tempRoot | Out-Null

    $zipPath = Join-Path $tempRoot $assetName
    $checksumPath = Join-Path $tempRoot 'SHA256SUMS.txt'
    $extractRoot = Join-Path $tempRoot 'extract'

    Write-InstallStep "Downloading $assetName"
    Save-RemoteFile -Uri $zipUri -Destination $zipPath
    Save-RemoteFile -Uri $checksumUri -Destination $checksumPath

    Write-InstallStep 'Verifying SHA256 checksum'
    $expectedHash = Get-ExpectedSha256 -ChecksumFile $checksumPath -AssetName $assetName
    Assert-FileSha256 -Path $zipPath -ExpectedHash $expectedHash
    Write-InstallSuccess 'SHA256 checksum matched'

    Write-InstallStep 'Extracting ffez.exe'
    New-Item -ItemType Directory -Path $extractRoot | Out-Null
    Expand-Archive -LiteralPath $zipPath -DestinationPath $extractRoot -Force
    $binaryPath = Get-ExtractedBinary -ExtractRoot $extractRoot

    if (-not (Test-Path -LiteralPath $resolvedInstallDir)) {
        New-Item -ItemType Directory -Path $resolvedInstallDir | Out-Null
    }

    $destinationBinary = Join-Path $resolvedInstallDir 'ffez.exe'
    Copy-Item -LiteralPath $binaryPath -Destination $destinationBinary -Force
    Write-InstallSuccess "Installed $destinationBinary"

    $pathUpdated = Add-UserPathDirectory -Directory $resolvedInstallDir
    $env:Path = Get-EnvironmentPath
    if ($pathUpdated) {
        Write-InstallSuccess "Added $resolvedInstallDir to the user PATH."
    }
    else {
        Write-InstallStep "$resolvedInstallDir is already on the user PATH."
    }

    Install-FfmpegIfNeeded -SkipPrompt:$Force

    $installed = Join-Path $resolvedInstallDir 'ffez.exe'
    Write-InstallStep 'Installed version:'
    if (Test-UseColor) {
        Write-Host '     ' -NoNewline
    }
    & $installed --version
    if ($LASTEXITCODE -ne 0) {
        throw "ffez --version failed with exit code $LASTEXITCODE."
    }

    if ($pathUpdated) {
        Write-InstallStep 'Open a new terminal so other windows pick up the PATH change.'
    }

    Write-InstallSuccess 'ffez is ready.'
    Write-InstallText '     Run: ffez --help' -Color Cyan
    Write-InstallText ''
    exit 0
}
catch {
    Write-InstallFailure "Install failed: $($_.Exception.Message)"
    exit 1
}
finally {
    if (-not [string]::IsNullOrWhiteSpace($tempRoot) -and (Test-Path -LiteralPath $tempRoot)) {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
