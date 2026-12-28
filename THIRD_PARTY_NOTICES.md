# Third-party notices and source licenses

PS3EyeCapture uses code from several upstream projects. Keep the corresponding license files with any source or binary distribution.

## AllanCat / PS3EyeDirectShow

- Repository: https://github.com/AllanCat/PS3EyeDirectShow
- License file: `vendor/PS3EyeDirectShow/LICENSE`
- The upstream repository identifies itself as GNU GPL version 3.
- This project links against the PS3 Eye driver library from that source tree. Distributing the resulting executable should be treated as a GPLv3-compliance matter; include corresponding source and the GPLv3 license text. The release packaging script includes a source snapshot and keeps the upstream license file.

## AllanCat / PS3EYEDriver

- Repository: https://github.com/AllanCat/PS3EYEDriver
- License file: `vendor/PS3EyeDirectShow/PS3EYEDriver/LICENSE`
- Its license notice identifies newly written code as MIT and code derived from the Linux OV534 driver as GPLv2 (or later as stated by the upstream Linux notice). Preserve that license file and source.

## libusb

- Repository: https://github.com/libusb/libusb
- License file: `vendor/PS3EyeDirectShow/libusb/COPYING`
- The checked-out source identifies libusb as GNU LGPL version 2.1. Preserve the license and corresponding source. If distributing a binary linked with libusb, check and meet the LGPL requirements that apply to the way it is linked.

## Microsoft AvsCamera sample-derived driver

- Repository: https://github.com/sirpatatoe2/avscamera_driver
- License file: `vendor/avscamera_driver/LICENSE`
- The driver repository carries the Microsoft Public License (MS-PL). Preserve its license and attribution notices.

## Important project licensing note

The upstream PS3EyeDirectShow dependency is GPLv3, and its PS3EYEDriver dependency includes GPL-derived code. The exact licensing of a combined executable depends on the way those components are incorporated and distributed. This repository does not add a blanket project license automatically. Before redistributing binaries to anyone, including through private sharing, the project maintainer should decide the license for their own contributions and verify that the complete distribution satisfies all upstream license terms. This notice is informational, not legal advice.

The `Package-Release.ps1` script places the corresponding source snapshot under `source/` and preserves the upstream license files so that recipients are not given only the application binary.