[CmdletBinding()]
param(
    [string]$PackagePath = (Join-Path $PSScriptRoot "driver-package"),
    [switch]$EnableTestSigning
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$PackagePath = [System.IO.Path]::GetFullPath($PackagePath)

# Driver installation and boot configuration changes require elevation.
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
$isAdministrator = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdministrator) {
    $argumentLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -PackagePath "{1}"' -f $PSCommandPath, $PackagePath
    if ($EnableTestSigning) { $argumentLine += " -EnableTestSigning" }
    $process = Start-Process -FilePath (Join-Path $PSHOME "powershell.exe") -Verb RunAs -ArgumentList $argumentLine -Wait -PassThru
    exit $process.ExitCode
}

$inf = Join-Path $PackagePath "avscamera.inf"
$cat = Join-Path $PackagePath "avscamera.cat"
$sys = Join-Path $PackagePath "AvsCamera.sys"
$dmft = Join-Path $PackagePath "AvsCameraDMFT.dll"
$certificate = Join-Path $PackagePath "AvsCamera.cer"

foreach ($path in @($inf, $cat, $sys, $dmft, $certificate)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Driver package file missing: $path. Run Build-DriverPackage.ps1 or extract the complete release ZIP."
    }
}

$bcdedit = Join-Path $env:windir "System32\bcdedit.exe"
$bootConfiguration = (& $bcdedit /enum "{current}" 2>&1 | Out-String)
$testSigningMatch = [regex]::Match($bootConfiguration, "(?im)^\s*testsigning\s+(\S+)")
$testSigningEnabled = $testSigningMatch.Success -and ($testSigningMatch.Groups[1].Value -match "^(?i:yes|ja|on|1)$")

if (-not $testSigningEnabled) {
    if (-not $EnableTestSigning) {
        throw "Windows Test Mode is not enabled. Run Install-Driver.ps1 -EnableTestSigning, restart Windows, then run Install-Driver.ps1 again."
    }

    Write-Host "Enabling Windows test-signing mode..." -ForegroundColor Yellow
    & $bcdedit /set testsigning on
    if ($LASTEXITCODE -ne 0) {
        throw "Windows refused to enable test-signing mode. Secure Boot policy may be preventing this. Do not change firmware security settings unless you understand the implications."
    }

    Write-Host "Test-signing mode is enabled in the boot configuration. Restart Windows, then run Install-Driver.ps1 again without -EnableTestSigning." -ForegroundColor Yellow
    exit 3010
}

# Trust only the public verification certificate. The private signing key/PFX is not part of this package.
Write-Host "Installing the AvsCamera public test certificate..." -ForegroundColor Cyan
& certutil.exe -addstore -f Root $certificate
if ($LASTEXITCODE -ne 0) { throw "Could not add AvsCamera.cer to the LocalMachine Root store." }
& certutil.exe -addstore -f TrustedPublisher $certificate
if ($LASTEXITCODE -ne 0) { throw "Could not add AvsCamera.cer to the LocalMachine TrustedPublisher store." }

$signature = Get-AuthenticodeSignature -FilePath $cat
if ($signature.Status -ne "Valid") {
    Write-Warning "Windows reports the catalog signature status as '$($signature.Status)'. PnPUtil will perform the authoritative package validation during installation."
}

Write-Host "Staging and installing the AvsCamera driver package..." -ForegroundColor Cyan
$pnpUtil = Join-Path $env:windir "System32\pnputil.exe"
$pnpOutput = & $pnpUtil /add-driver $inf /install 2>&1
$pnpOutput | ForEach-Object { Write-Host $_ }
if ($LASTEXITCODE -ne 0) {
    throw "PnPUtil failed with exit code $LASTEXITCODE. Check the signature, Test Mode, and %windir%\inf\setupapi.dev.log."
}

# This is a ROOT-enumerated software device. PnPUtil stages/updates the package,
# but a new computer may still need the root device node created once in the
# built-in Add Hardware wizard.
$rootDeviceExists = $false
try {
    # Root-enumerated camera devices may be reported by Windows under ROOT\CAMERA,
    # even though the installed INF hardware ID is Root\AvsCamera. Match the
    # device name as well so unrelated ROOT\CAMERA devices (for example Iriun)
    # are not mistaken for this virtual camera.
    $rootDevices = @(Get-PnpDevice -Class Camera -ErrorAction Stop | Where-Object {
        ($_.InstanceId -like "ROOT\AVSCAMERA\*" -or $_.InstanceId -like "ROOT\CAMERA\*") -and
        ($_.FriendlyName -like "*PS3Eye Capture*" -or $_.FriendlyName -like "*AvsCamera*")
    })
    $rootDeviceExists = $rootDevices.Count -gt 0
}
catch {
    Write-Warning "Could not query existing root-enumerated AvsCamera devices: $($_.Exception.Message)"
}

if (-not $rootDeviceExists) {
    Write-Host ""
    Write-Host "The driver package is staged, but this PC has no ROOT\AVSCAMERA device node yet." -ForegroundColor Yellow
    Write-Host "In the Add Hardware wizard, choose: Install hardware manually -> Show All Devices -> Have Disk."
    Write-Host "Browse to: $inf"
    Write-Host "Select 'PS3Eye Capture Virtual Camera' and finish the wizard."
    $hardwareWizard = Join-Path $env:windir "System32\hdwwiz.exe"
    if (Test-Path -LiteralPath $hardwareWizard) {
        Start-Process -FilePath $hardwareWizard
    }
}
else {
    Write-Host "An AvsCamera root device already exists; the package has been applied to matching devices." -ForegroundColor Green
}

Write-Host ""
Write-Host "Driver installation step completed. Restart Windows if the new camera names are not immediately visible." -ForegroundColor Green
