import 'package:fast_barcode_scanner_platform_interface/fast_barcode_scanner_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// A platform that implements nothing.
class _EmptyPlatform extends FastBarcodeScannerPlatform {}

/// Takes the place of a platform without extending it.
class _FalsePlatform implements FastBarcodeScannerPlatform {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const codec = FastBarcodeScannerHostApi.pigeonChannelCodec;
  const prefix =
      'dev.flutter.pigeon.fast_barcode_scanner_platform_interface.FastBarcodeScanner';

  final preview = PreviewConfiguration(
    textureId: 3,
    targetRotation: 90,
    height: 720,
    width: 1280,
    analysisWidth: 640,
    analysisHeight: 480,
  );
  final code = BarcodeData(type: BarcodeType.qr, value: 'JITSU1');

  /// The phone answers the next call of [method] with [reply], a list with the result, or with
  /// an error's code, message and details. Returns what it was called with.
  List<Object?> phoneAnswers(String method, List<Object?> reply) {
    final received = <Object?>[];
    final channel = BasicMessageChannel<Object?>(
      '${prefix}HostApi.$method',
      codec,
    );
    messenger.setMockDecodedMessageHandler<Object?>(channel, (message) async {
      received.add(message);
      return reply;
    });
    addTearDown(
      () => messenger.setMockDecodedMessageHandler<Object?>(channel, null),
    );
    return received;
  }

  /// The phone calls [method] of the app. Returns the app's reply, empty for "fine".
  Future<List<Object?>> phoneCalls(String method, List<Object?> args) async {
    ByteData? reply;
    await messenger.handlePlatformMessage(
      '${prefix}FlutterApi.$method',
      codec.encodeMessage(args),
      (data) => reply = data,
    );
    return codec.decodeMessage(reply)! as List<Object?>;
  }

  late PigeonFastBarcodeScanner scanner;
  setUp(() => scanner = PigeonFastBarcodeScanner());

  group('asks the phone', () {
    test('to open the camera', () async {
      final calls = phoneAnswers('initialize', [preview]);
      final opened = await scanner.init(
        [BarcodeType.qr, BarcodeType.pdf417],
        Resolution.hd1080,
        Framerate.fps60,
        DetectionMode.pauseVideo,
        CameraPosition.front,
        apiMode: IOSApiMode.vision,
        legacyImageCache: false,
        frameRing: true,
        frameRingCapacity: 8,
      );
      expect(opened, preview);
      expect(calls, [
        [
          ScannerConfiguration(
            types: [BarcodeType.qr, BarcodeType.pdf417],
            mode: DetectionMode.pauseVideo,
            resolution: Resolution.hd1080,
            framerate: Framerate.fps60,
            position: CameraPosition.front,
            apiMode: IOSApiMode.vision,
            legacyImageCache: false,
            frameRing: true,
            frameRingCapacity: 8,
          ),
        ],
      ]);
    });

    test('to change only what is given', () async {
      final calls = phoneAnswers('changeConfiguration', [preview]);
      expect(
        await scanner.changeConfiguration(framerate: Framerate.fps120),
        preview,
      );
      await scanner.changeConfiguration(
        types: [BarcodeType.ean13],
        resolution: Resolution.sd480,
        detectionMode: DetectionMode.continuous,
        position: CameraPosition.back,
      );
      expect(calls, [
        [UpdateConfiguration(framerate: Framerate.fps120)],
        [
          UpdateConfiguration(
            types: [BarcodeType.ean13],
            resolution: Resolution.sd480,
            mode: DetectionMode.continuous,
            position: CameraPosition.back,
          ),
        ],
      ]);
    });

    for (final (method, call)
        in <(String, Future<void> Function(FastBarcodeScannerPlatform))>[
      ('start', (scanner) => scanner.start()),
      ('stop', (scanner) => scanner.stop()),
      ('startDetector', (scanner) => scanner.startDetector()),
      ('stopDetector', (scanner) => scanner.stopDetector()),
      ('dispose', (scanner) => scanner.dispose()),
      ('clearCachedImage', (scanner) => scanner.clearCachedImage()),
    ]) {
      test('to $method', () async {
        final calls = phoneAnswers(method, [null]);
        await call(scanner);
        expect(calls, [null]);
      });
    }

    test('to switch the torch', () async {
      phoneAnswers('toggleTorch', [true]);
      expect(await scanner.toggleTorch(), isTrue);
      phoneAnswers('toggleTorch', [false]);
      expect(await scanner.toggleTorch(), isFalse);
    });

    test('for the codes in an image', () async {
      final image = ImageSourceData(
        imageBytes: Uint8List.fromList([1, 2]),
        useImagePicker: false,
      );
      final calls = phoneAnswers('scanImage', [
        [code, null],
      ]);
      expect(await scanner.scanImage(image), [code]);
      expect(calls, [
        [image],
      ]);
    });

    test('for the picture of a code or a frame', () async {
      final byCode = phoneAnswers('retrieveCachedImage', ['/tmp/code.jpg']);
      final byFrame = phoneAnswers('encodeFrame', [null]);
      expect(
        await scanner.retrieveCachedImage(code: 'JITSU1'),
        '/tmp/code.jpg',
      );
      expect(await scanner.encodeFrame(frameId: 12), isNull);
      expect(byCode, [
        ['JITSU1'],
      ]);
      expect(byFrame, [
        [12],
      ]);
    });

    test('and passes on its error', () async {
      phoneAnswers('start', ['NOT_INITIALIZED', 'Open the camera first', 'x']);
      await expectLater(
        scanner.start(),
        throwsA(
          isA<PlatformException>()
              .having((e) => e.code, 'code', 'NOT_INITIALIZED')
              .having((e) => e.message, 'message', 'Open the camera first')
              .having((e) => e.details, 'details', 'x'),
        ),
      );
    });
  });

