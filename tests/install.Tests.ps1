#Requires -Version 5.1

Describe 'install.ps1' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'install.Helpers.ps1')

        if (-not (Test-Path -LiteralPath $script:Installer)) {
            throw "Installer not found: $($script:Installer)"
        }

        $script:OriginalUserPath = Get-RegistryPath -Scope 'User'
        $script:OriginalMachinePath = Get-RegistryPath -Scope 'Machine'
        $script:WorkRoot = Join-Path $env:TEMP ("ffez-install-tests-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:WorkRoot | Out-Null
    }

    AfterAll {
        . (Join-Path $PSScriptRoot 'install.Helpers.ps1')
        Restore-TestPath -UserPath $script:OriginalUserPath -MachinePath $script:OriginalMachinePath

        if (-not [string]::IsNullOrWhiteSpace($script:WorkRoot) -and (Test-Path -LiteralPath $script:WorkRoot)) {
            Remove-Item -LiteralPath $script:WorkRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'fails for an unknown version and does not install a binary' -Tag 'core' {
        . (Join-Path $PSScriptRoot 'install.Helpers.ps1')
        $installDir = Join-Path $script:WorkRoot 'unknown-version'
        $result = Invoke-FfezInstaller -InstallerArgs @('-Version', '9.9.9', '-InstallDir', $installDir) -ExpectFailure

        $result.Output | Should -Match 'Install failed:'
        Test-Path -LiteralPath (Join-Path $installDir 'ffez.exe') | Should -Be $false
    }

    It 'installs the latest release into a custom directory' -Tag 'core' {
        . (Join-Path $PSScriptRoot 'install.Helpers.ps1')
        $installDir = Join-Path $script:WorkRoot 'latest'
        $result = Invoke-FfezInstaller -InstallerArgs @('-InstallDir', $installDir)
        $binary = Join-Path $installDir 'ffez.exe'

        $result.Output | Should -Match 'Installing ffez v'
        Test-Path -LiteralPath $binary | Should -Be $true
        (& $binary --version) | Should -Match '^ffez '
        Get-PathEntryCount -Directory $installDir | Should -Be 1
    }

    It 'accepts a pinned version without a v prefix' -Tag 'core' {
        . (Join-Path $PSScriptRoot 'install.Helpers.ps1')
        $installDir = Join-Path $script:WorkRoot 'pinned-plain'
        $null = Invoke-FfezInstaller -InstallerArgs @('-Version', $script:PinnedVersion, '-InstallDir', $installDir)
        $binary = Join-Path $installDir 'ffez.exe'

        (& $binary --version) | Should -Match ("ffez " + [regex]::Escape($script:PinnedVersion))
    }

    It 'accepts a pinned version with a v prefix' -Tag 'core' {
        . (Join-Path $PSScriptRoot 'install.Helpers.ps1')
        $installDir = Join-Path $script:WorkRoot 'pinned-tag'
        $null = Invoke-FfezInstaller -InstallerArgs @('-Version', "v$($script:PinnedVersion)", '-InstallDir', $installDir)
        $binary = Join-Path $installDir 'ffez.exe'

        (& $binary --version) | Should -Match ("ffez " + [regex]::Escape($script:PinnedVersion))
    }

    It 'reinstalls into the same directory without duplicating PATH' -Tag 'core' {
        . (Join-Path $PSScriptRoot 'install.Helpers.ps1')
        $installDir = Join-Path $script:WorkRoot 'reinstall'
        $null = Invoke-FfezInstaller -InstallerArgs @('-Version', $script:PinnedVersion, '-InstallDir', $installDir)
        $second = Invoke-FfezInstaller -InstallerArgs @('-Version', $script:PinnedVersion, '-InstallDir', $installDir)

        $second.Output | Should -Match 'already on the user PATH'
        Get-PathEntryCount -Directory $installDir | Should -Be 1
        Test-Path -LiteralPath (Join-Path $installDir 'ffez.exe') | Should -Be $true
    }

    It 'installs into the default user directory when InstallDir is omitted' -Tag 'core' {
        . (Join-Path $PSScriptRoot 'install.Helpers.ps1')
        $defaultDir = Join-Path (Join-Path $env:LOCALAPPDATA 'ffez') 'bin'
        $null = Invoke-FfezInstaller -InstallerArgs @('-Version', $script:PinnedVersion)

        Test-Path -LiteralPath (Join-Path $defaultDir 'ffez.exe') | Should -Be $true
        Get-PathEntryCount -Directory $defaultDir | Should -Be 1
    }

    It 'skips FFmpeg setup when ffmpeg and ffprobe are already on PATH' -Tag 'core' {
        . (Join-Path $PSScriptRoot 'install.Helpers.ps1')
        $toolDir = Join-Path $script:WorkRoot 'fake-ffmpeg'
        New-Item -ItemType Directory -Path $toolDir | Out-Null
        Set-Content -LiteralPath (Join-Path $toolDir 'ffmpeg.exe') -Value 'fake' -Encoding ASCII
        Set-Content -LiteralPath (Join-Path $toolDir 'ffprobe.exe') -Value 'fake' -Encoding ASCII
        Add-UserPathDirectoryForTest -Directory $toolDir

        $installDir = Join-Path $script:WorkRoot 'ffmpeg-present'
        $result = Invoke-FfezInstaller -InstallerArgs @('-Version', $script:PinnedVersion, '-InstallDir', $installDir)

        $result.Output | Should -Match 'FFmpeg and ffprobe are already on PATH'
        $result.Output | Should -Not -Match 'choco install ffmpeg'
    }

    It 'prints other FFmpeg install methods when FFmpeg is missing in CI' -Tag 'core' {
        . (Join-Path $PSScriptRoot 'install.Helpers.ps1')
        Remove-PathDirectoriesContaining -FileNames @('ffmpeg.exe', 'ffprobe.exe')

        $installDir = Join-Path $script:WorkRoot 'ffmpeg-missing'
        $result = Invoke-FfezInstaller -InstallerArgs @('-Version', $script:PinnedVersion, '-InstallDir', $installDir)

        Test-Path -LiteralPath (Join-Path $installDir 'ffez.exe') | Should -Be $true
        $result.Output | Should -Match 'ffez needs ffmpeg and ffprobe on PATH'
        $result.Output | Should -Match 'choco install ffmpeg'
        $result.Output | Should -Match 'scoop install ffmpeg'
        $result.Output | Should -Match 'https://www.gyan.dev/ffmpeg/builds/'
    }

    It 'prints other FFmpeg install methods when winget is missing' -Tag 'core' {
        . (Join-Path $PSScriptRoot 'install.Helpers.ps1')
        Remove-PathDirectoriesContaining -FileNames @('ffmpeg.exe', 'ffprobe.exe', 'winget.exe')

        $installDir = Join-Path $script:WorkRoot 'winget-missing'
        $result = Invoke-FfezInstaller -InstallerArgs @('-Version', $script:PinnedVersion, '-InstallDir', $installDir)

        Test-Path -LiteralPath (Join-Path $installDir 'ffez.exe') | Should -Be $true
        $result.Output | Should -Match 'choco install ffmpeg'
        $result.Output | Should -Match 'scoop install ffmpeg'
        $result.Output | Should -Match 'https://www.gyan.dev/ffmpeg/builds/'
        $result.Output | Should -Not -Match 'Installing FFmpeg with winget'
    }
}

Describe 'install.ps1 Force FFmpeg' {
    BeforeAll {
        . (Join-Path $PSScriptRoot 'install.Helpers.ps1')
        $script:OriginalUserPath = Get-RegistryPath -Scope 'User'
        $script:OriginalMachinePath = Get-RegistryPath -Scope 'Machine'
        $script:WorkRoot = Join-Path $env:TEMP ("ffez-install-force-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:WorkRoot | Out-Null
    }

    AfterAll {
        . (Join-Path $PSScriptRoot 'install.Helpers.ps1')
        Restore-TestPath -UserPath $script:OriginalUserPath -MachinePath $script:OriginalMachinePath

        if (-not [string]::IsNullOrWhiteSpace($script:WorkRoot) -and (Test-Path -LiteralPath $script:WorkRoot)) {
            Remove-Item -LiteralPath $script:WorkRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'installs FFmpeg with winget when -Force is set and FFmpeg is missing' -Tag 'force' {
        . (Join-Path $PSScriptRoot 'install.Helpers.ps1')
        if (-not (Get-Command -Name 'winget' -ErrorAction SilentlyContinue)) {
            Set-ItResult -Skipped -Because 'winget is not available on this runner'
            return
        }

        Remove-PathDirectoriesContaining -FileNames @('ffmpeg.exe', 'ffprobe.exe')
        $installDir = Join-Path $script:WorkRoot 'ffmpeg-force'
        $result = Invoke-FfezInstaller -InstallerArgs @('-Version', $script:PinnedVersion, '-InstallDir', $installDir, '-Force')

        $result.Output | Should -Match 'Installing FFmpeg with winget'
        Test-Path -LiteralPath (Join-Path $installDir 'ffez.exe') | Should -Be $true

        $machinePath = Get-RegistryPath -Scope 'Machine'
        $userPath = Get-RegistryPath -Scope 'User'
        $env:Path = (@($machinePath, $userPath) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join ';'

        Get-Command -Name 'ffmpeg' -ErrorAction SilentlyContinue | Should -Not -BeNullOrEmpty
        Get-Command -Name 'ffprobe' -ErrorAction SilentlyContinue | Should -Not -BeNullOrEmpty
    }
}
