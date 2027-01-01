import 'package:fast_barcode_scanner/fast_barcode_scanner.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_platform.dart';

void main() {
  final phone = FakePlatform();
  final camera = useFakePlatform(phone);

  Future<void> show(WidgetTester tester, Widget camera) async {
    await tester.pumpWidget(MaterialApp(home: camera));
    await tester.pumpAndSettle();
  }

  /// Leaves the screen, which closes the camera. Its timer would fail the test otherwise.
  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(phone.calls, contains('dispose'));
    // ignore: invalid_use_of_protected_member
    expect(camera.events.hasListeners, isFalse);
  }

  testWidgets('shows the upright picture over the whole box', (tester) async {
    await show(tester, const BarcodeCamera(types: [BarcodeType.qr]));

    final picture = find.byType(Texture);
    expect(tester.widget<Texture>(picture).textureId, 7);
    // the phone reports 1280 x 720 for a picture that is taken upright
    expect(tester.getSize(picture), const Size(720, 1280));
    final shown = tester.getRect(picture);
    final box = tester.getRect(find.byType(BarcodeCamera));
    expect(shown.width, moreOrLessEquals(box.width));
    expect(shown.top, lessThan(box.top));
    expect(shown.center, offsetMoreOrLessEquals(box.center, epsilon: 0.01));
    await leave(tester);
  });

  testWidgets('shows the native view on an iPhone', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform_views, (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform_views, null));

    await show(tester, const BarcodeCamera(types: [BarcodeType.qr]));
    expect(tester.widget<UiKitView>(find.byType(UiKitView)).viewType,
        'fast_barcode_scanner.preview');
    expect(find.byType(Texture), findsNothing);
    await leave(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('works on phones only', (tester) async {
    await show(tester, const BarcodeCamera(types: [BarcodeType.qr]));
    expect(tester.takeException(), isUnsupportedError);
    await leave(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('appears once the camera is ready, with what belongs on top',
      (tester) async {
    double opacity() =>
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;

    await tester.pumpWidget(const MaterialApp(
        home:
            BarcodeCamera(types: [BarcodeType.qr], children: [Text('Torch')])));
    expect(opacity(), 0);
    expect(find.byType(Texture), findsNothing);
    await tester.pumpAndSettle();
    expect(opacity(), 1);
    expect(find.byType(Texture), findsOneWidget);
    expect(find.text('Torch'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('says what went wrong when the camera does not open',
      (tester) async {
    phone.failures['init'] = 'no camera';
    await show(
        tester,
        const BarcodeCamera(
            types: [BarcodeType.qr], children: [Text('Torch')]));
    expect(find.text('Error:\nno camera'), findsOneWidget);
    expect(find.text('Torch'), findsNothing);
    await leave(tester);
  });

  testWidgets('shows the caller\'s message, and the picture again afterwards',
      (tester) async {
    await show(
        tester,
        BarcodeCamera(
            types: const [BarcodeType.qr],
            onError: (context, error) => Text('Sorry: $error')));
    expect(find.byType(Texture), findsOneWidget);

    phone.report(ScannerErrorCodes.sessionStartFailed, 'did not start', 'busy');
    await tester.pumpAndSettle();
    expect(find.text('Sorry: did not start (busy)'), findsOneWidget);
    expect(find.byType(Texture), findsNothing);

    phone.report(ScannerErrorCodes.sessionInterruptionEnded, 'back');
    await tester.pumpAndSettle();
    expect(find.textContaining('Sorry'), findsNothing);
    expect(find.byType(Texture), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a second camera takes over the open one with its own settings',
      (tester) async {
    await show(
        tester, const BarcodeCamera(types: [BarcodeType.qr], dispose: false));
    await show(
        tester,
        const Center(
            child: BarcodeCamera(
                types: [BarcodeType.pdf417],
                resolution: Resolution.hd1080,
                framerate: Framerate.fps60)));
    expect(phone.calls.where((call) => call == 'init'), hasLength(1));
    expect(phone.changes, [
      {
        'types': [BarcodeType.pdf417],
        'resolution': Resolution.hd1080,
        'framerate': Framerate.fps60,
        'position': CameraPosition.back
      }
    ]);
    await leave(tester);
  });
}
