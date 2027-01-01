import 'dart:async';

import 'package:fast_barcode_scanner/fast_barcode_scanner.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_platform.dart';

void main() {
  final phone = FakePlatform();
  final camera = useFakePlatform(phone);

  // first in this file, because closing the camera would hide a wrong start
  test('the camera starts closed, with the torch off', () {
    expect(camera.events.value, ScannerEvent.uninitialized);
    expect(camera.state.isInitialized, isFalse);
    expect(camera.state.hasError, isFalse);
    expect(camera.state.torchState, isFalse);
    expect(camera.scannedBarcodes.value, isEmpty);
  });

  group('opening', () {
    test('asks the phone for what the caller wants, else for the defaults',
        () async {
      await camera.open(types: [BarcodeType.qr, BarcodeType.ean8]);
      expect(phone.openings, [
        {
          'types': [BarcodeType.qr, BarcodeType.ean8],
          'resolution': Resolution.hd720,
          'framerate': Framerate.fps30,
          'mode': DetectionMode.continuous,
          'position': CameraPosition.back,
          'apiMode': null,
          'legacyImageCache': true,
          'frameRing': false,
          'frameRingCapacity': 16,
        }
      ]);
      expect(camera.events.value, ScannerEvent.resumed);
    });

    test('works again after it failed', () async {
      phone.failures['init'] = StateError('no camera');
      await expectLater(camera.open(), throwsStateError);
      expect(camera.events.value, ScannerEvent.error);
      expect(camera.state.hasError, isTrue);
      expect(camera.state.isInitialized, isFalse);

      phone.failures.clear();
      await camera.open();
      expect(camera.events.value, ScannerEvent.resumed);
      expect(camera.state.hasError, isFalse);
      expect(camera.state.isInitialized, isTrue);
    });
  });

  group('the size of the picture', () {
    test('is known once the camera runs', () async {
      expect(camera.analysisSize, isNull);
      await camera.open();
      expect(camera.analysisSize, const Size(1280, 720));
      await camera.dispose();
      expect(camera.analysisSize, isNull);
    });

    test('follows a new configuration', () async {
      await camera.open();
      phone.preview = previewOf(width: 1920, height: 1080);
      await camera.configure(resolution: Resolution.hd1080);
      expect(camera.analysisSize, const Size(1920, 1080));
      expect(camera.state.scannerConfig!.resolution, Resolution.hd1080);
      // what wasn't mentioned stays
      expect(camera.state.scannerConfig!.framerate, Framerate.fps30);
      expect(camera.state.scannerConfig!.types, [BarcodeType.code128]);
    });
  });

  group('the camera and the scanner', () {
    test('pause and go on', () async {
      await camera.open();
      phone.calls.clear();

      await camera.pauseCamera();
      expect(camera.events.value, ScannerEvent.paused);
      await camera.resumeCamera();
      expect(camera.events.value, ScannerEvent.resumed);
      await camera.pauseScanner();
      await camera.resumeScanner();
      // the preview goes on while only the scanner pauses
      expect(camera.events.value, ScannerEvent.resumed);
      expect(phone.calls, ['stop', 'start', 'stopDetector', 'startDetector']);
      expect(camera.state.hasError, isFalse);
    });

    for (final (call, action) in <(String, Future<void> Function())>[
      ('stop', camera.pauseCamera),
      ('start', camera.resumeCamera),
      ('stopDetector', camera.pauseScanner),
      ('startDetector', camera.resumeScanner),
    ]) {
      test('report an error of $call and pass it on', () async {
        await camera.open();
        final failure = StateError(call);
        phone.failures[call] = failure;
        await expectLater(action(), throwsA(same(failure)));
        expect(camera.events.value, ScannerEvent.error);
        expect(camera.state.hasError, isTrue);
        expect(camera.state.error, same(failure));
      });
    }
  });

  group('the torch', () {
    test('goes on and off, and is off after the camera closed', () async {
      await camera.open();
      expect(camera.state.torchState, isFalse);
      expect(await camera.toggleTorch(), isTrue);
      expect(camera.state.torchState, isTrue);
      expect(await camera.toggleTorch(), isFalse);
      expect(await camera.toggleTorch(), isTrue);
      await camera.dispose();
      expect(camera.state.torchState, isFalse);
    });

    test('switches once for two quick taps', () async {
      await camera.open();
      phone.calls.clear();
      final switched = Completer<void>();
      phone.delays['toggleTorch'] = switched.future;

      final first = camera.toggleTorch();
      // the second tap gets the state before the switch
      expect(await camera.toggleTorch(), isFalse);
      switched.complete();
      expect(await first, isTrue);
      expect(phone.calls, ['toggleTorch']);
    });
  });

  group('a new configuration', () {
    test('sends what changes and keeps the rest', () async {
      await camera.open();
      await camera.configure(
        types: [BarcodeType.qr],
        detectionMode: DetectionMode.pauseVideo,
        position: CameraPosition.front,
      );
      expect(phone.changes, [
        {
          'types': [BarcodeType.qr],
          'mode': DetectionMode.pauseVideo,
          'position': CameraPosition.front,
        },
      ]);
      final config = camera.state.scannerConfig!;
      expect(config.types, [BarcodeType.qr]);
      expect(config.mode, DetectionMode.pauseVideo);
      expect(config.position, CameraPosition.front);
      expect(config.resolution, Resolution.hd720);
    });

    test('can send the codes to somebody else', () async {
      final before = <List<BarcodeData>>[], after = <List<BarcodeData>>[];
      await camera.open(onScan: before.add);
      await camera.configure(onScan: after.add);
      final code = codeAt(100, 100, 200, 150);
      phone.detect([code]);
      expect(before, isEmpty);
      expect(after, [
        [code]
      ]);
      expect(camera.scannedBarcodes.value, [code]);
    });

    test('waits for an open camera', () async {
      await camera.configure(resolution: Resolution.hd4k);
      expect(phone.calls, isEmpty);
      expect(camera.state.scannerConfig, isNull);
    });

    test('is dropped while another one is under way', () async {
      await camera.open();
      phone.calls.clear();
      final changed = Completer<void>();
      phone.delays['changeConfiguration'] = changed.future;

      final first = camera.configure(resolution: Resolution.hd1080);
      await camera.configure(resolution: Resolution.hd4k);
      changed.complete();
      await first;
      expect(phone.calls, ['changeConfiguration']);
      expect(camera.state.scannerConfig!.resolution, Resolution.hd1080);
    });

    test('that fails keeps the old one', () async {
      await camera.open();
      phone.failures['changeConfiguration'] = StateError('busy');
      await expectLater(
        camera.configure(framerate: Framerate.fps60),
        throwsStateError,
      );
      expect(camera.events.value, ScannerEvent.error);
      expect(camera.state.error, isStateError);
      expect(camera.state.scannerConfig!.framerate, Framerate.fps30);
    });
  });

  group('scanned codes', () {
    test('reach the caller and the overlays, and go after a moment', () async {
      final seen = <List<BarcodeData>>[];
      await camera.open(onScan: seen.add);
      expect(camera.scannedBarcodes.value, isEmpty);

      // the controller reads the real clock, so this takes up to half a second
      final since = Stopwatch()..start();
      final code = codeAt(100, 100, 200, 150);
      phone.detect([code]);
      expect(camera.events.value, ScannerEvent.detected);
      expect(seen, [
        [code]
      ]);
      expect(camera.scannedBarcodes.value, [code]);

      final gone = Completer<void>();
      camera.scannedBarcodes.addListener(gone.complete);
      addTearDown(() => camera.scannedBarcodes.removeListener(gone.complete));
      await gone.future.timeout(const Duration(seconds: 5));
      expect(camera.scannedBarcodes.value, isEmpty);
      expect(since.elapsedMilliseconds, greaterThanOrEqualTo(250));
      expect(seen, hasLength(1));
    });
  });

  group('closing', () {
    test('leaves no trace of the camera and its last error', () async {
      await camera.open();
      phone.failures['stop'] = StateError('busy');
      await expectLater(camera.pauseCamera(), throwsStateError);
      await camera.dispose();
      expect(phone.calls.last, 'dispose');
      expect(camera.events.value, ScannerEvent.uninitialized);
      expect(camera.state.hasError, isFalse);
      expect(camera.state.isInitialized, isFalse);
      expect(camera.state.scannerConfig, isNull);
    });

    test('works also when the phone has nothing to close', () async {
      phone.failures['dispose'] = StateError('not initialized');
      await camera.dispose();
      expect(camera.events.value, ScannerEvent.uninitialized);
      expect(camera.state.hasError, isFalse);
    });
  });
}
