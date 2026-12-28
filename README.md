# PS3EyeCapture

PS3EyeCapture captures two PlayStation 3 Eye cameras and publishes their frames to the companion AvsCamera virtual-camera driver.

## What it provides

- Captures two PS3 Eye cameras at 640x480 / 60 FPS (when supported by the cameras and USB controller).
- Publishes the selected cameras into shared-memory slots.
- Exposes two Windows camera endpoints through the companion driver:
  - **PS3Eye Capture 1** — RFC / shared-memory slot 0.
  - **PS3Eye Capture 2** — FFC / shared-memory slot 1.
- The virtual-camera endpoints can be selected in applications such as CapAMo.

## Architecture

PS3 Eye cameras -> PS3EyeCapture.exe -> Global shared memory -> AvsCamera DMFT/driver -> Windows camera apps

This repository includes scripts for preparing the companion driver package, installing it, and creating a shareable ZIP.

## Quick install from a prepared ZIP

1. Extract the ZIP.
2. Open PowerShell in the extracted folder.
3. Run Install-Driver.ps1 -EnableTestSigning and approve the Administrator prompt.
4. Restart Windows if prompted, then run Install-Driver.ps1 again.
5. Complete the Add Hardware wizard if it opens (see DRIVER_SETUP.md).
6. Make sure each physical PS3 Eye has the compatible libusb-win32 USB driver installed.
7. Launch PS3EyeCapture.exe **as Administrator** and keep it open while using the virtual cameras.

**Driver security note:** the current AvsCamera package is test-signed for development/testing, not production. Each recipient must enable Windows Test Mode and trust the included public AvsCamera.cer certificate. Do not enable Test Mode on a managed/work PC without approval. Never share a PFX or private signing key.

## Preparing a shareable ZIP

Build requirements: Windows 10/11 x64, Visual Studio 2022 with Desktop development with C++, a compatible Windows Driver Kit (WDK), Git, and the compatible PS3 Eye USB driver for local testing.

1. Clone the repository and run setup.ps1 to download both source dependencies.
2. Follow setup.ps1's output and DRIVER_SETUP.md to build libusb_static, PS3EyeDriverMSVC, and PS3EyeCapture in Release | x64.
3. Run Build-DriverPackage.ps1 to build and collect the signed AvsCamera INF/CAT/SYS/DMFT DLL and public certificate.
4. Run Package-Release.ps1. It creates a timestamped shareable ZIP under dist.

Recipients of the prepared ZIP do not need Visual Studio or the WDK. The ZIP includes the application, test-signed virtual-camera package, installer, documentation, and corresponding source snapshot. They still need the compatible USB driver installed for each physical PS3 Eye. Read DRIVER_SETUP.md and THIRD_PARTY_NOTICES.md before sharing the bundle.

## Repository layout

- src/ — capture app and shared-memory publisher.
- setup.ps1 — downloads upstream PS3 Eye sources and the companion AvsCamera driver source.
- Build-DriverPackage.ps1 — builds and collects the signed AvsCamera package.
- Install-Driver.ps1 — imports the public certificate and stages/installs the driver.
- Package-Release.ps1 — creates a shareable ZIP.
- DRIVER_SETUP.md — detailed installation, security, and troubleshooting guide.
- THIRD_PARTY_NOTICES.md — upstream licenses and redistribution notes.

## Source projects

- Companion virtual-camera driver: https://github.com/sirpatatoe2/avscamera_driver
- PS3 Eye capture dependency: https://github.com/AllanCat/PS3EyeDirectShow
