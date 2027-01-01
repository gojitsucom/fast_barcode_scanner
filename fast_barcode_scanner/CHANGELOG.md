## 3.3.1
- `toggleTorch` resets its in-flight guard when the platform call throws, so one failed toggle no longer disables the torch for the rest of the process
- A torch toggle that succeeds after a failed one clears the error state the failure left behind (`ScannerEvent.error` → `resumed`)

## 3.3.0
- Requires `fast_barcode_scanner_platform_interface` 4.0.0, which breaks the Pigeon wire format of older native code.
- `BarcodeData.frameId` and `CameraController.encodeFrame(frameId)` to encode the camera frame a code was read from. `initialize` and `BarcodeCamera` take `legacyImageCache` (default `true`) to keep the per-code image cache.
- The frame ring is opt-in: `initialize` and `BarcodeCamera` take `frameRing` (default `false`). Off, the ring copies and holds no frame, codes carry `frameId: null` and `encodeFrame` returns null.
- `frameRing`, `frameRingCapacity` and `legacyImageCache` apply only when `initialize` creates the camera. A repeated `initialize` without `dispose()` that succeeds keeps the values the camera was created with, like the iOS `apiMode`. Call `dispose()` before changing them. On Android a failed `initialize` releases the camera and clears the frame ring, so the next `initialize` applies its own values.
- With `frameRing: true`, Android and iOS (Vision) keep the last `frameRingCapacity` frames (default 16, 1 to `maxFrameRingCapacity` 32; outside that range `initialize` throws and sets `ScannerEvent.error`, native code clamps to it) that yielded codes in memory, downscaled to a long edge of at most 1280 px. A frame with the same codes as the newest one replaces it only within 500 ms of that frame, then takes a new id. `encodeFrame` writes the frame as JPEG (quality 85) and returns its path, or null once the frame has left the ring. The iOS AVFoundation path reports no `frameId`.
- `encodeFrame` rethrows platform errors without putting the scanner into its error state.
- `scanImage` and `retrieveCachedImage` rethrow platform errors without putting the scanner into its error state, so a failure no longer swaps the live preview for the error widget.
- Android: a frame whose copy fails is dropped and logged instead of crashing the app.
- `BarcodeCamera` closed before its `initialize` settles no longer throws an uncaught "This widget has been unmounted" error.
- `BarcodeCamera(dispose: false)` unmounted pauses the camera once its `initialize` or `configure` settles. It pauses only while the camera is initialized and no other `BarcodeCamera` is mounted. A failed pause no longer throws an uncaught error.
- Several mounted `BarcodeCamera`s share one camera. Scans go to the `onScan` of the most recently mounted one that is still mounted. Popping a `dispose: false` camera route hands scans back to the camera below, but the camera keeps the popped camera's types, resolution, framerate and position until the camera below configures again. A covered, offstage or kept-alive camera that was mounted last still receives scans.
- `CameraController.configure` works again after a failed `configure`; before, every later call was silently skipped. A successful retry does not clear an earlier error.
- `CameraController.configure` without `onScan` keeps the current scan handler; before, it dropped it and no `BarcodeCamera` got scans.
- An `initialize` that fails or completes after `dispose()` started no longer sets the controller's error or state; `events` stays `uninitialized`.
- Source-breaking for custom implementations and fakes:
  - `FastBarcodeScannerPlatform.init` gained the named parameters `legacyImageCache`, `frameRing` and `frameRingCapacity`; overrides must declare all three.
  - `CameraController.encodeFrame` is a new abstract member; classes that implement `CameraController` must add it.
  - Abstract `CameraController.initialize` gained the named parameters `legacyImageCache`, `frameRing` and `frameRingCapacity`; classes that implement `CameraController` must add them.
  - `BarcodeData ==` and `hashCode` also compare `frameId`.

## 3.2.4
- Android: fix the fatal `IllegalArgumentException` "No available camera can be found" when the scanner opens (MOB-4120). The camera bind ran in a CameraX listener on the main looper with no try/catch. It now checks that a camera matches the selector first. A missing camera fails `initialize` with code `NO_INPUT_DEVICE`. Any other load error fails `initialize` with code `UNKNOWN` instead of crashing. Its details carry the exception's stack trace.
- Android: `initialize`, `start` and `changeConfiguration` failures now reach Dart with the `ScannerException` codes, such as `UNAUTHORIZED`, `NO_INPUT_DEVICE`, `NOT_INITIALIZED`, `NO_ACTIVITY` and `UNKNOWN`. They used to carry the Kotlin class name as the code: `Unauthorized` is now `UNAUTHORIZED`.
- Android: a failed `initialize` releases its camera, so a retry builds a new camera from the retry's configuration instead of reusing the failed one. Releasing a camera now also shuts down its analysis thread and closes its ML Kit scanner.
- Android: `dispose()` during `initialize` now fails that `initialize` with `NOT_INITIALIZED` instead of binding a camera no plugin owns.

