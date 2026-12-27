$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $root

Write-Host "Checking Git..."
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "Git is not installed. Install Git for Windows, then run this script again."
}

Write-Host "Downloading PS3 Eye source and its nested dependencies..."
git submodule update --init --recursive
if ($LASTEXITCODE -ne 0) { throw "Git submodule setup failed." }

$upstream = Join-Path $root "vendor\PS3EyeDirectShow"
$libusbSolution = Join-Path $upstream "libusb\msvc\libusb_2017.sln"
$captureSolution = Join-Path $root "PS3EyeCapture.sln"

if (-not (Test-Path $libusbSolution)) {
    throw "The upstream libusb solution was not found at: $libusbSolution"
}
if (-not (Test-Path $captureSolution)) {
    throw "PS3EyeCapture.sln was not found."
}

Write-Host ""
Write-Host "Dependencies are present."
Write-Host "Next:"
Write-Host "  1. Open $libusbSolution in Visual Studio."
Write-Host "  2. Select Release | x64 and build libusb."
Write-Host "  3. Open $captureSolution."
Write-Host "  4. Select Release | x64 and build PS3EyeCapture."
Write-Host ""
Write-Host "Note: the upstream projects use the v141 toolset. Install the v141 C++ build tools if Visual Studio asks for them."
