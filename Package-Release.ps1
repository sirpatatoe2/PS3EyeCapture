[CmdletBinding()]
param(
    [string]$ApplicationOutputPath = (Join-Path $PSScriptRoot "bin\x64\Release"),
    [string]$DriverPackagePath = (Join-Path $PSScriptRoot "driver-package")
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$ApplicationOutputPath = [System.IO.Path]::GetFullPath($ApplicationOutputPath)
$DriverPackagePath = [System.IO.Path]::GetFullPath($DriverPackagePath)

$app = Join-Path $ApplicationOutputPath "PS3EyeCapture.exe"
if (-not (Test-Path -LiteralPath $app)) {
    throw "PS3EyeCapture.exe not found. Build the application first: $app"
}
foreach ($name in @("avscamera.inf", "avscamera.cat", "AvsCamera.sys", "AvsCameraDMFT.dll", "AvsCamera.cer")) {
    if (-not (Test-Path -LiteralPath (Join-Path $DriverPackagePath $name))) {
        throw "Driver package is incomplete. Missing $name in $DriverPackagePath. Run Build-DriverPackage.ps1 first."
    }
}

# Package the complete corresponding source snapshot alongside the executable.
# This includes the checked-out upstream dependencies and their license files.
$requiredSourcePaths = @(
    "src",
    "vendor\PS3EyeDirectShow",
    "vendor\avscamera_driver",
    "PS3EyeCapture.sln",
    "PS3EyeCapture.vcxproj",
    "setup.ps1",
    "Build-DriverPackage.ps1",
    "Install-Driver.ps1",
    "Package-Release.ps1",
    "README.md",
    "DRIVER_SETUP.md",
    "THIRD_PARTY_NOTICES.md"
)
foreach ($relativePath in $requiredSourcePaths) {
    $sourcePath = Join-Path $PSScriptRoot $relativePath
    if (-not (Test-Path -LiteralPath $sourcePath)) {
        throw "Cannot create a source-complete release. Required source item missing: $sourcePath. Run setup.ps1 first and review its output."
    }
}

$dist = Join-Path $PSScriptRoot "dist"
New-Item -ItemType Directory -Force -Path $dist | Out-Null
$releaseName = "PS3EyeCapture-" + (Get-Date -Format "yyyyMMdd-HHmmss")
$staging = Join-Path $dist $releaseName
New-Item -ItemType Directory -Force -Path $staging | Out-Null

Copy-Item -LiteralPath $app -Destination $staging -Force
Get-ChildItem -LiteralPath $ApplicationOutputPath -Filter "*.dll" -File -ErrorAction SilentlyContinue | Copy-Item -Destination $staging -Force

$stagedDriver = Join-Path $staging "driver-package"
New-Item -ItemType Directory -Force -Path $stagedDriver | Out-Null
Get-ChildItem -LiteralPath $DriverPackagePath -File | Copy-Item -Destination $stagedDriver -Force

# Installation scripts and user-facing documentation.
foreach ($name in @("README.md", "DRIVER_SETUP.md", "THIRD_PARTY_NOTICES.md", "Install-Driver.ps1")) {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $staging -Force
}

# Include source for the application, virtual camera driver, and upstream libraries.
$sourceRoot = Join-Path $staging "source"
New-Item -ItemType Directory -Force -Path $sourceRoot | Out-Null
function Copy-SourceTree {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination
    )

    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    foreach ($item in Get-ChildItem -LiteralPath $Source -Force) {
        # Skip repository metadata and IDE caches before copying. Removing them
        # after Copy-Item is too late when Visual Studio has a .vs index locked.
        if ($item.Name -in @(".git", ".vs")) {
            continue
        }

        $target = Join-Path $Destination $item.Name
        if ($item.PSIsContainer) {
            Copy-SourceTree -Source $item.FullName -Destination $target
        }
        else {
            Copy-Item -LiteralPath $item.FullName -Destination $target -Force
        }
    }
}

foreach ($relativePath in $requiredSourcePaths) {
    $sourcePath = Join-Path $PSScriptRoot $relativePath
    $destinationPath = Join-Path $sourceRoot $relativePath
    if (Test-Path -LiteralPath $sourcePath -PathType Container) {
        Copy-SourceTree -Source $sourcePath -Destination $destinationPath
    }
    else {
        $parent = Split-Path -Parent $destinationPath
        if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
        Copy-Item -LiteralPath $sourcePath -Destination $destinationPath -Force
    }
}

# Remove repository metadata and Visual Studio caches while retaining checked-out
# upstream source code, submodule working trees, project files, and license texts.
$gitDirectories = @(Get-ChildItem -LiteralPath $sourceRoot -Directory -Force -Recurse |
    Where-Object { $_.Name -eq ".git" } |
    Sort-Object { $_.FullName.Length } -Descending)
foreach ($directory in $gitDirectories) {
    if (Test-Path -LiteralPath $directory.FullName) {
        Remove-Item -LiteralPath $directory.FullName -Recurse -Force
    }
}
$gitFiles = @(Get-ChildItem -LiteralPath $sourceRoot -File -Force -Recurse |
    Where-Object { $_.Name -eq ".git" })
foreach ($file in $gitFiles) {
    Remove-Item -LiteralPath $file.FullName -Force
}
$vsDirectories = @(Get-ChildItem -LiteralPath $sourceRoot -Directory -Force -Recurse |
    Where-Object { $_.Name -eq ".vs" } |
    Sort-Object { $_.FullName.Length } -Descending)
foreach ($directory in $vsDirectories) {
    if (Test-Path -LiteralPath $directory.FullName) {
        Remove-Item -LiteralPath $directory.FullName -Recurse -Force
    }
}

$firstRun = @'
PS3EyeCapture - first run

1. Extract this ZIP to a normal folder.
2. Run .\Install-Driver.ps1 -EnableTestSigning from PowerShell.
3. Restart Windows if prompted, then run .\Install-Driver.ps1 again.
4. Complete the Add Hardware wizard if it opens. Select the INF in
   .\driver-package and choose "PS3Eye Capture Virtual Camera".
5. Make sure both physical PS3 Eye devices have the compatible libusb-win32
   USB driver installed.
6. Launch PS3EyeCapture.exe as Administrator and keep it open.

The current AvsCamera driver is test-signed for development/testing.
Test Mode changes Windows boot security behavior. Do not enable it on a
managed/work PC without approval. See DRIVER_SETUP.md and
THIRD_PARTY_NOTICES.md for details.
'@
Set-Content -LiteralPath (Join-Path $staging "RUN_FIRST.txt") -Value $firstRun -Encoding UTF8

$sourceNote = @'
Corresponding source for this release is included in the .\source folder.
It includes PS3EyeCapture, the companion AvsCamera driver sources, the
checked-out upstream PS3 Eye dependencies, and their license texts.
The source snapshot is included so recipients can inspect and rebuild the
same source components. See source\THIRD_PARTY_NOTICES.md.
'@
Set-Content -LiteralPath (Join-Path $staging "SOURCE_CODE.txt") -Value $sourceNote -Encoding UTF8

$zipPath = Join-Path $dist ($releaseName + ".zip")
Compress-Archive -Path (Join-Path $staging "*") -DestinationPath $zipPath -Force

Write-Host "Shareable release bundle created:" -ForegroundColor Green
Write-Host $zipPath
Write-Host "Includes the installer, signed driver package, application, documentation, and corresponding source snapshot."
