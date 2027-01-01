import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';

import '../fast_barcode_scanner.dart';

const maxFrameRingCapacity = 32;

class ScannerState {
  PreviewConfiguration? _previewConfig;
  ScannerConfiguration? _scannerConfig;
  bool _torch = false;
  Object? _error;

  PreviewConfiguration? get previewConfig => _previewConfig;

  ScannerConfiguration? get scannerConfig => _scannerConfig;

  bool get torchState => _torch;

  bool get isInitialized => _previewConfig != null;

  bool get hasError => _error != null;

  Object? get error => _error;
}

/// Middleman, handling the communication with native platforms.
///
/// Allows for custom backends.
abstract class CameraController {
  static final _instance = _CameraController._internal();

  factory CameraController() => _instance;

  /// The cumulated state of the barcode scanner.
  ///
  /// Contains information about the configuration, torch,
  /// and errors
  final state = ScannerState();

  /// reports most recently scanned codes
  ValueNotifier<List<BarcodeData>> get scannedBarcodes;

  /// the size of the image used by the native analysis system to scan the code
  /// scanned codes have coordinate information that is based on this image size
  Size? get analysisSize;

  /// A [ValueNotifier] for camera state events.
  ///
  ///
  final ValueNotifier<ScannerEvent> events =
      ValueNotifier(ScannerEvent.uninitialized);

  /// Informs the platform to initialize the camera.
  ///
  /// Events and errors are received via the current state's eventNotifier.
  Future<void> initialize({
    required List<BarcodeType> types,
    required Resolution resolution,
    required Framerate framerate,
    required CameraPosition position,
    required DetectionMode detectionMode,
    IOSApiMode? apiMode,
    bool legacyImageCache = true,
    bool frameRing = false,
    int frameRingCapacity = 16,
    OnDetectionHandler? onScan,
  });

  /// Stops the camera and disposes all associated resources.
  ///
  ///
  Future<void> dispose();

  /// Resumes the preview on the platform level.
  ///
  ///
  Future<void> resumeCamera();

  /// Pauses the preview on the platform level.
  ///
  ///
  Future<void> pauseCamera();

  /// Resumes the scanner on the platform level.
  ///
  ///
  Future<void> resumeScanner();

  /// Pauses the scanner on the platform level.
  ///
  ///
  Future<void> pauseScanner();

  /// Toggles the torch, if available.
  ///
  ///
  Future<bool> toggleTorch();

  /// Reconfigure the scanner.
  ///
  /// Can be called while running.
  Future<void> configure({
    List<BarcodeType>? types,
    Resolution? resolution,
    Framerate? framerate,
    DetectionMode? detectionMode,
    CameraPosition? position,
    OnDetectionHandler? onScan,
  });

  /// Analyze a still image, which can be chosen from an image picker.
  ///
  /// It is recommended to pause the live scanner before calling this.
  Future<List<BarcodeData>?> scanImage(ImageSourceData source);

  Future<String?> retrieveCachedImage(String code);

  Future<String?> encodeFrame(int frameId);

  Future<void> clearCachedImage();
}

class _CameraController implements CameraController {
  _CameraController._internal() : super();

  StreamSubscription? _scanSilencerSubscription;

  final FastBarcodeScannerPlatform _platform =
      FastBarcodeScannerPlatform.instance;

  @override
  final state = ScannerState();

  @override
  final events = ValueNotifier(ScannerEvent.uninitialized);

  static const scannedCodeTimeout = Duration(milliseconds: 250);
  DateTime? _lastScanTime;
  @override
  ValueNotifier<List<BarcodeData>> scannedBarcodes = ValueNotifier([]);

  @override
  Size? get analysisSize {
    final previewConfig = state.previewConfig;
    if (previewConfig != null) {
      return Size(previewConfig.analysisWidth.toDouble(),
          previewConfig.analysisHeight.toDouble());
    }
    return null;
  }

  /// Indicates if the torch is currently switching.
  ///
  /// Used to prevent command-spamming.
  bool _togglingTorch = false;

  /// The error a failed [toggleTorch] parked the scanner in, so a later
  /// successful toggle clears only its own failure and never one raised by
  /// another operation (a stopped detector, a paused camera).
  Object? _torchError;

  /// Indicates if the camera is currently configuring itself.
  ///
  /// Used to prevent command-spamming.
  bool _configuring = false;

  int _disposeGeneration = 0;

  /// User-defined handler, called when a barcode is detected
  OnDetectionHandler? _onScan;

