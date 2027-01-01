import 'dart:ui' show Paragraph;

import 'package:fast_barcode_scanner/fast_barcode_scanner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_platform.dart';

void main() {
  final phone = FakePlatform();
  useFakePlatform(phone);

  /// Opens the camera in a box of [size] with the outline on top, as the scanner app does.
  Future<void> show(WidgetTester tester, Size size, Widget outline) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        home: BarcodeCamera(
            types: const [BarcodeType.code128], children: [outline])));
    await tester.pumpAndSettle();
  }

  Future<void> scan(WidgetTester tester, List<BarcodeData> codes) async {
    phone.detect(codes);
    await tester.pump();
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  RenderObject overlay(WidgetTester tester) =>
      tester.renderObject(find.byType(CodeBoundaryOverlay));

  /// Where the outline of the only code is drawn.
  Rect outline(WidgetTester tester) {
    late Rect drawn;
    expect(
        overlay(tester),
        paints
          ..something((method, arguments) {
            if (method != #drawPath) return false;
            final path = arguments.first as Path;
            expect(path.computeMetrics().single.isClosed, isTrue);
            drawn = path.getBounds();
            return true;
          }));
    return drawn;
  }

  /// Where the picture shows what [code] is around.
  Rect inPicture(WidgetTester tester, BarcodeData code) {
    final picture = tester.renderObject<RenderBox>(find.byType(Texture));
    Offset at(PointData? corner) => picture.localToGlobal(corner!.toOffset());
    return Rect.fromPoints(
        at(code.cornerPoints![0]), at(code.cornerPoints![2]));
  }

  Matcher near(Rect rect) => rectMoreOrLessEquals(rect, epsilon: 0.01);

  final code = codeAt(200, 560, 520, 640);

  for (final (box, size) in [
    ('a phone', const Size(390, 844)),
    ('a small phone', const Size(320, 640)),
    ('a box as wide as the picture', const Size(360, 640))
  ]) {
    testWidgets('surrounds the code on $box', (tester) async {
      await show(tester, size, const CodeBoundaryOverlay());
      await scan(tester, [code]);
      expect(outline(tester), near(inPicture(tester, code)));
      await leave(tester);
    });
  }

  testWidgets('surrounds the code when the phone analyses an upright picture',
      (tester) async {
    phone.preview = PreviewConfiguration(
        textureId: 7,
        targetRotation: 0,
        width: 1280,
        height: 720,
        analysisWidth: 720,
        analysisHeight: 1280);
    await show(tester, const Size(390, 844), const CodeBoundaryOverlay());
    await scan(tester, [code]);
    expect(outline(tester), near(inPicture(tester, code)));
    await leave(tester);
  });

  testWidgets(
      'BUG (MOB-4716): expected the outline around the code on an iPad, '
      'actual smaller and closer to the middle', (tester) async {
    await show(tester, const Size(768, 1024), const CodeBoundaryOverlay());
    await scan(tester, [code]);
    expect(inPicture(tester, code),
        near(const Rect.fromLTRB(213.33, 426.67, 554.67, 512)));
    expect(outline(tester), near(const Rect.fromLTRB(256, 448, 512, 512)));
    await leave(tester);
  });

  testWidgets(
      'BUG (MOB-4716): expected the outline around the code in a box wider than '
      'high, actual smaller and to the left', (tester) async {
    await show(tester, const Size(1024, 768), const CodeBoundaryOverlay());
    await scan(tester, [code]);
    expect(inPicture(tester, code),
        near(const Rect.fromLTRB(284.44, 270.22, 739.56, 384)));
    expect(outline(tester), near(const Rect.fromLTRB(160, 320, 416, 384)));
    await leave(tester);
  });

  testWidgets('is red, and drawn for every code that has corners',
      (tester) async {
    await show(tester, const Size(360, 640), const CodeBoundaryOverlay());
    expect(overlay(tester), paintsNothing);

    await scan(tester, [
      code,
      BarcodeData(type: BarcodeType.qr, value: 'no corners'),
      codeAt(100, 100, 200, 200)
    ]);
    expect(
        overlay(tester),
        paints
          ..path(
              color: Colors.red,
              strokeWidth: 2,
              style: PaintingStyle.stroke,
              includes: const [Offset(180, 300)],
              excludes: const [Offset(75, 75)])
          ..path(
              color: Colors.red,
              includes: const [Offset(75, 75)],
              excludes: const [Offset(180, 300)]));
    expect(overlay(tester), paintsExactlyCountTimes(#drawPath, 2));

    // the next picture has another code
    CustomPainter painter() => tester
        .widget<CustomPaint>(find.descendant(
            of: find.byType(CodeBoundaryOverlay),
            matching: find.byType(CustomPaint)))
        .painter!;
    final before = painter();
    await scan(tester, [codeAt(100, 100, 200, 200)]);
    expect(overlay(tester), paintsExactlyCountTimes(#drawPath, 1));
    expect(painter().shouldRepaint(before), isTrue);
    expect(painter().shouldRepaint(painter()), isFalse);
    await scan(tester, []);
    expect(overlay(tester), paintsNothing);
    await leave(tester);
  });

  testWidgets('takes its colour from the caller', (tester) async {
    await show(
        tester,
        const Size(360, 640),
        CodeBoundaryOverlay(
            codeBorderPaintBuilder: (code) => Paint()
              ..color = code.value == 'JITSU1' ? Colors.green : Colors.orange));
    await scan(tester, [code, codeAt(100, 100, 200, 200, value: 'other')]);
    expect(
        overlay(tester),
        paints
          ..path(color: Colors.green)
          ..path(color: Colors.orange));
    await leave(tester);
  });

  group('the text of a code', () {
    /// Where the text is drawn, and how large it is.
    Rect text(WidgetTester tester) {
      late Rect drawn;
      expect(
          overlay(tester),
          paints
            ..something((method, arguments) {
              if (method != #drawParagraph) return false;
              final paragraph = arguments.first as Paragraph;
              drawn = (arguments[1] as Offset) &
                  Size(paragraph.longestLine, paragraph.height);
              return true;
            }));
      return drawn;
    }

    CodeBoundaryOverlay labelled([CodeValueDisplayLocation? location]) =>
        CodeBoundaryOverlay(
            codeValueDisplayBuilder: (code) => code.value == 'JITSU1'
                ? BasicBarcodeValueDisplay(
                    text: code.value,
                    color: Colors.black,
                    location: location ?? CodeValueDisplayLocation.centerBottom)
                : null);

    testWidgets('stands centred below it', (tester) async {
      await show(tester, const Size(360, 640), labelled());
      await scan(tester, [code]);
      final around = outline(tester);
      expect(text(tester).center.dx, moreOrLessEquals(around.center.dx));
      expect(text(tester).top, moreOrLessEquals(around.bottom + 5));
      await leave(tester);
    });

    testWidgets('or above it', (tester) async {
      await show(tester, const Size(360, 640),
          labelled(CodeValueDisplayLocation.centerTop));
      await scan(tester, [code]);
      final around = outline(tester);
      expect(text(tester).center.dx, moreOrLessEquals(around.center.dx));
      expect(text(tester).bottom, moreOrLessEquals(around.top - 5));
      await leave(tester);
    });

    testWidgets('is left out where the caller gives none', (tester) async {
      await show(tester, const Size(360, 640), labelled());
      await scan(tester, [codeAt(100, 100, 200, 200, value: 'other')]);
      expect(overlay(tester), paintsExactlyCountTimes(#drawPath, 1));
      expect(overlay(tester), paintsExactlyCountTimes(#drawParagraph, 0));
      await leave(tester);
    });

    test('looks as asked for', () {
      final span = BasicBarcodeValueDisplay(
              text: 'JITSU1',
              color: Colors.blue,
              fontSize: 20,
              backgroundColor: Colors.yellow)
          .textSpan;
      expect(span.text, 'JITSU1');
      expect(span.style!.color, Colors.blue);
      expect(span.style!.fontSize, 20);
      expect(span.style!.backgroundColor, Colors.yellow);
    });
  });
}
