# PS3EyeCapture

A small Windows console prototype for testing two PlayStation 3 Eye cameras through the AllanCat PS3Eye driver library.

## What this project does

- Enumerates connected PS3 Eye cameras.
- Attempts to initialize the first two at 640x480, 60 FPS, BGR.
- Captures frames on one worker thread per camera.
- Reports per-camera frame rates.

## Important limitation

**This is a capture diagnostic, not a virtual-camera driver.** It does not register Media Foundation camera devices and will not, by itself, make the cameras appear in CapAMo. On Windows 10, exposing user-mode capture as independent Media Foundation camera endpoints requires an appropriate supported camera driver/bridge. This project deliberately does not install a kernel driver.

## Requirements

- Windows 10 x64.
- Visual Studio 2022 with **Desktop development with C++**.
- The Visual C++ v141 build tools may be needed because the upstream dependency uses toolset v141. Install them through Visual Studio Installer > Individual components.
- PS3 Eye cameras supported by the upstream library.
- The compatible libusb-win32 driver already installed for the cameras.

## Clone

Open PowerShell in the folder where you want the project and run:

```powershell
git clone https://github.com/sirpatatoe2/PS3EyeCapture.git
cd PS3EyeCapture
```

Then download the upstream source dependency:

```powershell
.\\setup.ps1
```

The setup script clones the upstream source and its nested dependencies into `vendor\\PS3EyeDirectShow`.

The upstream source is placed under `vendor/PS3EyeDirectShow`. Its own nested dependencies are fetched recursively.

## Build status

This repository is an initial source project and has **not yet been compiled or hardware-tested**. The upstream project includes legacy Visual Studio project files and a libusb dependency; the exact build/link settings may need adjustment for the installed Visual Studio toolchain. Do not treat a successful clone as proof that the executable is ready.

Open `PS3EyeCapture.sln`, select **Release | x64**, then build. If Visual Studio reports missing v141 tools or a missing libusb library, share the exact error text so the project settings can be corrected for your machine.

## Run

Run the built executable from a console. It should list detected cameras and report capture FPS. Press any key to stop.

## Safety

This project does not install, replace, or modify Windows kernel drivers. It uses the already-installed USB driver and the upstream user-mode capture library.
