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

foreach ($name in @("README.md", "DRIVER_SETUP.md", "Install-Driver.ps1")) {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $staging -Force
}

$firstRun = @'
PS3EyeCapture - first run

1. Open an elevated PowerShell in this folder and run:
   .\Install-Driver.ps1 -EnableTestSigning

2. Restart Windows when prompted. Then run:
   .\Install-Driver.ps1

3. If the Add Hardware wizard opens, add "PS3Eye Capture Virtual Camera"
   using the INF in .\driver-package.

4. Make sure the PS3 Eye USB devices have the compatible libusb-win32
   driver installed, then run PS3EyeCapture.exe as Administrator.

The AvsCamera driver is test-signed and is intended for development/testing.
See DRIVER_SETUP.md for details.
'@
Set-Content -LiteralPath (Join-Path $staging "RUN_FIRST.txt") -Value $firstRun -Encoding UTF8

$zipPath = Join-Path $dist ($releaseName + ".zip")
Compress-Archive -Path (Join-Path $staging "*") -DestinationPath $zipPath -Force

Write-Host "Shareable release bundle created:" -ForegroundColor Green
Write-Host $zipPath