## 3.2.3
- iOS: fix the `NSGenericException` crash "startRunning may not be called between calls to beginConfiguration and commitConfiguration" in `Camera.start()` (MOB-3960). Each preview view set its layer's session on the main thread. AVFoundation reconfigures the session for that, which could overlap `startRunning` on the session queue when the scanner reopened. The camera now owns one preview layer and attaches it on the session queue before the first start. Preview views only host that layer. A newer preview view takes it from an older one, and the older one takes it back once the newer one lets it go.
- iOS: fix the `SIGTRAP` crash "Double value cannot be converted to Int because it is either infinite or NaN" when a barcode is detected (MOB-4118). Preview layer point conversion can return NaN or infinity. Barcodes now report no corners in that case instead of trapping.

## 3.2.2
- iOS: `retrieveCachedImage` returns the cached frame's path. It used to return the frame's `file:` URL with the scheme removed, whose path is percent-encoded: a value with `|` (an OSM DataMatrix) came back as `…%7C….jpeg` while the file was named with the `|`, so callers found no file and posted no photo. The file now gets a name of its own (a UUID) instead of the value, so a value with `/`, or one too long for a file name, can be cached too, and the cache map is guarded by a lock, since it is written on the capture queue and read on the platform thread.
- Dart: a `file:` URL reported by an older native build is resolved to its path instead of having its scheme stripped.

## 3.2.1
- `CameraController.clearCachedImage()` no longer disposes the camera. It only clears the cached images. Previously it also called the platform `dispose()`, which stopped whichever camera was open at the time while the Dart state still reported it initialized, leaving a frozen preview. Callers that relied on it to shut the camera down must call `dispose()` instead.

## 3.2.0
- iOS: fix the `NSGenericException` crash "startRunning may not be called between calls to beginConfiguration and commitConfiguration". `changeConfiguration` now runs on the serial session queue so it cannot overlap a session start, and the configuration is always committed, even when adding the camera input fails.

## 3.1.0
- iOS: detect and recover from capture session interruptions instead of showing a silent black preview. The camera now observes `AVCaptureSessionWasInterrupted`/`InterruptionEnded`, verifies that `startRunning` actually took effect, revives the session on foreground, and reports failures to Dart as `ScannerEvent.error` (rendered via `BarcodeCamera.onError`), clearing the error automatically when the session resumes.
- iOS: run session start/stop on the serial session queue instead of the global concurrent queue.
- iOS: re-initializing while a camera instance already exists now ensures its session is running instead of silently returning a stopped session's configuration.

## 3.0.2
## 3.0.1
- Fix camera preview ios

## 3.0.0
- Migrate to Pigeon for platform communication

## 2.6.1
- Use `context` directly from `pluginBinding` instead of `camera`'s context in `clearCachedImage`

## 2.6.0
- Update MLKit Barcode Scanning version for Android

## 2.5.0
- Remove clearImageCache() from `CameraController`'s dispose method.

## 2.4.6
- Add android namespace

## 2.4.4
## 2.4.3
## 2.4.2

- Return when camera is already initialized and during `stop()`

## 2.3.1

- move clear cache before disposing of controller

## 2.3.0
## 2.2.2

- Add 2 methods `retrieveCachedImage` and `clearCachedImage` which allow retrieving the cached image with the scanned code.

## 2.1.0
- Add flutter exception handling, safe set state for barcode camera

## 2.0.0-dev.10
- Update nexus to gojitsu

## 2.0.0-dev.9
- fix android build

## 2.0.0-dev.8
- Fix iOS freezing issue

## 2.0.0-dev.7
- Fix error handling for iOS Vision scanner

## 2.0.0-dev.2

- Analyze still images from binary or native image pickers on iOS and Android
- Added options to customize the QR scanner: sensingColor, backgroundColor, cutOutShape, cutOutBorderColor
- Added first tests
- Even more refactoring
- Simplified Readme

## 2.0.0-dev.1

- Added ability to change the scanner configuration while running
- Restructured and simplified native code on iOS and Android
- Fully implemented error handling
- UPC-A is now correctly reported on iOS (EAN-13 with a leading 0 is regarded as UPC-A).
- Massively improved sample app with controls over all features.
- Updated CameraX and ML Kit to the newest versions

## 1.1.4

- Fixes `pauseDetector` on iOS
- Fixes no error reported when permissions are denied on Android
- Updates CameraX (compileSdk is now 31)

## 1.1.3

- Remove references to FlutterActivity (required by local_auth package)

## 1.1.2

- Fixed a bug where the app would crash when denying permissions on iOS.
- Smaller code cleanups
- Updated CameraX and ML Kit to latest versions.

## 1.1.1

- Camera position now taken into account on Android.
- Fix DetectionMode.pauseDetection on Android.
- Updated CameraX to v1.1.0-alpha05

## 1.1.0

- Relaxed kotlin version to 1.3.50
- Updated MLKit version (16.1.2)
- The camera state now contains the torch state (on/off)
- Fixed toggling the torch in the example project

## 1.0.2

- Even more documentation.

## 1.0.1

- Updated documentation.

## 1.0.0

- Initial pre-release.