  /// Curried function for [_onScan]. This ensures that each scan receipt is done
  /// consistently. We log [_lastScanTime] and update the [scannedBarcodes] ValueNotifier
  OnDetectionHandler _buildScanHandler(OnDetectionHandler? onScan) {
    return (barcodes) {
      _lastScanTime = DateTime.now();
      scannedBarcodes.value = barcodes;
      onScan?.call(barcodes);
    };
  }

  @override
  Future<void> initialize({
    required List<BarcodeType> types,
    required Resolution resolution,
    required Framerate framerate,
    required CameraPosition position,
    required DetectionMode detectionMode,
    IOSApiMode? apiMode,
    bool legacyImageCache = true,
    bool frameRing = false,
    int frameRingCapacity = 16,
    OnDetectionHandler? onScan,
  }) async {
    final generation = _disposeGeneration;
    try {
      if (frameRingCapacity < 1 || frameRingCapacity > maxFrameRingCapacity) {
        throw RangeError.range(
            frameRingCapacity, 1, maxFrameRingCapacity, 'frameRingCapacity');
      }
      final previewConfig = await _platform.init(
        types,
        resolution,
        framerate,
        detectionMode,
        position,
        apiMode: apiMode,
        legacyImageCache: legacyImageCache,
        frameRing: frameRing,
        frameRingCapacity: frameRingCapacity,
      );
      if (generation != _disposeGeneration) return;
      state._previewConfig = previewConfig;

      _onScan = _buildScanHandler(onScan);
      _scanSilencerSubscription?.cancel();
      _scanSilencerSubscription =
          Stream.periodic(scannedCodeTimeout).listen((event) {
        final scanTime = _lastScanTime;
        if (scanTime != null &&
            DateTime.now().difference(scanTime) > scannedCodeTimeout) {
          // it's been too long since we've seen a scanned code, clear the list
          scannedBarcodes.value = const <BarcodeData>[];
        }
      });

      _platform.setOnDetectHandler(_onDetectHandler);
      _platform.setOnErrorHandler(_onSessionError);

      state._scannerConfig = ScannerConfiguration(
        types: types,
        resolution: resolution,
        framerate: framerate,
        position: position,
        mode: detectionMode,
        apiMode: apiMode,
        legacyImageCache: legacyImageCache,
        frameRing: frameRing,
        frameRingCapacity: frameRingCapacity,
      );

      state._error = null;

      events.value = ScannerEvent.resumed;
    } catch (error) {
      if (generation == _disposeGeneration) {
        state._error = error;
        events.value = ScannerEvent.error;
      }
      rethrow;
    }
  }

  /// Maps session lifecycle failures reported by the native side onto the
  /// scanner state, so the UI can react instead of showing a frozen or black
  /// preview. Interruptions (backgrounding, calls, Siri, Split View) usually
  /// end on their own, so they are not treated as errors. On iOS, an
  /// interruption still active after a few seconds while in the foreground is
  /// reported as a start failure. Non-session error codes are already
  /// logged by the platform layer and must not tear down a healthy preview.
  void _onSessionError(
    String errorCode,
    String errorMessage,
    String? errorDetails,
  ) {
    switch (errorCode) {
      case ScannerErrorCodes.sessionStartFailed:
        state._error = errorDetails == null
            ? errorMessage
            : '$errorMessage ($errorDetails)';
        events.value = ScannerEvent.error;
        break;
      case ScannerErrorCodes.sessionInterruptionEnded:
        state._error = null;
        events.value = ScannerEvent.resumed;
        break;
      default:
        break;
    }
  }

  @override
  Future<void> dispose() async {
    _disposeGeneration++;
    _platform.setOnErrorHandler(null);
    try {
      await _platform.dispose();
    } catch (error) {
      // Ignore platform uninitialized errors
    }

    try {
      state._scannerConfig = null;
      state._previewConfig = null;
      state._torch = false;
      state._error = null;
      events.value = ScannerEvent.uninitialized;
      _scanSilencerSubscription?.cancel();
    } catch (error) {
      state._error = error;
      events.value = ScannerEvent.error;
      rethrow;
    }
  }

  @override
  Future<void> pauseCamera() async {
    try {
      await _platform.stop();
      events.value = ScannerEvent.paused;
    } catch (error) {
      state._error = error;
      events.value = ScannerEvent.error;
      rethrow;
    }
  }

  @override
  Future<void> resumeCamera() async {
    try {
      await _platform.start();
      events.value = ScannerEvent.resumed;
    } catch (error) {
      state._error = error;
      events.value = ScannerEvent.error;
      rethrow;
    }
  }

