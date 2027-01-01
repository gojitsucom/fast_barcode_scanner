import 'package:fast_barcode_scanner/fast_barcode_scanner.dart';
import 'package:fast_barcode_scanner/src/overlays/material_finder_overlay/material_finder_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_platform.dart';

void main() {
  final phone = FakePlatform();
  final camera = useFakePlatform(phone);

  // outside of the tests' own clock, so that the controller's timer doesn't matter to them
  setUp(() => camera.open());

  /// Half the picture's 720 x 1280, so a corner at (100, 200) is at (50, 100) on the screen.
  const half = Size(360, 640);

  /// The frame of the scanner app in a box of [half]: 315 wide in the proportion 16 : 9, centred.
  const frame = Rect.fromLTRB(22.5, 231.40625, 337.5, 408.59375);

  Future<void> show(WidgetTester tester, Widget overlay,
      [Size size = half]) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        Directionality(textDirection: TextDirection.ltr, child: overlay));
  }

  /// Leaves the screen and lets the pause between two sensing rounds pass.
  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> scan(WidgetTester tester, List<BarcodeData> codes) async {
    phone.detect(codes);
    await tester.pump();
  }

  final inside = codeAt(200, 560, 520, 640, value: 'inside');

  group('codes', () {
    late List<List<String>> reported;
    setUp(() => reported = []);

    MaterialPreviewOverlay reporting(RectOfInterest frame) =>
        MaterialPreviewOverlay(
            rectOfInterest: frame,
            onScan: (codes) => reported.add([for (final c in codes) c.value]));

    testWidgets('are reported when they are inside the frame', (tester) async {
      await show(tester, reporting(const WideRectOfInterest()));
      await scan(tester, [
        inside,
        codeAt(200, 100, 520, 180, value: 'above'),
        codeAt(200, 440, 520, 520, value: 'over the upper edge'),
        codeAt(10, 560, 330, 640, value: 'over the left edge'),
        BarcodeData(type: BarcodeType.qr, value: 'no corners'),
        codeAt(46, 464, 674, 816, value: 'as large as the frame')
      ]);
      expect(reported, [
        ['inside', 'as large as the frame']
      ]);
      await leave(tester);
    });

    testWidgets('outside are not reported at all', (tester) async {
      await show(tester, reporting(const WideRectOfInterest()));
      await scan(tester, [codeAt(200, 100, 520, 180)]);
      await scan(tester, []);
      expect(reported, isEmpty);
      await leave(tester);
    });

    testWidgets('need all their corners', (tester) async {
      await show(tester, reporting(const WideRectOfInterest()));
      await scan(tester, [
        BarcodeData(
            type: BarcodeType.qr,
            value: 'one corner is missing',
            cornerPoints: [...inside.cornerPoints!.take(3), null])
      ]);
      expect(reported, isEmpty);
      await leave(tester);
    });

    testWidgets('fit a frame of another shape', (tester) async {
      await show(tester, reporting(RectOfInterest.square(size: 100)));
      // the frame is 130 to 230 across and 270 to 370 down
      await scan(tester, [inside, codeAt(262, 542, 458, 738, value: 'small')]);
      expect(reported, [
        ['small']
      ]);
      await leave(tester);
    });

    testWidgets('are not reported when they come after the camera closed',
        (tester) async {
      await show(tester, reporting(const WideRectOfInterest()));
      await scan(tester, [inside]);
      await camera.dispose();
      await scan(tester, [codeAt(200, 560, 520, 640, value: 'late')]);
      expect(reported, [
        ['inside']
      ]);
      await leave(tester);
    });

    testWidgets('are not reported any more after the overlay is gone',
        (tester) async {
      await show(tester, reporting(const WideRectOfInterest()));
      await leave(tester);
      phone.detect([inside]);
      expect(reported, isEmpty);
    });

    testWidgets(
        'BUG (MOB-4716): expected no report of a code above the frame on an '
        'iPad, actual reported', (tester) async {
      const iPad = Size(768, 1024);
      await show(tester, reporting(const WideRectOfInterest()), iPad);
      final top = const WideRectOfInterest().rect(Offset.zero & iPad).top;
      // the picture is 768 wide there, so 1365 high, and starts 171 above the box
      const scale = 768 / 720;
      const hidden = (1280 * scale - 1024) / 2;
      expect(440 * scale - hidden, lessThan(top));

      await scan(tester, [codeAt(200, 390, 520, 440, value: 'above')]);
      expect(reported, [
        ['above']
      ]);
      await leave(tester);
    });
  });

  group('the frame', () {
    RenderObject drawn(WidgetTester tester) =>
        tester.renderObject(find.byType(MaterialPreviewOverlay));

    testWidgets('leaves the middle clear and dims the rest', (tester) async {
      await show(tester,
          const MaterialPreviewOverlay(rectOfInterest: WideRectOfInterest()));
      expect(
          drawn(tester),
          paints
            ..path(color: Colors.black38, includes: const [
              Offset(180, 100),
              Offset(10, 320),
              Offset(180, 415)
            ], excludes: const [
              Offset(180, 320),
              Offset(30, 320)
            ])
            // the line is drawn along the inner side of the frame
            ..rrect(
                rrect: RRect.fromRectXY(frame.deflate(2.5), 9.5, 9.5),
                color: Colors.black87,
                strokeWidth: 5,
                style: PaintingStyle.stroke));
      await leave(tester);
    });

    testWidgets('dims nothing without a background', (tester) async {
      await show(
          tester,
          const MaterialPreviewOverlay(
              rectOfInterest: WideRectOfInterest(), backgroundColor: null));
      expect(drawn(tester), paintsExactlyCountTimes(#drawPath, 0));
      expect(drawn(tester), paintsExactlyCountTimes(#drawRRect, 1));
      await leave(tester);
    });

    testWidgets('turns green while a code is inside', (tester) async {
      await show(
          tester,
          MaterialPreviewOverlay(
              rectOfInterest: const WideRectOfInterest(),
              cutOutBorderColor: Colors.blue,
              onScannedBoundaryColorSelector: (codes) =>
                  codes.isEmpty ? null : Colors.green));
      expect(drawn(tester), paints..rrect(color: Colors.blue));
      await scan(tester, [inside]);
      expect(drawn(tester), paints..rrect(color: Colors.green));
      await scan(tester, [codeAt(200, 100, 520, 180)]);
      expect(drawn(tester), paints..rrect(color: Colors.blue));
      await leave(tester);
    });

    group('while it looks for codes', () {
      const sensing = MaterialPreviewOverlay(
          rectOfInterest: WideRectOfInterest(),
          showSensing: true,
          sensingColor: Colors.amber);

      /// The moving line: how far outside the frame it is, how wide and how visible.
      (double, double, int) line(WidgetTester tester) {
        late (double, double, int) seen;
        expect(
            drawn(tester),
            paints
              ..rrect(color: Colors.black87)
              ..something((method, arguments) {
                if (method != #drawRRect) return false;
                final paint = arguments[1] as Paint;
                expect(paint.color.withAlpha(255), isSameColorAs(Colors.amber));
                final width = paint.strokeWidth;
                final rest = frame.deflate(width / 2);
                final out = rest.left - (arguments[0] as RRect).left;
                seen = (out, width, (paint.color.a * 255).round());
                return true;
              }));
        return seen;
      }

      /// Lets time pass in frames of 10 ms, because every frame adjusts the line of the one before.
      Future<void> run(WidgetTester tester, int milliseconds) async {
        for (var passed = 0; passed < milliseconds; passed += 10) {
          await tester.pump(const Duration(milliseconds: 10));
        }
      }

      testWidgets('a line appears, moves outwards and starts again',
          (tester) async {
        await show(tester, sensing);
        expect(line(tester), (0, 5, 0));
        await run(tester, 230);
        expect(line(tester).$3, closeTo(125, 2));
        await run(tester, 260);
        expect(line(tester).$1, 0);
        expect(line(tester).$3, greaterThan(245));

        await run(tester, 200);
        final (out, width, alpha) = line(tester);
        expect(out, inExclusiveRange(1, 20));
        expect(width, inExclusiveRange(1, 5));
        expect(alpha, inExclusiveRange(1, 255));

        await run(tester, 420);
        expect(line(tester).$1, moreOrLessEquals(20));
        expect(line(tester).$2, moreOrLessEquals(1));
        expect(line(tester).$3, 0);

        // half a second later it starts again
        await run(tester, 470);
        expect(line(tester).$1, moreOrLessEquals(20));
        await run(tester, 490);
        expect(line(tester).$1, 0);
        expect(line(tester).$3, greaterThan(230));
        await leave(tester);
      });

      testWidgets('the line rests while a code is inside', (tester) async {
        await show(tester, sensing);
        await run(tester, 480);
        expect(line(tester).$3, greaterThan(245));

        await scan(tester, [inside]);
        expect(line(tester), (0, 5, 0));
        await run(tester, 480);
        expect(line(tester), (0, 5, 0));

        await scan(tester, []);
        await run(tester, 480);
        expect(line(tester).$3, greaterThan(245));
        await leave(tester);
      });
    });
  });

  test('the frame is painted again when its look changes', () {
    final border = Paint();
    MaterialFinderPainter painter(
            {double inflate = 0,
            double opacity = 1,
            Color sensing = Colors.white,
            Color background = Colors.black38,
            Paint? line}) =>
        MaterialFinderPainter(
            borderPaint: line ?? border,
            backgroundColor: background,
            rectOfInterest: const WideRectOfInterest(),
            inflate: inflate,
            opacity: opacity,
            sensingColor: sensing);
    final before = painter();
    expect(painter().shouldRepaint(before), isFalse);
    expect(painter(inflate: 0.5).shouldRepaint(before), isTrue);
    expect(painter(opacity: 0.5).shouldRepaint(before), isTrue);
    expect(painter(sensing: Colors.red).shouldRepaint(before), isTrue);
    expect(painter(background: Colors.red).shouldRepaint(before), isTrue);
    expect(painter(line: Paint()).shouldRepaint(before), isTrue);
  });

  test('frames of the same size are equal', () {
    expect(RectOfInterest.wide(), const WideRectOfInterest());
    expect(RectOfInterest.wide().hashCode, const WideRectOfInterest().hashCode);
    expect(RectOfInterest.wide(horizontalPadding: 10),
        isNot(const WideRectOfInterest()));
    expect(
        RectOfInterest.square(size: 80), const SquareRectOfInterest(size: 80));
    expect(RectOfInterest.square(size: 80).hashCode,
        const SquareRectOfInterest(size: 80).hashCode);
    expect(RectOfInterest.square(size: 80),
        isNot(const SquareRectOfInterest(size: 81)));
  });

  testWidgets('the picture blurs when a code is found', (tester) async {
    Future<void> settle(Duration time) async {
      await tester.pump();
      await tester.pump(time);
    }

    double blur() {
      final filter =
          tester.widget<BackdropFilter>(find.byType(BackdropFilter)).filter;
      // ImageFilter tells its strength only in its text: "ImageFilter.blur(30.0, 30.0, clamp)"
      return double.parse(
          RegExp(r'blur\(([\d.]+)').firstMatch('$filter')!.group(1)!);
    }

    await show(
        tester,
        const BlurPreviewOverlay(
            blurAmount: 12, duration: Duration(milliseconds: 100)));
    expect(blur(), 0);
    phone.detect([inside]);
    await settle(const Duration(milliseconds: 100));
    expect(blur(), 12);
    await leave(tester);
  });
}
