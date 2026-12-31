import 'package:fast_barcode_scanner/fast_barcode_scanner.dart';
import 'package:flutter_test/flutter_test.dart';

/// The phone's side of the plugin. It writes down what it is asked for, answers at once, and fails
/// where a test says so.
class FakePlatform extends FastBarcodeScannerPlatform {
  final calls = <String>[];

  /// The settings of every camera that was opened.
  final openings = <Map<String, Object?>>[];

  /// The settings of every change of a running camera, without those left out.
  final changes = <Map<String, Object>>[];

  /// What a call throws, by its name in [calls].
  final failures = <String, Object>{};

  /// What a call waits for before it answers, by its name in [calls].
  final delays = <String, Future<void>>{};

  /// The phone holds the picture upright, so its long side is the height.
  PreviewConfiguration preview = previewOf(width: 1280, height: 720);
  bool torch = false;

  OnDetectionHandler? _detect;
  OnErrorHandler? _error;

  /// The camera sees these codes.
  void detect(List<BarcodeData> codes) => _detect!(codes);

  /// The phone reports a problem with the camera.
  void report(String code, String message, [String? details]) =>
      _error?.call(code, message, details);

  void reset() {
    calls.clear();
    openings.clear();
    changes.clear();
    failures.clear();
    delays.clear();
    preview = previewOf(width: 1280, height: 720);
    torch = false;
  }

  Future<T> _answer<T>(String call, T Function() value) async {
    calls.add(call);
    await delays[call];
    final failure = failures[call];
    if (failure != null) throw failure;
    return value();
  }

  @override
  Future<PreviewConfiguration> init(
    List<BarcodeType> types,
    Resolution resolution,
    Framerate framerate,
    DetectionMode detectionMode,
    CameraPosition position, {
    IOSApiMode? apiMode,
    bool? legacyImageCache,
    bool? frameRing,
    int? frameRingCapacity,
  }) {
    openings.add({
      'types': types,
      'resolution': resolution,
      'framerate': framerate,
      'mode': detectionMode,
      'position': position,
      'apiMode': apiMode,
      'legacyImageCache': legacyImageCache,
      'frameRing': frameRing,
      'frameRingCapacity': frameRingCapacity,
    });
    return _answer('init', () => preview);
  }

  @override
  Future<PreviewConfiguration> changeConfiguration({
    List<BarcodeType>? types,
    Resolution? resolution,
    Framerate? framerate,
    DetectionMode? detectionMode,
    CameraPosition? position,
  }) {
    changes.add({
      if (types != null) 'types': types,
      if (resolution != null) 'resolution': resolution,
      if (framerate != null) 'framerate': framerate,
      if (detectionMode != null) 'mode': detectionMode,
      if (position != null) 'position': position,
    });
    return _answer('changeConfiguration', () => preview);
  }

  @override
  Future<void> start() => _answer('start', () {});

  @override
  Future<void> stop() => _answer('stop', () {});

  @override
  Future<void> startDetector() => _answer('startDetector', () {});

  @override
  Future<void> stopDetector() => _answer('stopDetector', () {});

  @override
  Future<void> dispose() => _answer('dispose', () {});

  @override
  Future<bool> toggleTorch() => _answer('toggleTorch', () => torch = !torch);

  @override
  void setOnDetectHandler(OnDetectionHandler handler) => _detect = handler;

  @override
  void setOnErrorHandler(OnErrorHandler? handler) => _error = handler;
}

/// A camera picture of [width] x [height], which is also what the codes' corners refer to.
PreviewConfiguration previewOf({required int width, required int height}) =>
    PreviewConfiguration(
      textureId: 7,
      targetRotation: 0,
      width: width,
      height: height,
      analysisWidth: width,
      analysisHeight: height,
    );

/// A code whose outline is [left], [top], [right], [bottom] in the camera's picture.
BarcodeData codeAt(
  int left,
  int top,
  int right,
  int bottom, {
  String value = 'JITSU1',
}) =>
    BarcodeData(
      type: BarcodeType.code128,
      value: value,
      cornerPoints: [
        PointData(x: left, y: top),
        PointData(x: right, y: top),
        PointData(x: right, y: bottom),
        PointData(x: left, y: bottom),
      ],
    );

/// Puts [fake] in place of the phone and leaves the one [CameraController] of the app clean after
/// every test. Call it first in `main`: the controller keeps the platform it was created with.
CameraController useFakePlatform(FakePlatform fake) {
  FastBarcodeScannerPlatform.instance = fake;
  final controller = CameraController();
  tearDown(() async {
    fake.reset();
    await controller.dispose();
    controller.scannedBarcodes.value = const [];
    fake.reset();
  });
  return controller;
}

extension StartCamera on CameraController {
  Future<void> open({
    List<BarcodeType> types = const [BarcodeType.code128],
    OnDetectionHandler? onScan,
  }) =>
      initialize(
        types: types,
        resolution: Resolution.hd720,
        framerate: Framerate.fps30,
        position: CameraPosition.back,
        detectionMode: DetectionMode.continuous,
        onScan: onScan,
      );
}
