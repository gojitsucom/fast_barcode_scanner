import 'package:fast_barcode_scanner/fast_barcode_scanner.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

typedef ErrorCallback = Widget Function(BuildContext context, Object? error);

Widget _defaultOnError(BuildContext context, Object? error) {
  return Padding(
    padding: const EdgeInsets.all(8.0),
    child: Center(
      child: Text(
        "Error:\n$error",
        style: const TextStyle(color: Colors.white),
      ),
    ),
  );
}

/// The main class connecting the platform code to the UI.
///
/// This class is used in the widget tree and connects to the camera
/// as soon as didChangeDependencies gets called.
class BarcodeCamera extends StatefulWidget {
  const BarcodeCamera({
    Key? key,
    required this.types,
    this.mode = DetectionMode.pauseVideo,
    this.resolution = Resolution.hd720,
    this.framerate = Framerate.fps30,
    this.position = CameraPosition.back,
    this.apiMode,
    this.legacyImageCache = true,
    this.frameRing = false,
    this.frameRingCapacity = 16,
    this.onScan,
    this.children = const [],
    this.dispose = true,
    ErrorCallback? onError,
  })  : assert(frameRingCapacity >= 1 &&
            frameRingCapacity <= maxFrameRingCapacity),
        onError = onError ?? _defaultOnError,
        super(key: key);

  final List<BarcodeType> types;
  final Resolution resolution;
  final Framerate framerate;
  final DetectionMode mode;
  final CameraPosition position;
  final IOSApiMode? apiMode;
  final bool legacyImageCache;

  final bool frameRing;
  final int frameRingCapacity;
  final OnDetectionHandler? onScan;
  final List<Widget> children;
  final ErrorCallback onError;
  final bool dispose;

  @override
  BarcodeCameraState createState() => BarcodeCameraState();
}

class BarcodeCameraState extends State<BarcodeCamera> {
  static final _owners = <BarcodeCameraState>[];

  static void _dispatchScan(List<BarcodeData> barcodes) {
    if (_owners.isEmpty) return;
    _owners.last.widget.onScan?.call(barcodes);
  }

  var _opacity = 0.0;
  var showingError = false;
  Future<void> _configuration = Future.value();

  final cameraController = CameraController();

  @override
  void initState() {
    super.initState();
    _owners.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final configurationFuture = cameraController.state.isInitialized
        ? cameraController.configure(
            types: widget.types,
            resolution: widget.resolution,
            framerate: widget.framerate,
            position: widget.position,
            onScan: _dispatchScan,
          )
        : cameraController.initialize(
            types: widget.types,
            resolution: widget.resolution,
            framerate: widget.framerate,
            position: widget.position,
            detectionMode: widget.mode,
            onScan: _dispatchScan,
            apiMode: widget.apiMode,
            legacyImageCache: widget.legacyImageCache,
            frameRing: widget.frameRing,
            frameRingCapacity: widget.frameRingCapacity,
          );

    _configuration = configurationFuture;
    configurationFuture
        .whenComplete(() => _safeSetState(() => _opacity = 1.0))
        .onError((error, stackTrace) => _safeSetState(() => showingError = true));

    cameraController.events.addListener(onScannerEvent);
  }

  void onScan(List<BarcodeData> barcodes) {
    widget.onScan?.call(barcodes);
  }

  void onScannerEvent() {
    if (!mounted) {
      return;
    }
    if (cameraController.events.value != ScannerEvent.error && showingError) {
      _safeSetState(() => showingError = false);
    } else if (cameraController.events.value == ScannerEvent.error) {
      _safeSetState(() => showingError = true);
    }
  }

  @override
  void dispose() {
    _owners.remove(this);
    if (widget.dispose) {
      cameraController.dispose();
    } else {
      _configuration
          .catchError((Object _) {})
          .then((_) => _pauseUnlessShownElsewhere())
          .catchError((Object _) {});
    }

    cameraController.events.removeListener(onScannerEvent);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cameraState = cameraController.state;
    return ColoredBox(
      color: Colors.black,
      child: AnimatedOpacity(
        opacity: _opacity,
        duration: const Duration(milliseconds: 260),
        child: cameraController.events.value == ScannerEvent.error
            ? widget.onError(
                context,
                cameraState.error ?? "Unknown error occurred",
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  if (cameraState.isInitialized)
                    _buildPreview(cameraState.previewConfig!),
                  ...widget.children
                ],
              ),
      ),
    );
  }

  Widget _buildPreview(PreviewConfiguration config) {
    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: config.height.toDouble(),
        height: config.width.toDouble(),
        child: Builder(
          builder: (_) {
            switch (defaultTargetPlatform) {
              case TargetPlatform.android:
                return Texture(
                  textureId: config.textureId,
                  filterQuality: FilterQuality.none,
                );
              case TargetPlatform.iOS:
                return const UiKitView(
                  viewType: "fast_barcode_scanner.preview",
                  creationParamsCodec: StandardMessageCodec(),
                );
              default:
                throw UnsupportedError("Unsupported platform");
            }
          },
        ),
      ),
    );
  }

  Future<void> _pauseUnlessShownElsewhere() async {
    if (_owners.isNotEmpty || !cameraController.state.isInitialized) {
      return;
    }
    await cameraController.pauseCamera();
  }

  void _safeSetState(VoidCallback fn) {
    if (mounted) {
      setState(fn);
    }
  }
}
