[CmdletBinding()]
param(
    [string]$DriverSourcePath = (Join-Path $PSScriptRoot "vendor\avscamera_driver"),
    [string]$OutputPath = (Join-Path $PSScriptRoot "driver-package")
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$DriverSourcePath = [System.IO.Path]::GetFullPath($DriverSourcePath)
$OutputPath = [System.IO.Path]::GetFullPath($OutputPath)

$packageProject = Join-Path $DriverSourcePath "avstream\avscamera\Package\package.VcxProj"
if (-not (Test-Path -LiteralPath $packageProject)) {
    throw "AvsCamera package project not found: $packageProject. Run setup.ps1 first, or pass -DriverSourcePath."
}

$programFilesX86 = [Environment]::GetEnvironmentVariable("ProgramFiles(x86)")
$vswherePath = Join-Path $programFilesX86 "Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path -LiteralPath $vswherePath)) {
    throw "Visual Studio 2022 was not found. Install Visual Studio 2022 with Desktop development with C++ and the Windows Driver Kit (WDK)."
}

$enterpriseMsbuildCandidates = @(
    & $vswherePath -products "Microsoft.VisualStudio.Product.Enterprise" -requires Microsoft.Component.MSBuild -find "MSBuild\**\Bin\MSBuild.exe" 2>$null
)
$allMsbuildCandidates = @(
    $enterpriseMsbuildCandidates
    & $vswherePath -latest -products "*" -requires Microsoft.Component.MSBuild -find "MSBuild\**\Bin\MSBuild.exe" 2>$null
)
$msbuildCandidates = $allMsbuildCandidates | Select-Object -Unique
$msbuildPath = $msbuildCandidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if (-not $msbuildPath) {
    throw "MSBuild.exe was not found in the Visual Studio installation."
}

Write-Host "Building AvsCamera driver package (Release | x64)..." -ForegroundColor Cyan
$buildArguments = @(
    $packageProject,
    "/t:Rebuild",
    "/m",
    "/p:Configuration=Release",
    "/p:Platform=x64",
    "/verbosity:minimal"
)
& $msbuildPath @buildArguments
if ($LASTEXITCODE -ne 0) {
    throw "AvsCamera package build failed with exit code $LASTEXITCODE. Check that the WDK is installed in Visual Studio Installer."
}

# The WDK package project emits the installable package here.
$packageOutput = Join-Path $DriverSourcePath "avstream\avscamera\Package\x64\Release\package"
if (-not (Test-Path -LiteralPath $packageOutput)) {
    throw "The build completed but the expected package folder was not created: $packageOutput"
}

$inf = Get-ChildItem -LiteralPath $packageOutput -Filter "*.inf" -File | Select-Object -First 1
$cat = Get-ChildItem -LiteralPath $packageOutput -Filter "*.cat" -File | Select-Object -First 1
$sys = Get-ChildItem -LiteralPath $packageOutput -Filter "*.sys" -File | Select-Object -First 1
$dmft = Get-ChildItem -LiteralPath $packageOutput -Filter "AvsCameraDMFT.dll" -File | Select-Object -First 1
$certificate = Join-Path $DriverSourcePath "avstream\avscamera\sys\x64\Release\AvsCamera.cer"

foreach ($item in @(
    @{ Name = "INF"; Path = $inf },
    @{ Name = "CAT"; Path = $cat },
    @{ Name = "SYS"; Path = $sys },
    @{ Name = "DMFT DLL"; Path = $dmft }
)) {
    if (-not $item.Path) {
        throw "The driver build output is missing the required $($item.Name) file."
    }
}
if (-not (Test-Path -LiteralPath $certificate)) {
    throw "The public test-signing certificate was not generated: $certificate"
}

New-Item -ItemType Directory -Force -Path $OutputPath | Out-Null
foreach ($file in @($inf, $cat, $sys, $dmft)) {
    Copy-Item -LiteralPath $file.FullName -Destination $OutputPath -Force
}
Copy-Item -LiteralPath $certificate -Destination (Join-Path $OutputPath "AvsCamera.cer") -Force

$license = Join-Path $DriverSourcePath "LICENSE"
if (Test-Path -LiteralPath $license) {
    Copy-Item -LiteralPath $license -Destination (Join-Path $OutputPath "AvsCamera-LICENSE") -Force
}
$thirdPartyNotices = Get-ChildItem -LiteralPath (Join-Path $DriverSourcePath "avstream\avscamera\packages") -Filter "ThirdPartyNotices.txt" -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if ($thirdPartyNotices) {
    Copy-Item -LiteralPath $thirdPartyNotices.FullName -Destination (Join-Path $OutputPath "ThirdPartyNotices.txt") -Force
}

Write-Host ""
Write-Host "Driver package prepared in: $OutputPath" -ForegroundColor Green
Get-ChildItem -LiteralPath $OutputPath -File | Select-Object Name, Length | Format-Table -AutoSize
Write-Host "This is a test-signed driver package for development/testing, not a production-signed release."
