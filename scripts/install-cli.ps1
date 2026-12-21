[CmdletBinding()]
param(
    [string]$Version = $(if ($env:VERSION) { $env:VERSION } else { "latest" }),
    [string]$InstallDir = $env:INSTALL_DIR
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$repo = if ($env:GITHUB_REPO) { $env:GITHUB_REPO } else { "wuji-technology/wuji-cli" }
$headers = @{ "User-Agent" = "wuji-cli-installer" }
$lock = $null
$tempDir = $null
$pending = $null
$backup = $null

function Write-Info([string]$Message) {
    Write-Host "[INFO] $Message" -ForegroundColor Cyan
}

function Write-Success([string]$Message) {
    Write-Host "[SUCCESS] $Message" -ForegroundColor Green
}

function Write-Warn([string]$Message) {
    Write-Host "[WARN] $Message" -ForegroundColor Yellow
}

function Prompt-YesNo([string]$Prompt) {
    # CI 或非交互环境下直接默认返回 $false（静默跳过）
    if ([Console]::IsInputRedirected) {
        return $false
    }
    Write-Host "[INFO] $Prompt [Y/n] " -NoNewline -ForegroundColor Cyan
    $reply = [Console]::ReadLine()
    if ($null -eq $reply) { return $false }
    $reply = $reply.Trim()
    if ($reply -match '^(n|no)$') { return $false }
    return $true
}

function Install-Skills([string]$Repo, [string]$Version) {
    $scriptUrl = "https://raw.githubusercontent.com/$Repo/main/scripts/install-skills.ps1"
    $skillsScript = Join-Path ([IO.Path]::GetTempPath()) ("wuji-skills-" + [Guid]::NewGuid().ToString("N") + ".ps1")
    try {
        $params = @{"Repo" = $Repo}
        if ($Version) { $params["Version"] = $Version }
        # 脚本是下载文件，不交给 Windows PowerShell 5.1 的网页解析器处理。
        Invoke-WebRequest -UseBasicParsing -Uri $scriptUrl -OutFile $skillsScript -ErrorAction Stop
        if ((Get-Item -LiteralPath $skillsScript).Length -eq 0) {
            throw 'Downloaded Skills installer is empty.'
        }
        # 与公开安装入口一样按命令执行，不要求系统允许执行 .ps1 文件。
        $source = [IO.File]::ReadAllText($skillsScript, [Text.Encoding]::UTF8)
        & ([scriptblock]::Create($source)) @params
    } catch {
        Write-Warn "Skills installation failed, skipping: $_"
    } finally {
        Remove-Item -LiteralPath $skillsScript -Force -ErrorAction SilentlyContinue
    }
}

function Add-ToUserPath([string]$Directory) {
    $normalized = [IO.Path]::GetFullPath($Directory).TrimEnd('\')
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $entries = @($userPath -split ';' | Where-Object { $_ })
    $exists = $entries | Where-Object {
        [string]::Equals(
            [IO.Path]::GetFullPath($_).TrimEnd('\'),
            $normalized,
            [StringComparison]::OrdinalIgnoreCase
        )
    }

    if (-not $exists) {
        $newPath = if ($userPath) { "$userPath;$Directory" } else { $Directory }
        [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
        Write-Info "Added $Directory to the user PATH."
    }

    $sessionEntries = @($env:Path -split ';' | Where-Object { $_ })
    $inSession = $sessionEntries | Where-Object {
        [string]::Equals(
            [IO.Path]::GetFullPath($_).TrimEnd('\'),
            $normalized,
            [StringComparison]::OrdinalIgnoreCase
        )
    }
    if (-not $inSession) {
        $env:Path = "$Directory;$env:Path"
    }
}

function Get-ReleaseChecksums([string]$Version) {
    $releaseBase = "https://github.com/$repo/releases"
    $sumsUrl = if ($Version -ceq 'latest') {
        "$releaseBase/latest/download/SHA256SUMS"
    } else {
        "$releaseBase/download/v$Version/SHA256SUMS"
    }
    Write-Info "Resolving WUJI CLI $Version..."
    try {
        $sums = (Invoke-WebRequest -UseBasicParsing -Uri $sumsUrl -Headers $headers).Content
    } catch {
        $response = $_.Exception.PSObject.Properties['Response']
        $hint = if ($response -and $response.Value -and [int]$response.Value.StatusCode -eq 404) {
            "Choose a published version with a checksum file."
        } else {
            "Check your network connection and retry."
        }
        throw "Cannot download SHA256SUMS for $Version from $repo. $hint $($_.Exception.Message)"
    }
    if ($sums -is [byte[]]) {
        return [Text.Encoding]::UTF8.GetString($sums)
    }
    return $sums
}

try {
    $skipCli = $env:WUJI_SKIP_CLI -ceq '1'
    $skipSkills = $env:WUJI_SKIP_SKILLS -ceq '1'
    if (-not $Version) { $Version = 'latest' }
    if ((-not $skipCli -or -not $skipSkills) -and $Version -cne 'latest') {
        if ($Version -notmatch '\A[vV]?[0-9]+\.[0-9]+\.[0-9]+\z') {
            throw "Invalid version '$Version' (expected X.Y.Z, vX.Y.Z, or 'latest')."
        }
        $Version = $Version -creplace '\A[vV]', ''
    }
    $resolvedVersion = $Version
    $releaseBase = "https://github.com/$repo/releases"
    if (-not $skipCli) {
        if (-not $InstallDir) {
            if (-not $env:LOCALAPPDATA) {
                throw "LOCALAPPDATA is not set; cannot choose a user installation directory."
            }
            $InstallDir = Join-Path $env:LOCALAPPDATA "Programs\Wuji\bin"
        }

        $nativeArch = if ($env:PROCESSOR_ARCHITEW6432) {
            $env:PROCESSOR_ARCHITEW6432
        } else {
            $env:PROCESSOR_ARCHITECTURE
        }
        if ($nativeArch -ne "AMD64") {
            throw "Unsupported Windows architecture: $nativeArch (only x86_64 is supported)."
        }
    }

    if (-not $skipCli) {
        $sums = Get-ReleaseChecksums $Version
        $versionPattern = if ($Version -ceq 'latest') { '[0-9]+\.[0-9]+\.[0-9]+' } else { [regex]::Escape($Version) }
        $entries = [regex]::Matches($sums, "(?m)^(?<hash>[0-9a-fA-F]{64})  wuji_(?<version>$versionPattern)_x86_64-pc-windows-gnullvm\.zip\r?$")
        if ($entries.Count -ne 1) {
            throw "SHA256SUMS has no unique valid entry for $Version (x86_64-pc-windows-gnullvm)."
        }
        $resolvedVersion = $entries[0].Groups['version'].Value
        $expectedHash = $entries[0].Groups['hash'].Value.ToLowerInvariant()
    }

    if ($skipCli) {
        Write-Info "WUJI_SKIP_CLI set, skipping CLI installation."
    } else {
        $assetName = "wuji_${resolvedVersion}_x86_64-pc-windows-gnullvm.zip"

        $tempDir = Join-Path ([IO.Path]::GetTempPath()) ("wuji-install-" + [Guid]::NewGuid().ToString("N"))
        $extractDir = Join-Path $tempDir "extract"
        $archive = Join-Path $tempDir $assetName
        New-Item -ItemType Directory -Path $extractDir -Force | Out-Null

        Write-Info "Downloading $assetName..."
        Invoke-WebRequest -UseBasicParsing -Uri "$releaseBase/download/v$resolvedVersion/$assetName" -Headers $headers -OutFile $archive

        $actualHash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actualHash -ne $expectedHash) {
            throw "SHA-256 mismatch for $assetName. Expected $expectedHash, got $actualHash."
        }
        Write-Info "SHA-256 verified: $actualHash"

        Expand-Archive -LiteralPath $archive -DestinationPath $extractDir
        $binary = Join-Path $extractDir "wuji.exe"
        $files = @(Get-ChildItem -LiteralPath $extractDir -File -Recurse)
        if ($files.Count -ne 1 -or -not [string]::Equals(
            $files[0].FullName,
            $binary,
            [StringComparison]::OrdinalIgnoreCase
        )) {
            throw "$assetName must contain exactly one root-level wuji.exe."
        }

        $versionOutput = (& $binary --version 2>&1) -join " "
        $versionExitCode = $LASTEXITCODE
        $versionTokens = @($versionOutput -split '\s+' | Where-Object { $_ })
        $reportedVersion = if ($versionTokens.Count -gt 0) { $versionTokens[-1] } else { $null }
        if ($versionExitCode -ne 0 -or $reportedVersion -ne $resolvedVersion) {
            throw "Downloaded wuji.exe failed version validation for v$resolvedVersion."
        }

        New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
        $lockPath = Join-Path $InstallDir ".install.lock"
        try {
            $lock = [IO.File]::Open(
                $lockPath,
                [IO.FileMode]::OpenOrCreate,
                [IO.FileAccess]::ReadWrite,
                [IO.FileShare]::None
            )
        } catch {
            throw "Another WUJI CLI install or update is using $InstallDir."
        }

        $destination = Join-Path $InstallDir "wuji.exe"
        $pending = Join-Path $InstallDir (".wuji-install-" + [Guid]::NewGuid().ToString("N") + ".exe")
        $backup = Join-Path $InstallDir ".wuji-install-backup.exe"
        Copy-Item -LiteralPath $binary -Destination $pending

        if (Test-Path -LiteralPath $destination) {
            if (Test-Path -LiteralPath $backup) {
                Remove-Item -LiteralPath $backup -Force
            }
            Move-Item -LiteralPath $destination -Destination $backup
        }

        try {
            Move-Item -LiteralPath $pending -Destination $destination
            $pending = $null
            $installedVersion = (& $destination --version 2>&1) -join " "
            $installedVersionExitCode = $LASTEXITCODE
            $installedVersionTokens = @($installedVersion -split '\s+' | Where-Object { $_ })
            $reportedInstalledVersion = if ($installedVersionTokens.Count -gt 0) {
                $installedVersionTokens[-1]
            } else {
                $null
            }
            if ($installedVersionExitCode -ne 0 -or $reportedInstalledVersion -ne $resolvedVersion) {
                throw "Installed wuji.exe failed version validation."
            }
        } catch {
            if (Test-Path -LiteralPath $backup) {
                if (Test-Path -LiteralPath $destination) {
                    Remove-Item -LiteralPath $destination -Force
                }
                Move-Item -LiteralPath $backup -Destination $destination
                $backup = $null
            }
            throw
        }

        if (Test-Path -LiteralPath $backup) {
            Remove-Item -LiteralPath $backup -Force
            $backup = $null
        }

        Add-ToUserPath $InstallDir
        Write-Success "WUJI CLI v$resolvedVersion installed to $destination"
        Write-Info "Open a new terminal, then run 'wuji --help' to get started."
    }

    # 可选：安装 Agent Skills（对齐 install-cli.sh）
    Write-Host ""
    if ($skipSkills) {
        Write-Info "WUJI_SKIP_SKILLS set, skipping skills installation."
    } elseif (Prompt-YesNo "Install WUJI CLI Agent skills?") {
        $skillsVersion = $resolvedVersion
        if ($skillsVersion -ceq 'latest') {
            try {
                $sums = Get-ReleaseChecksums 'latest'
                $versions = @([regex]::Matches($sums, '(?m)^[ \t]*[0-9a-fA-F]{64}[ \t]+wuji_([0-9]+\.[0-9]+\.[0-9]+)_[^\s]+[ \t]*\r?$') |
                    ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
                if ($versions.Count -ne 1) { throw 'SHA256SUMS has no unique valid release version.' }
                $skillsVersion = $versions[0]
            } catch {
                Write-Warn "cannot resolve latest version for skills, skipping skills installation: $_"
                $skillsVersion = $null
            }
        }
        if ($skillsVersion) {
            Install-Skills -Repo $repo -Version $skillsVersion
        }
    } else {
        Write-Info "Skipped. Install skills later via:"
        Write-Info "  npx skills add $repo -g"
        Write-Info "  irm https://raw.githubusercontent.com/$repo/main/scripts/install-skills.ps1 | iex"
    }

    Write-Host ""
    Write-Info "Setup complete"
    Write-Host ""
} finally {
    if ($lock) {
        $lock.Dispose()
    }
    if ($pending -and (Test-Path -LiteralPath $pending)) {
        Remove-Item -LiteralPath $pending -Force
    }
    if ($tempDir -and (Test-Path -LiteralPath $tempDir)) {
        Remove-Item -LiteralPath $tempDir -Recurse -Force
    }
}
