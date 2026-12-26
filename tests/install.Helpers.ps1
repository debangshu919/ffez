#Requires -Version 5.1

$script:RepoRoot = Split-Path -Parent $PSScriptRoot
$script:Installer = Join-Path $script:RepoRoot 'install.ps1'
$script:PinnedVersion = '0.2.0'

function Get-InstallerShell {
    if ($env:FFEZ_INSTALL_SHELL -eq 'powershell') {
        return 'powershell.exe'
    }

    if ($PSVersionTable.PSVersion.Major -ge 6) {
        return 'pwsh'
    }

    return 'powershell.exe'
}

function Invoke-FfezInstaller {
    param(
        [Parameter()]
        [string[]]$InstallerArgs = @(),

        [Parameter()]
        [switch]$ExpectFailure
    )

    $shell = Get-InstallerShell
    $argList = @(
        '-NoProfile',
        '-ExecutionPolicy', 'Bypass',
        '-File', $script:Installer
    ) + $InstallerArgs

    $output = & $shell @argList *>&1 | ForEach-Object { "$_" } | Out-String
    $exitCode = $LASTEXITCODE

    if ($ExpectFailure) {
        if ($exitCode -eq 0) {
            throw "Installer succeeded but a failure was expected.`n$output"
        }
    }
    elseif ($exitCode -ne 0) {
        throw "Installer failed with exit code $exitCode.`n$output"
    }

    return [pscustomobject]@{
        ExitCode = $exitCode
        Output   = $output
    }
}

function Get-PathEntryCount {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Directory
    )

    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if ([string]::IsNullOrWhiteSpace($userPath)) {
        return 0
    }

    $wanted = [System.IO.Path]::GetFullPath($Directory).TrimEnd('\')
    $count = 0
    foreach ($entry in @($userPath.Split(';') | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
        try {
            $existing = [System.IO.Path]::GetFullPath($entry.Trim()).TrimEnd('\')
        }
        catch {
            $existing = $entry.Trim().TrimEnd('\')
        }

        if ($existing -ieq $wanted) {
            $count++
        }
    }

    return $count
}

function Get-RegistryPath {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('User', 'Machine')]
        [string]$Scope
    )

    return [Environment]::GetEnvironmentVariable('Path', $Scope)
}

function Set-RegistryPath {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('User', 'Machine')]
        [string]$Scope,

        [Parameter()]
        [string]$Value
    )

    if ($PSCmdlet.ShouldProcess("$Scope PATH", 'Set')) {
        [Environment]::SetEnvironmentVariable('Path', $Value, $Scope)
    }
}

function Remove-PathDirectoriesContaining {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$FileNames
    )

    if (-not $PSCmdlet.ShouldProcess('User and Machine PATH', 'Remove matching directories')) {
        return
    }

    foreach ($scope in @('User', 'Machine')) {
        $current = Get-RegistryPath -Scope $scope
        if ([string]::IsNullOrWhiteSpace($current)) {
            continue
        }

        $kept = foreach ($entry in $current.Split(';')) {
            if ([string]::IsNullOrWhiteSpace($entry)) {
                continue
            }

            $containsTarget = $false
            foreach ($fileName in $FileNames) {
                $candidate = Join-Path $entry.Trim() $fileName
                if (Test-Path -LiteralPath $candidate) {
                    $containsTarget = $true
                    break
                }
            }

            if (-not $containsTarget) {
                $entry
            }
        }

        $updated = (($kept | Where-Object { $_ }) -join ';')
        if ($updated -ne $current) {
            if ($scope -eq 'Machine' -and -not (Test-CanWriteMachinePath)) {
                throw 'Removing tools from the machine PATH requires administrator rights.'
            }

            Set-RegistryPath -Scope $scope -Value $updated
        }
    }

    $machinePath = Get-RegistryPath -Scope 'Machine'
    $userPath = Get-RegistryPath -Scope 'User'
    $env:Path = (@($machinePath, $userPath) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join ';'
}

function Test-CanWriteMachinePath {
    try {
        $current = [Environment]::GetEnvironmentVariable('Path', 'Machine')
        [Environment]::SetEnvironmentVariable('Path', $current, 'Machine')
        return $true
    }
    catch {
        return $false
    }
}

function Restore-TestPath {
    param(
        [Parameter()]
        [string]$UserPath,

        [Parameter()]
        [string]$MachinePath
    )

    Set-RegistryPath -Scope 'User' -Value $UserPath
    if (Test-CanWriteMachinePath) {
        Set-RegistryPath -Scope 'Machine' -Value $MachinePath
    }
}

function Add-UserPathDirectoryForTest {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Directory
    )

    if (-not $PSCmdlet.ShouldProcess($Directory, 'Add to user PATH')) {
        return
    }

    $current = Get-RegistryPath -Scope 'User'
    if ([string]::IsNullOrWhiteSpace($current)) {
        Set-RegistryPath -Scope 'User' -Value $Directory
    }
    else {
        Set-RegistryPath -Scope 'User' -Value ($current.TrimEnd(';') + ';' + $Directory)
    }

    $machinePath = Get-RegistryPath -Scope 'Machine'
    $userPath = Get-RegistryPath -Scope 'User'
    $env:Path = (@($machinePath, $userPath) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join ';'
}