  @override
  Future<void> pauseScanner() async {
    try {
      await _platform.stopDetector();
    } catch (error) {
      state._error = error;
      events.value = ScannerEvent.error;
      rethrow;
    }
  }

  @override
  Future<void> resumeScanner() async {
    try {
      await _platform.startDetector();
    } catch (error) {
      state._error = error;
      events.value = ScannerEvent.error;
      rethrow;
    }
  }

  @override
  Future<bool> toggleTorch() async {
    if (!_togglingTorch) {
      _togglingTorch = true;

      try {
        state._torch = await _platform.toggleTorch();
        // A failed toggle parks the scanner in the error state (below), and
        // nothing else clears it short of re-initialising. Now that a retry
        // can succeed, take the scanner back out of the error state so the
        // preview is not replaced by the error view while the torch is on.
        // `resumed` is the best available restore: the pre-error event is not
        // kept, so a scanner that was paused when the toggle failed reports
        // resumed here (in-repo consumers only check for error).
        // Only the torch's own failure is cleared: an error another operation
        // raised (a stopped detector, a paused camera) is still unresolved and
        // must keep the error view up.
        if (_torchError != null && identical(state._error, _torchError)) {
          state._error = null;
          events.value = ScannerEvent.resumed;
        }
        _torchError = null;
      } catch (error) {
        _torchError = error;
        state._error = error;
        events.value = ScannerEvent.error;
        rethrow;
      } finally {
        // Reset on the error path too. Before, a thrown toggle left this flag
        // set for the life of the (singleton) controller, so every later
        // toggle returned the cached state without reaching the platform:
        // one failure disabled the torch for the whole process.
        _togglingTorch = false;
      }
    }

    return state._torch;
  }

  @override
  Future<void> configure({
    List<BarcodeType>? types,
    Resolution? resolution,
    Framerate? framerate,
    DetectionMode? detectionMode,
    CameraPosition? position,
    OnDetectionHandler? onScan,
  }) async {
    if (state.isInitialized && !_configuring) {
      final scannerConfig = state._scannerConfig!;
      _configuring = true;

      try {
        state._previewConfig = await _platform.changeConfiguration(
          types: types,
          resolution: resolution,
          framerate: framerate,
          detectionMode: detectionMode,
          position: position,
        );

        state._scannerConfig = scannerConfig.copyWith(
          types: types,
          resolution: resolution,
          framerate: framerate,
          mode: detectionMode,
          position: position,
        );

        if (onScan != null) {
          _onScan = _buildScanHandler(onScan);
        }
      } catch (error) {
        state._error = error;
        events.value = ScannerEvent.error;
        rethrow;
      } finally {
        _configuring = false;
      }
    }
  }

  @override
  Future<List<BarcodeData>?> scanImage(ImageSourceData source) async {
    return await _platform.scanImage(source);
  }

  @override
  Future<String?> retrieveCachedImage(String code) async {
    final reported = await _platform.retrieveCachedImage(code: code);
    return reported == null ? null : _localPath(reported);
  }

  @override
  Future<String?> encodeFrame(int frameId) async {
    final reported = await _platform.encodeFrame(frameId: frameId);
    return reported == null ? null : _localPath(reported);
  }

  /// The platforms report a plain path. A `file:` URL, which older iOS
  /// builds reported, is resolved rather than stripped of its scheme, since
  /// its path component is percent-encoded.
  static String _localPath(String reported) {
    if (!reported.startsWith("file:")) {
      return reported;
    }
    final uri = Uri.tryParse(reported);
    if (uri == null || uri.scheme != "file") {
      return reported;
    }
    try {
      return uri.toFilePath();
    } on Object {
      return reported;
    }
  }

  @override
  Future<void> clearCachedImage() async {
    await _platform.clearCachedImage();
  }

  void _onDetectHandler(List<BarcodeData> codes) {
    events.value = ScannerEvent.detected;
    _onScan?.call(codes);
  }
}

class ScannedBarcodes {
  final List<BarcodeData> barcodes;
  final DateTime scannedAt;

  ScannedBarcodes(this.barcodes) : scannedAt = DateTime.now();

  ScannedBarcodes.none() : this([]);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScannedBarcodes &&
          runtimeType == other.runtimeType &&
          barcodes == other.barcodes &&
          scannedAt == other.scannedAt;

  @override
  int get hashCode => barcodes.hashCode ^ scannedAt.hashCode;
}
