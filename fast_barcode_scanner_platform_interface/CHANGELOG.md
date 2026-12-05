## 4.0.0
- Breaks the Pigeon wire format: `BarcodeData` gained `frameId`. Native code from `fast_barcode_scanner` below 3.3.0 sends a `BarcodeData` this version cannot decode, so every detection fails. Use it only with `fast_barcode_scanner` 3.3.0 or later.
- Add `BarcodeData.frameId`, `ScannerConfiguration.legacyImageCache`, `ScannerConfiguration.frameRing` (null means off), `ScannerConfiguration.frameRingCapacity` and `FastBarcodeScannerPlatform.encodeFrame`.
- Source-breaking for custom implementations and fakes:
  - `FastBarcodeScannerPlatform.init` gained the named parameters `legacyImageCache`, `frameRing` and `frameRingCapacity`; overrides must declare all three.
  - `BarcodeData ==` and `hashCode` also compare `frameId`.
- Add the `meta` dependency the generated Pigeon code imports.

## 3.2.0
- Version bump to match fast_barcode_scanner 3.2.0. No API changes.

## 3.1.0
- Add `FastBarcodeScannerPlatform.setOnErrorHandler` so consumers can receive errors reported by the native side (previously only debug-printed).
- Add `ScannerErrorCodes` with the camera session lifecycle codes `SESSION_INTERRUPTED`, `SESSION_INTERRUPTION_ENDED` and `SESSION_START_FAILED`.

## 2.2.0
## 2.1.0

- Add 2 methods `retrieveCachedImage` and `clearCachedImage` which allow retrieving the cached image with the scanned code.

## 2.0.0-dev.2

- Refactoring
- Moved detections to separete event channel

## 2.0.0-dev.1

- Add ability to update the scanner configuration.
- Add ability to request a single image detection.

## 1.0.4

- Smaller code cleanups
- Updated CameraX and ML Kit to latest versions.

## 1.0.3

- Camera position now taken into account on Android.
- Fix DetectionMode.pauseDetection on Android.
- Updated CameraX to v1.1.0-alpha05

## 1.0.2

- Even more documentation.

## 1.0.1

- Updated documentation.

## 1.0.0

- Initial release.
