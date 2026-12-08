import 'dart:async';

import 'package:fast_barcode_scanner/fast_barcode_scanner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePlatform extends FastBarcodeScannerPlatform {
  bool? legacyImageCache;
  bool? frameRing;
  int? frameRingCapacity;
  Completer<PreviewConfiguration>? pendingInit;
  int stopCount = 0;
  Object? stopError;
  int changeConfigurationCount = 0;
  OnDetectionHandler? detectHandler;
  Object? changeConfigurationError;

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
  }) async {
    this.legacyImageCache = legacyImageCache;
    this.frameRing = frameRing;
    this.frameRingCapacity = frameRingCapacity;
    final pending = pendingInit;
    if (pending != null) return pending.future;
    return PreviewConfiguration(
      textureId: 0,
      targetRotation: 0,
      height: 1280,
      width: 720,
      analysisWidth: 720,
      analysisHeight: 1280,
    );
  }

  @override
  Future<PreviewConfiguration> changeConfiguration({
    List<BarcodeType>? types,
    Resolution? resolution,
    Framerate? framerate,
    DetectionMode? detectionMode,
    CameraPosition? position,
  }) async {
    changeConfigurationCount++;
    final error = changeConfigurationError;
    if (error != null) throw error;
    return _previewConfiguration;
  }

  @override
  Future<void> stop() async {
    stopCount++;
    final error = stopError;
    if (error != null) throw error;
  }

  @override
  Future<void> dispose() async {}

  @override
  void setOnDetectHandler(OnDetectionHandler handler) {
    detectHandler = handler;
  }

  @override
  void setOnErrorHandler(OnErrorHandler? handler) {}
}

final _previewConfiguration = PreviewConfiguration(
  textureId: 0,
  targetRotation: 0,
  height: 1280,
  width: 720,
  analysisWidth: 720,
  analysisHeight: 1280,
);

