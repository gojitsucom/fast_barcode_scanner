# fast_barcode_scanner

Jitsu's fork of an open-source Flutter plugin that reads barcodes with the phone's camera (ML Kit on Android, Vision or AVFoundation on iOS). Our `scanner` package (`jitsu_scanner`) builds the scan screen of the driver and outbound apps on it. The driver app also imports it directly.

## Layout

Two Dart packages, each with its own version, changelog and Makefile, published to Jitsu's Nexus:

- `fast_barcode_scanner/`: the plugin.
  - `lib/src/camera_controller.dart`: `CameraController`, one shared instance per app. It opens, pauses and configures the camera and publishes its state and the codes in view.
  - `lib/src/barcode_camera.dart`: `BarcodeCamera`, the widget with the picture. Several mounted ones share one camera.
  - `lib/src/overlays/`: what lies on top: the scan frame, which filters the codes by position, the outline around a code, and a blur.
  - `android/`, `ios/`: the native code.
- `fast_barcode_scanner_platform_interface/`: what Dart and the native code say to each other. Pigeon generates the messages from `pigeons/barcode_api.dart` into Dart, Kotlin and Swift. Never edit the generated files.
- `docs/decisions/pr-review.md`: why the iOS session and the error handling are the way they are. Read it before you change either.

## Commands

Run them inside one of the two packages.

- Tests: `flutter test`. One file: `flutter test test/barcode_camera_test.dart`
- Analyse: `flutter analyze lib test`
- Format the files you change with `dart format <files>`, after `flutter pub get`: without it the formatter uses a newer style. Some older files are not formatted, so formatting everything adds noise.
- The plugin takes the platform package from Nexus, so a first `flutter pub get` needs access to it. To try a change of both packages together, point to the local one in a `pubspec_overrides.yaml`, which git ignores.
- No CI runs on pull requests. Run the tests of both packages yourself.
- `fast_barcode_scanner/android/src/test/` has Kotlin tests. The Swift code has none.

## Tests

- `test/support/fake_platform.dart` stands in for the phone. Call `useFakePlatform` first in `main`: the controller keeps the platform it was created with, so there is one per file.
- An open camera has a timer. Close the camera before a widget test ends, or open it in `setUp`, outside the test's own clock.
- The camera reports the size of its picture sideways (1280 x 720), while the picture and the corners of a code are upright.
- A test whose name starts with `BUG` records a known defect. Update it in the same change as the fix.

## Branches

`internal_release` is the branch we work on and release from. Branch from it and open the pull request into it. `main` is the unchanged original. A release raises `version` in `pubspec.yaml`, adds an entry to `CHANGELOG.md` and is published with `make publish`, the platform package first. The licence stays the original's.
