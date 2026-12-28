$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $root

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "Git is not installed. Install Git for Windows, then run this script again."
}

$vendor = Join-Path $root "vendor"
$upstream = Join-Path $vendor "PS3EyeDirectShow"
$libusbSolution = Join-Path $upstream "libusb\msvc\libusb.sln"
$ps3EyeDriverSolution = Join-Path $upstream "PS3EYEDriver\PS3EyeDriverMSVC.sln"
$captureSolution = Join-Path $root "PS3EyeCapture.sln"

New-Item -ItemType Directory -Force -Path $vendor | Out-Null

if (Test-Path -LiteralPath $libusbSolution) {
    Write-Host "PS3 Eye upstream source is already present."
    if (Test-Path (Join-Path $upstream ".git")) {
        Write-Host "Updating the upstream submodules..."
        git -C $upstream submodule update --init --recursive
        if ($LASTEXITCODE -ne 0) { throw "Updating upstream submodules failed." }
    }
}
else {
    if (Test-Path $upstream) {
        $items = @(Get-ChildItem -Force $upstream -ErrorAction SilentlyContinue)
        if ($items.Count -gt 0) {
            throw "The folder $upstream exists but is incomplete and is not a Git checkout. Rename it and run setup.ps1 again."
        }
        Remove-Item -Force $upstream
    }

    Write-Host "Cloning the PS3 Eye upstream source and its nested dependencies..."
    git clone --recurse-submodules https://github.com/AllanCat/PS3EyeDirectShow.git $upstream
    if ($LASTEXITCODE -ne 0) { throw "Cloning the upstream PS3 Eye source failed." }
}

if (-not (Test-Path $libusbSolution)) {
    throw "The upstream checkout is present, but the expected libusb solution is missing: $libusbSolution"
}
if (-not (Test-Path $ps3EyeDriverSolution)) {
    throw "The upstream checkout is present, but the PS3 Eye driver solution is missing: $ps3EyeDriverSolution"
}


# Clone the matching AvsCamera virtual-camera driver source.
$driverBranch = "feature/ps3eye-frame-bridge"
$driverRepo = Join-Path $vendor "avscamera_driver"
$driverPackageProject = Join-Path $driverRepo "avstream\avscamera\Package\package.VcxProj"
if (Test-Path -LiteralPath $driverPackageProject) {
    Write-Host "AvsCamera driver source is already present."
    if (Test-Path (Join-Path $driverRepo ".git")) {
        $currentBranch = (& git -C $driverRepo branch --show-current).Trim()
        if ($currentBranch -ne $driverBranch) {
            throw "The AvsCamera checkout is on branch '$currentBranch'. Expected '$driverBranch'. Check it manually before building."
        }

        $driverStatus = @(& git -C $driverRepo status --porcelain)
        if ($driverStatus.Count -eq 0) {
            Write-Host "Updating the AvsCamera driver source..."
            git -C $driverRepo pull --ff-only origin $driverBranch
            if ($LASTEXITCODE -ne 0) { throw "Updating the AvsCamera driver source failed." }
        }
        else {
            Write-Warning "The AvsCamera source has local changes. They were left untouched; review and update that checkout manually before building."
        }
    }
}
else {
    if (Test-Path $driverRepo) {
        $items = @(Get-ChildItem -Force $driverRepo -ErrorAction SilentlyContinue)
        if ($items.Count -gt 0) {
            throw "The folder $driverRepo exists but is incomplete. Rename it and run setup.ps1 again."
        }
        Remove-Item -Force $driverRepo
    }

    Write-Host "Cloning the companion AvsCamera driver source..."
    git clone --branch $driverBranch --single-branch https://github.com/sirpatatoe2/avscamera_driver.git $driverRepo
    if ($LASTEXITCODE -ne 0) { throw "Cloning the AvsCamera driver source failed." }
}

if (-not (Test-Path $captureSolution)) {
    throw "PS3EyeCapture.sln was not found."
}

Write-Host ""
Write-Host "Dependencies downloaded successfully."
Write-Host "Next:"
Write-Host "  1. Open $libusbSolution in Visual Studio; build libusb_static as Release | x64."
Write-Host "  2. Open $ps3EyeDriverSolution; build PS3EyeDriverMSVC as Release | x64."
Write-Host "  3. Open $captureSolution."
Write-Host "  4. Select Release | x64 and build PS3EyeCapture."
Write-Host ""
Write-Host "Note: the upstream projects use the v141 toolset. Install the v141 C++ build tools if Visual Studio asks for them."