void main() {
  final fakePlatform = _FakePlatform();
  FastBarcodeScannerPlatform.instance = fakePlatform;
  final controller = CameraController();

  Future<void> initializeController() => controller.initialize(
        types: const [BarcodeType.qr],
        resolution: Resolution.hd720,
        framerate: Framerate.fps30,
        position: CameraPosition.back,
        detectionMode: DetectionMode.continuous,
      );

  tearDown(() {
    fakePlatform.pendingInit = null;
    fakePlatform.stopCount = 0;
    fakePlatform.stopError = null;
    fakePlatform.changeConfigurationCount = 0;
    fakePlatform.changeConfigurationError = null;
    return controller.dispose();
  });

  group('initialize', () {
    test('defaults to legacy image cache on and frame ring off', () async {
      await controller.initialize(
        types: const [BarcodeType.qr],
        resolution: Resolution.hd720,
        framerate: Framerate.fps30,
        position: CameraPosition.back,
        detectionMode: DetectionMode.continuous,
      );

      expect(fakePlatform.legacyImageCache, isTrue);
      expect(fakePlatform.frameRing, isFalse);
      expect(controller.state.scannerConfig?.frameRing, isFalse);
    });

    Future<void> initializeWithCapacity(int capacity) => controller.initialize(
          types: const [BarcodeType.qr],
          resolution: Resolution.hd720,
          framerate: Framerate.fps30,
          position: CameraPosition.back,
          detectionMode: DetectionMode.continuous,
          frameRing: true,
          frameRingCapacity: capacity,
        );

    test('rejects frameRingCapacity 0', () async {
      await expectLater(initializeWithCapacity(0), throwsArgumentError);
    });

    test('rejects frameRingCapacity 33', () async {
      await expectLater(initializeWithCapacity(33), throwsArgumentError);
      expect(controller.events.value, ScannerEvent.error);
      expect(controller.state.error, isA<RangeError>());
    });

    test('accepts frameRingCapacity 32', () async {
      await initializeWithCapacity(maxFrameRingCapacity);

      expect(fakePlatform.frameRingCapacity, 32);
    });

    test('forwards frameRing and legacyImageCache to the platform', () async {
      await controller.initialize(
        types: const [BarcodeType.qr],
        resolution: Resolution.hd720,
        framerate: Framerate.fps30,
        position: CameraPosition.back,
        detectionMode: DetectionMode.continuous,
        legacyImageCache: false,
        frameRing: true,
      );

      expect(fakePlatform.legacyImageCache, isFalse);
      expect(fakePlatform.frameRing, isTrue);
      expect(controller.state.scannerConfig?.frameRing, isTrue);
    });
  });

  group('configure', () {
    test('runs again after a failed configure', () async {
      await initializeController();
      fakePlatform.changeConfigurationError = Exception('NOT_RUNNING');
      await expectLater(controller.configure(), throwsException);

      fakePlatform.changeConfigurationError = null;
      await controller.configure();

      expect(fakePlatform.changeConfigurationCount, 2);
    });

    test('successful configure leaves an existing error alone', () async {
      await initializeController();
      fakePlatform.changeConfigurationError = Exception('NOT_RUNNING');
      await expectLater(controller.configure(), throwsException);
      final error = controller.state.error;

      fakePlatform.changeConfigurationError = null;
      await controller.configure();

      expect(controller.events.value, ScannerEvent.error);
      expect(controller.state.error, same(error));
    });

    test('configure without onScan keeps the scan handler', () async {
      final received = <List<BarcodeData>>[];
      await controller.initialize(
        types: const [BarcodeType.qr],
        resolution: Resolution.hd720,
        framerate: Framerate.fps30,
        position: CameraPosition.back,
        detectionMode: DetectionMode.continuous,
        onScan: received.add,
      );

      await controller.configure();
      fakePlatform.detectHandler!(
          [BarcodeData(type: BarcodeType.qr, value: 'x')]);

      expect(received, hasLength(1));
    });

    test('successful configure keeps paused state', () async {
      await initializeController();
      await controller.pauseCamera();

      await controller.configure();

      expect(controller.events.value, ScannerEvent.paused);
    });
  });

  group('BarcodeCamera(dispose: false) pause', () {
    const cameraA = BarcodeCamera(
        key: ValueKey('a'), types: [BarcodeType.qr], dispose: false);
    const cameraB = BarcodeCamera(
        key: ValueKey('b'), types: [BarcodeType.qr], dispose: false);

    Widget screen(List<Widget> cameras) =>
        MaterialApp(home: Stack(children: cameras));

    testWidgets('skips pause when newer camera mounted before init settles',
        (tester) async {
      final pending = Completer<PreviewConfiguration>();
      fakePlatform.pendingInit = pending;
      await tester.pumpWidget(screen([cameraA]));

      await tester.pumpWidget(screen([cameraB]));
      pending.complete(_previewConfiguration);
      await tester.pump();

      expect(fakePlatform.stopCount, 0);
      expect(controller.events.value, ScannerEvent.resumed);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      await controller.dispose();
    });

    testWidgets('skips pause when camera below is removed under newer one',
        (tester) async {
      await tester.pumpWidget(screen([cameraA]));
      await tester.pump();
      await tester.pumpWidget(screen([cameraA, cameraB]));
      await tester.pump();

      await tester.pumpWidget(screen([cameraB]));
      await tester.pump();

      expect(fakePlatform.stopCount, 0);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      await controller.dispose();
    });

    testWidgets('pauses after failed configure', (tester) async {
      await initializeController();
      fakePlatform.changeConfigurationError = Exception('NOT_RUNNING');
      await tester.pumpWidget(screen([cameraA]));
      await tester.pump();

      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      expect(fakePlatform.stopCount, 1);
      await controller.dispose();
    });
  });

  group('BarcodeCamera scan owner', () {
    final qr = BarcodeData(type: BarcodeType.qr, value: 'x');
    late List<String> received;

    setUp(() => received = []);

    Widget camera(String name) => BarcodeCamera(
          types: const [BarcodeType.qr],
          dispose: false,
          onScan: (_) => received.add(name),
        );

    Future<void> leave(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      await controller.dispose();
    }

    testWidgets('popped camera hands scans back to camera below',
        (tester) async {
      await tester.pumpWidget(MaterialApp(home: camera('x')));
      await tester.pump();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(MaterialPageRoute(builder: (_) => camera('y')));
      await tester.pumpAndSettle();

      fakePlatform.detectHandler!([qr]);
      navigator.pop();
      await tester.pumpAndSettle();
      fakePlatform.detectHandler!([qr]);

      expect(received, ['y', 'x']);
      expect(fakePlatform.stopCount, 0);
      await leave(tester);
    });

    testWidgets('replacing camera route sends scans to new camera',
        (tester) async {
      await tester.pumpWidget(MaterialApp(home: camera('x')));
      await tester.pump();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pushReplacement(MaterialPageRoute(builder: (_) => camera('y')));
      await tester.pumpAndSettle();

      fakePlatform.detectHandler!([qr]);

      expect(received, ['y']);
      expect(fakePlatform.stopCount, 0);
      await leave(tester);
    });
  });

  group('repeated initialize', () {
    testWidgets('leaves no periodic timer after dispose', (tester) async {
      Future<void> initialize() => controller.initialize(
            types: const [BarcodeType.qr],
            resolution: Resolution.hd720,
            framerate: Framerate.fps30,
            position: CameraPosition.back,
            detectionMode: DetectionMode.continuous,
          );

      await initialize();
      await initialize();
      await controller.dispose();
    });
  });

  group('dispose during initialize', () {
    test('a failed initialize leaves the disposed state alone', () async {
      final pending = Completer<PreviewConfiguration>();
      fakePlatform.pendingInit = pending;
      final initializing = controller.initialize(
        types: const [BarcodeType.qr],
        resolution: Resolution.hd720,
        framerate: Framerate.fps30,
        position: CameraPosition.back,
        detectionMode: DetectionMode.continuous,
      );

      await controller.dispose();
      pending.completeError(Exception('native NotInitialized'));

      await expectLater(initializing, throwsException);
      expect(controller.events.value, ScannerEvent.uninitialized);
      expect(controller.state.error, isNull);
    });

    test('an initialize that succeeds after dispose stays uninitialized',
        () async {
      final pending = Completer<PreviewConfiguration>();
      fakePlatform.pendingInit = pending;
      final initializing = controller.initialize(
        types: const [BarcodeType.qr],
        resolution: Resolution.hd720,
        framerate: Framerate.fps30,
        position: CameraPosition.back,
        detectionMode: DetectionMode.continuous,
      );

      await controller.dispose();
      pending.complete(PreviewConfiguration(
        textureId: 0,
        targetRotation: 0,
        height: 1280,
        width: 720,
        analysisWidth: 720,
        analysisHeight: 1280,
      ));

      await initializing;
      expect(controller.events.value, ScannerEvent.uninitialized);
      expect(controller.state.isInitialized, isFalse);
      expect(controller.state.error, isNull);
    });
  });

  group('BarcodeCamera', () {
    testWidgets('keeps legacy image cache on and frame ring off by default',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: BarcodeCamera(types: [BarcodeType.qr])),
      );
      await tester.pump();

      expect(fakePlatform.legacyImageCache, isTrue);
      expect(fakePlatform.frameRing, isFalse);
      expect(fakePlatform.frameRingCapacity, 16);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('forwards frameRing and legacyImageCache', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: BarcodeCamera(
            types: [BarcodeType.qr],
            frameRing: true,
            frameRingCapacity: 4,
            legacyImageCache: false,
          ),
        ),
      );
      await tester.pump();

      expect(fakePlatform.legacyImageCache, isFalse);
      expect(fakePlatform.frameRing, isTrue);
      expect(fakePlatform.frameRingCapacity, 4);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('dispose: false pauses once pending initialize succeeds',
        (tester) async {
      final pending = Completer<PreviewConfiguration>();
      fakePlatform.pendingInit = pending;
      await tester.pumpWidget(
        const MaterialApp(
          home: BarcodeCamera(types: [BarcodeType.qr], dispose: false),
        ),
      );

      await tester.pumpWidget(const SizedBox());
      expect(fakePlatform.stopCount, 0);
      pending.complete(PreviewConfiguration(
        textureId: 0,
        targetRotation: 0,
        height: 1280,
        width: 720,
        analysisWidth: 720,
        analysisHeight: 1280,
      ));
      await tester.pump();

      expect(fakePlatform.stopCount, 1);
      expect(controller.events.value, ScannerEvent.paused);
      await controller.dispose();
    });

    testWidgets('dispose: false after failed initialize throws nothing',
        (tester) async {
      final pending = Completer<PreviewConfiguration>();
      fakePlatform.pendingInit = pending;
      fakePlatform.stopError = Exception('NOT_INITIALIZED');
      await tester.pumpWidget(
        const MaterialApp(
          home: BarcodeCamera(types: [BarcodeType.qr], dispose: false),
        ),
      );

      await tester.pumpWidget(const SizedBox());
      pending.completeError(Exception('native NotInitialized'));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(fakePlatform.stopCount, 0);
    });

    testWidgets('dispose: false pause failure throws nothing', (tester) async {
      fakePlatform.stopError = Exception('NOT_INITIALIZED');
      await tester.pumpWidget(
        const MaterialApp(
          home: BarcodeCamera(types: [BarcodeType.qr], dispose: false),
        ),
      );
      await tester.pump();

      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      expect(tester.takeException(), isNull);
      await controller.dispose();
    });

    testWidgets('unmounted before initialize settles throws nothing',
        (tester) async {
      final pending = Completer<PreviewConfiguration>();
      fakePlatform.pendingInit = pending;
      await tester.pumpWidget(
        const MaterialApp(home: BarcodeCamera(types: [BarcodeType.qr])),
      );

      await tester.pumpWidget(const SizedBox());
      pending.completeError(Exception('native NotInitialized'));
      await tester.pump();

      expect(tester.takeException(), isNull);
    });
  });
}
