# AvsCamera driver setup and sharing

This project has two separate driver layers:

1. **PS3 Eye USB driver**: a compatible libusb-win32 driver bound to each physical PS3 Eye camera. This lets PS3EyeCapture read the hardware.
2. **AvsCamera virtual-camera driver**: the companion kernel/DMFT package that exposes two Windows camera endpoints and reads frames from PS3EyeCapture.

The virtual-camera names are **PS3Eye Capture 1** (RFC / bridge slot 0) and **PS3Eye Capture 2** (FFC / bridge slot 1).

## Important: test-signed driver

The AvsCamera package is currently test-signed for development and testing. It is not a production-signed driver. A recipient must enable Windows Test Mode and trust the package's public AvsCamera.cer certificate before installing it. Test Mode changes Windows boot security behavior; do not enable it on managed/work PCs without approval. Secure Boot policy can prevent enabling test signing.

Never distribute a PFX file or private signing key. The release bundle contains only the public CER verification certificate.

## Installing from a prepared release ZIP

1. Extract the complete ZIP to a normal folder.
2. Open PowerShell in that folder.
3. Run the installer (it requests Administrator elevation):

       .\Install-Driver.ps1 -EnableTestSigning

4. If the script says it enabled Test Mode, restart Windows.
5. After restart, run the installer again without the switch:

       .\Install-Driver.ps1

The installer imports AvsCamera.cer into the Local Machine Root and Trusted Publishers stores, then stages the signed package with PnPUtil.

### First installation on a PC

AvsCamera is a ROOT-enumerated software device. Staging an INF with PnPUtil does not by itself create a missing root device node. If the installer opens the Windows Add Hardware wizard:

1. Choose **Install the hardware that I manually select from a list (Advanced)**.
2. Choose **Show All Devices**, then **Have Disk**.
3. Browse to driver-package\avscamera.inf.
4. Select **PS3Eye Capture Virtual Camera** and finish the wizard.

If the device already exists, the installer stages/updates its driver package for that device.

## Physical PS3 Eye USB driver

The virtual-camera package does not replace the USB driver for the physical cameras. Install the compatible libusb-win32 driver for each PS3 Eye using your normal Zadig/libusb setup. Be careful to select the PS3 Eye device, not another USB device. Afterward, confirm both cameras appear in PS3EyeCapture.

## Running the application

PS3EyeCapture must be started **as Administrator** in the current implementation. It creates a Global shared-memory mapping and requires SeCreateGlobalPrivilege. Leave PS3EyeCapture running while using either virtual camera.

## Building the package yourself

Building requires Windows 10/11 x64, Visual Studio 2022 with Desktop development with C++, and a compatible Windows Driver Kit (WDK).

1. Clone this repository and run setup.ps1. It downloads the PS3 Eye capture dependency (including its submodules) and the companion AvsCamera source into vendor.
2. Open vendor\PS3EyeDirectShow\libusb\msvc\libusb.sln. Build the libusb_static project as Release | x64.
3. Open vendor\PS3EyeDirectShow\PS3EYEDriver\PS3EyeDriverMSVC.sln. Build PS3EyeDriverMSVC as Release | x64.
4. Open PS3EyeCapture.sln, select Release | x64, and build.
5. Run:

       .\Build-DriverPackage.ps1

   This builds vendor\avscamera_driver\avstream\avscamera\Package\package.VcxProj and copies the signed package files into driver-package.

6. Run:

       .\Package-Release.ps1

   This creates a timestamped ZIP under dist. Share that ZIP, not the source build folders.

A recipient of the prepared ZIP does not need Visual Studio or the WDK; those are build-time requirements. The release ZIP includes a source snapshot and third-party license texts. Review THIRD_PARTY_NOTICES.md before redistributing it; PS3EyeDirectShow is GPLv3-licensed and the app's combined binary may carry corresponding source obligations. Recipients still need to complete the Test Mode/certificate installation steps above.

## Troubleshooting

- **Test Mode cannot be enabled**: check whether Secure Boot or device-management policy blocks it. Do not bypass an organization's security policy.
- **Driver package rejected**: check that the ZIP contains avscamera.inf, avscamera.cat, AvsCamera.sys, AvsCameraDMFT.dll, and AvsCamera.cer. Inspect %windir%\inf\setupapi.dev.log.
- **Cameras not listed after driver staging**: complete the Add Hardware wizard and restart Windows.
- **No physical cameras in PS3EyeCapture**: verify USB cabling and the libusb-win32 driver binding.
