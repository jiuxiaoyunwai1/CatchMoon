<#
.SYNOPSIS
    Build, test, and package CatchMoon_Study for Windows x64.
.DESCRIPTION
    Runs xUnit tests, publishes the self-contained win-x64 WPF + WebView2 desktop
    application, bundles the compiled web frontend from dist/, creates a portable
    ZIP archive, and compiles the Inno Setup 6 installer.
#>

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = (Resolve-Path (Join-Path $ScriptDir "..\..")).Path

$DistDir = Join-Path $RepoRoot "dist"
$DistIndex = Join-Path $DistDir "index.html"
$SolutionPath = Join-Path $RepoRoot "windows\CatchMoon.sln"
$AppProjectPath = Join-Path $RepoRoot "windows\src\CatchMoonApp\CatchMoonApp.csproj"
$InstallerScript = Join-Path $ScriptDir "installer.iss"

$OutRoot = Join-Path $RepoRoot "build\windows-x64"
$AppOutDir = Join-Path $OutRoot "app"
$WebOutDir = Join-Path $AppOutDir "web"
$ExePath = Join-Path $AppOutDir "CatchMoon_Study.exe"
$ZipPath = Join-Path $OutRoot "CatchMoon_Study-Windows-x64-portable.zip"
$SetupPath = Join-Path $OutRoot "CatchMoon_Study-Windows-x64-Setup.exe"

function Write-Step {
    param([string]$Message)
    Write-Host "[build-windows-x64] $Message" -ForegroundColor Cyan
}

function Assert-LastExitCode {
    param([string]$StepName)
    if ($LASTEXITCODE -ne 0) {
        throw "$StepName failed with exit code $LASTEXITCODE."
    }
}

Write-Step "Repository root: $RepoRoot"

# 1. Verify web frontend dist/ exists
if (-not (Test-Path -LiteralPath $DistIndex -PathType Leaf)) {
    throw "Web build missing ($DistIndex not found). Run 'npm run build' in '$RepoRoot' first."
}

# 2. Run .NET unit tests
Write-Step "Running xUnit tests (Release)..."
& dotnet test $SolutionPath -c Release
Assert-LastExitCode "dotnet test"

# 3. Clean previous output artifacts
Write-Step "Preparing output directory: $OutRoot"
New-Item -ItemType Directory -Path $OutRoot -Force | Out-Null
if (Test-Path -LiteralPath $AppOutDir) {
    Remove-Item -LiteralPath $AppOutDir -Recurse -Force
}
if (Test-Path -LiteralPath $ZipPath) {
    Remove-Item -LiteralPath $ZipPath -Force
}
if (Test-Path -LiteralPath $SetupPath) {
    Remove-Item -LiteralPath $SetupPath -Force
}

# 4. Publish self-contained Windows x64 single-file executable
Write-Step "Publishing self-contained win-x64 application..."
& dotnet publish $AppProjectPath `
    -c Release `
    -r win-x64 `
    --self-contained true `
    -p:PublishSingleFile=true `
    -p:IncludeNativeLibrariesForSelfExtract=true `
    -p:EnableCompressionInSingleFile=true `
    -o $AppOutDir
Assert-LastExitCode "dotnet publish"

# 5. Bundle compiled web frontend into app\web\
Write-Step "Copying web frontend assets into $WebOutDir..."
New-Item -ItemType Directory -Path $WebOutDir -Force | Out-Null
Copy-Item -Path (Join-Path $DistDir "*") -Destination $WebOutDir -Recurse -Force

# 6. Verify published executable and web entry exist
if (-not (Test-Path -LiteralPath $ExePath -PathType Leaf)) {
    throw "Expected executable not found: $ExePath"
}
$BundledIndex = Join-Path $WebOutDir "index.html"
if (-not (Test-Path -LiteralPath $BundledIndex -PathType Leaf)) {
    throw "Expected bundled web entry not found: $BundledIndex"
}

# 7. Package portable ZIP archive
Write-Step "Creating portable ZIP archive: $ZipPath"
Compress-Archive -Path (Join-Path $AppOutDir "*") -DestinationPath $ZipPath -Force
if (-not (Test-Path -LiteralPath $ZipPath -PathType Leaf)) {
    throw "Failed to create portable ZIP: $ZipPath"
}

# 8. Locate Inno Setup 6 compiler (ISCC.exe) and build installer
$IsccPath = $null
$IsccCmd = Get-Command iscc -ErrorAction SilentlyContinue
if ($IsccCmd) {
    $IsccPath = $IsccCmd.Source
} else {
    $CandidatePaths = @(
        "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
        "C:\Program Files\Inno Setup 6\ISCC.exe"
    )
    if ($env:LOCALAPPDATA) {
        $CandidatePaths += (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 6\ISCC.exe")
    }
    foreach ($Candidate in $CandidatePaths) {
        if (Test-Path -LiteralPath $Candidate -PathType Leaf) {
            $IsccPath = $Candidate
            break
        }
    }
}

if (-not $IsccPath) {
    throw "Inno Setup 6 (ISCC.exe) not found in PATH or standard Program Files locations."
}

Write-Step "Building Inno Setup installer using: $IsccPath"
& $IsccPath $InstallerScript
Assert-LastExitCode "ISCC"

if (-not (Test-Path -LiteralPath $SetupPath -PathType Leaf)) {
    throw "Expected installer executable not found: $SetupPath"
}

# 9. Print build summary with file sizes and SHA-256 checksums
Write-Host ""
Write-Host "================================================================"
Write-Host " Build Complete: CatchMoon_Study (Windows x64)"
Write-Host "================================================================"

$Artifacts = @($SetupPath, $ZipPath)
foreach ($Artifact in $Artifacts) {
    $Item = Get-Item -LiteralPath $Artifact
    $SizeMB = [Math]::Round($Item.Length / 1MB, 2)
    $Hash = (Get-FileHash -LiteralPath $Artifact -Algorithm SHA256).Hash
    Write-Host ("File   : {0}" -f $Item.FullName)
    Write-Host ("Size   : {0:N0} bytes ({1:N2} MB)" -f $Item.Length, $SizeMB)
    Write-Host ("SHA-256: {0}" -f $Hash)
    Write-Host ""
}
Write-Host "================================================================"