  group('hears from the phone', () {
    test('which codes it sees', () async {
      final seen = <List<BarcodeData>>[];
      // before anybody listens
      expect(
        await phoneCalls('onBarcodesDetected', [
          [code],
        ]),
        isEmpty,
      );
      scanner.setOnDetectHandler(seen.add);
      expect(
        await phoneCalls('onBarcodesDetected', [
          [code, null],
        ]),
        isEmpty,
      );
      expect(seen, [
        [code],
      ]);
    });

    test('about a problem, until nobody listens any more', () async {
      final problems = <List<String?>>[];
      scanner.setOnErrorHandler(
        (code, message, details) => problems.add([code, message, details]),
      );
      const problem = [ScannerErrorCodes.sessionInterrupted, 'A call', null];
      expect(await phoneCalls('onError', problem), isEmpty);
      scanner.setOnErrorHandler(null);
      expect(await phoneCalls('onError', problem), isEmpty);
      expect(problems, [problem]);
    });
  });

  group('the platform in use', () {
    test('is the one that registers', () {
      final before = FastBarcodeScannerPlatform.instance;
      addTearDown(() => FastBarcodeScannerPlatform.instance = before);
      PigeonFastBarcodeScanner.registerWith();
      expect(
        FastBarcodeScannerPlatform.instance,
        allOf(isA<PigeonFastBarcodeScanner>(), isNot(same(before))),
      );
    });

    test('has to extend the interface', () {
      final before = FastBarcodeScannerPlatform.instance;
      expect(
        () => FastBarcodeScannerPlatform.instance = _FalsePlatform(),
        throwsA(isA<AssertionError>()),
      );
      expect(FastBarcodeScannerPlatform.instance, same(before));
    });

    for (final (name, call)
        in <(String, void Function(FastBarcodeScannerPlatform))>[
      (
        'init',
        (platform) => platform.init(
              const [],
              Resolution.sd480,
              Framerate.fps30,
              DetectionMode.continuous,
              CameraPosition.back,
            ),
      ),
      // the message says "resume" for start
      ('resume', (platform) => platform.start()),
      ('stop', (platform) => platform.stop()),
      ('startDetector', (platform) => platform.startDetector()),
      ('stopDetector', (platform) => platform.stopDetector()),
      ('dispose', (platform) => platform.dispose()),
      ('toggleTorch', (platform) => platform.toggleTorch()),
      ('changeConfiguration', (platform) => platform.changeConfiguration()),
      (
        'setOnDetectHandler',
        (platform) => platform.setOnDetectHandler((_) {}),
      ),
      (
        'scanImage',
        (platform) => platform.scanImage(ImageSourceData(useImagePicker: true)),
      ),
      (
        'retrieveCachedImage',
        (platform) => platform.retrieveCachedImage(code: 'JITSU1'),
      ),
      ('encodeFrame', (platform) => platform.encodeFrame(frameId: 1)),
      ('clearCachedImage', (platform) => platform.clearCachedImage()),
    ]) {
      test('says that $name is missing', () {
        expect(
          () => call(_EmptyPlatform()),
          throwsA(
            isA<UnimplementedError>().having(
              (e) => e.message,
              'message',
              '$name() has not been implemented',
            ),
          ),
        );
      });
    }
  });
}
