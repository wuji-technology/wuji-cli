[CmdletBinding()]
param(
    [string]$Version = $(if ($env:VERSION) { $env:VERSION } else { "" }),
    [string]$Repo = $(if ($env:GITHUB_REPO) { $env:GITHUB_REPO } else { "wuji-technology/wuji-cli" })
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Ensure AppData\Local exists in isolated/gray test user profiles (prevents Volta/npm crash on missing LocalAppData)
if ($env:USERPROFILE -and -not (Test-Path (Join-Path $env:USERPROFILE "AppData\Local"))) {
    try {
        $null = New-Item -ItemType Directory -Force -Path (Join-Path $env:USERPROFILE "AppData\Local") -ErrorAction SilentlyContinue
    } catch {}
}

function Write-Info([string]$Message) {
    Write-Host "[INFO] $Message" -ForegroundColor Cyan
}

function Write-Warn([string]$Message) {
    Write-Host "[WARN] $Message" -ForegroundColor Yellow
}

function Write-Success([string]$Message) {
    Write-Host "[SUCCESS] $Message" -ForegroundColor Green
}

function Invoke-ScriptInstall([string]$BaseUrl, [string]$Ref) {
    $profileDir = if ($env:USERPROFILE) { $env:USERPROFILE } elseif ($env:HOME) { $env:HOME } else { [Environment]::GetFolderPath("UserProfile") }
    $TargetDir = Join-Path $profileDir ".agents\skills"
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw "git is required for script-based skills installation."
    }

    Write-Info "Downloading skills from $BaseUrl"
    $tempDir = Join-Path ([IO.Path]::GetTempPath()) ("wuji-skills-" + [Guid]::NewGuid().ToString("N"))
    [void][IO.Directory]::CreateDirectory($tempDir)

    try {
        $previousEap = $ErrorActionPreference
        try {
            $ErrorActionPreference = "Continue"
            if ($Ref) {
                Write-Info "Installing skills from release tag $Ref"
                & git clone --depth 1 --branch $Ref $BaseUrl $tempDir
                if ($LASTEXITCODE -ne 0) {
                    throw "Failed to clone $BaseUrl at tag $Ref (release not published?)"
                }
            } else {
                & git clone --depth 1 $BaseUrl $tempDir
                if ($LASTEXITCODE -ne 0) {
                    throw "Failed to clone $BaseUrl"
                }
            }
        } finally {
            $ErrorActionPreference = $previousEap
        }

        $sourceSkills = Join-Path $tempDir "skills"
        if (-not (Test-Path -LiteralPath $sourceSkills -PathType Container)) {
            throw "No skills\ directory in $BaseUrl"
        }

        if (-not (Test-Path -LiteralPath $TargetDir)) {
            [void][IO.Directory]::CreateDirectory($TargetDir)
        }



        Get-ChildItem -LiteralPath $sourceSkills | Copy-Item -Destination $TargetDir -Recurse -Force

        Write-Success "Installed skills to $TargetDir"
        Write-Info "If your AI agent cannot find the skills, ask it to install them from $TargetDir\wuji-*."
    } finally {
        if (Test-Path -LiteralPath $tempDir) {
            Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

try {
    $ref = ""
    if ($Version -and $Version -cne "latest") {
        if ($Version -notmatch '\A[0-9]+\.[0-9]+\.[0-9]+\z') {
            throw "Invalid Version '$Version' (expected X.Y.Z, 'latest', or empty)."
        }
        $ref = "v$Version"
    }

    $baseUrl = "https://github.com/$Repo"
    if ($env:WUJI_SKILLS_USE_SCRIPT -eq "1") {
        Write-Info "WUJI_SKILLS_USE_SCRIPT set, using script install"
        Invoke-ScriptInstall -BaseUrl $baseUrl -Ref $ref
        return
    }

    $npxCmd = Get-Command npx -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $npxCmd) {
        Write-Info "npx not found, using script install"
        Invoke-ScriptInstall -BaseUrl $baseUrl -Ref $ref
        return
    }

    $source = if ($ref) { "$Repo#$ref" } else { $Repo }
    $npxArgs = @("--yes", "skills", "add", $source, "-g", "-y")

    $npxExit = 1
    $previousEap = $ErrorActionPreference
    try {
        $ErrorActionPreference = "Continue"
        & $npxCmd.Source $npxArgs
        $npxExit = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousEap
    }
    if ($npxExit -eq 0) {
        return
    }

    Write-Warn "npx skills add failed, trying script install..."
    Invoke-ScriptInstall -BaseUrl $baseUrl -Ref $ref
} catch {
    Write-Host "[ERROR] $_" -ForegroundColor Red
    throw
}
