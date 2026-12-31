import 'dart:ui' as ui;

import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// While a pinch is held, a tile changes from what it shows to a better
/// picture smoothly, and never to a worse one.
void main() {
  const fade = Duration(milliseconds: 160);

  Future<ui.Image> square(int side, Color color) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, side * 1.0, side * 1.0), ui.Paint()..color = color);
    final picture = recorder.endRecording();
    final image = await picture.toImage(side, side);
    picture.dispose();
    addTearDown(image.dispose);
    return image;
  }

  /// What the overlay shows now: every opacity each picture is drawn at, and
  /// how many placeholder tints it paints.
  ({Map<ui.Image, Set<double>> images, int tints}) painted(WidgetTester tester, List<ui.Image> known, Color tint) {
    final images = <ui.Image, Set<double>>{};
    var tints = 0;
    expect(
      tester.allRenderObjects.firstWhere((r) => r.runtimeType.toString() == '_RenderMorphOverlay'),
      paints..everything((method, args) {
        if (method == #drawImageRect) {
          final drawn = args[0] as ui.Image;
          final alpha = double.parse((args[3] as Paint).color.a.toStringAsFixed(2));
          (images[known.firstWhere(drawn.isCloneOf)] ??= {}).add(alpha);
        } else if (method == #drawRect) {
          final color = (args[1] as Paint).color;
          if (color.withValues(alpha: 1).toARGB32() == tint.toARGB32()) tints++;
        }
        return true;
      }),
    );
    return (images: images, tints: tints);
  }

  /// Opens a pinch from 5 columns towards 3 and holds it just past the start,
  /// where every tile is still fully opaque. The screen has one pixel per
  /// logical one, so a tile needs 80 pixels at 5 columns and 133 at 3.
  Future<void> holdPinch(
    WidgetTester tester, {
    required ValueGetter<ui.Image?> provide,
    required Listenable changes,
    ui.Image? Function(int index, int targetSize)? provideFor,
    double spread = 4,
    PinchMorphStyle style = const PinchMorphStyle(),
    Widget tile = const SizedBox.expand(),
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CupertinoGrid(
            itemCount: 500,
            columnCounts: const [3, 5],
            initialColumns: 5,
            style: style,
            itemBuilder: (context, index, targetSize) => tile,
            overlayImageFor: provideFor ?? (index, targetSize) => provide(),
            overlayImagesListenable: changes,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final a = await tester.createGesture();
    final b = await tester.createGesture();
    await a.down(const Offset(150, 400));
    await b.down(const Offset(250, 400));
    await tester.pump();
    await a.moveTo(Offset(150 - spread, 400));
    await b.moveTo(Offset(250 + spread, 400));
    await tester.pump(const Duration(milliseconds: 16));
    addTearDown(() async {
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
    });
  }

  Color tintOf(WidgetTester tester) =>
      Theme.of(tester.element(find.byType(CupertinoGrid))).colorScheme.surfaceContainerHigh;

  /// Pumps to the first frame of a change, then [into] it.
  Future<void> pumpInto(WidgetTester tester, Duration into) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(into);
  }

  testWidgets('a photo fades in over the placeholder tint while the fingers hold still', (tester) async {
    final photo = await square(140, const Color(0xFFFF0000));
    ui.Image? current;
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    await holdPinch(tester, provide: () => current, changes: changes);
    final tint = tintOf(tester);
    expect(painted(tester, [photo], tint).tints, greaterThan(0));

    current = photo;
    changes.value++;
    await pumpInto(tester, fade ~/ 2);
    var now = painted(tester, [photo], tint);
    expect(now.tints, greaterThan(0), reason: 'the tint stays under the arriving photo');
    expect(now.images[photo], {0.5});

    await tester.pump(fade);
    now = painted(tester, [photo], tint);
    expect(now.tints, 0);
    expect(now.images[photo], {1.0});
  });

  testWidgets('a photo fades in over the widget of a tile that waited longer', (tester) async {
    final photo = await square(140, const Color(0xFFFF0000));
    ui.Image? current;
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    await holdPinch(
      tester,
      provide: () => current,
      changes: changes,
      tile: const ColoredBox(color: Color(0xFF123456)),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final tint = tintOf(tester);
    const widgetColor = Color(0xFF123456);
    expect(painted(tester, [photo], tint).tints, 0);
    expect(painted(tester, [photo], widgetColor).tints, greaterThan(0));

    current = photo;
    changes.value++;
    await pumpInto(tester, fade ~/ 2);
    expect(painted(tester, [photo], widgetColor).tints, greaterThan(0), reason: 'the widget stays under the photo');
    expect(painted(tester, [photo], tint).images[photo], {0.5});

    await tester.pump(fade);
    expect(painted(tester, [photo], widgetColor).tints, 0);
    expect(painted(tester, [photo], tint).images[photo], {1.0});
  });

  testWidgets('a photo fades in over the small preview the tile showed', (tester) async {
    final preview = await square(20, const Color(0xFF00FF00));
    final photo = await square(140, const Color(0xFFFF0000));
    var current = preview;
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    await holdPinch(tester, provide: () => current, changes: changes);
    final tint = tintOf(tester);
    expect(painted(tester, [preview, photo], tint).images, {
      preview: {1.0},
    }, reason: 'the first picture of the overlay has nothing to fade from');

    current = photo;
    changes.value++;
    await pumpInto(tester, fade ~/ 4);
    expect(painted(tester, [preview, photo], tint).images, {
      preview: {1.0},
      photo: {0.25},
    });

    await tester.pump(fade);
    expect(painted(tester, [preview, photo], tint).images, {
      photo: {1.0},
    });
  });

  testWidgets('a picture with too few pixels does not replace a sharper one', (tester) async {
    final preview = await square(20, const Color(0xFF00FF00));
    final photo = await square(140, const Color(0xFFFF0000));
    var current = photo;
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    await holdPinch(tester, provide: () => current, changes: changes);

    current = preview;
    changes.value++;
    await pumpInto(tester, fade ~/ 2);
    expect(painted(tester, [preview, photo], tintOf(tester)).images, {
      photo: {1.0},
    });
  });

  testWidgets('a picture just large enough replaces a larger one at once', (tester) async {
    final large = await square(300, const Color(0xFFFF0000));
    final fitting = await square(140, const Color(0xFFEE0000));
    var current = large;
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    await holdPinch(tester, provide: () => current, changes: changes);

    current = fitting;
    changes.value++;
    await tester.pump();
    expect(painted(tester, [large, fitting], tintOf(tester)).images, {
      fitting: {1.0},
    });
  });

  testWidgets('a sharper picture that lands during a fade follows it', (tester) async {
    final preview = await square(20, const Color(0xFF00FF00));
    final photo = await square(60, const Color(0xFFFF0000));
    final sharp = await square(140, const Color(0xFF0000FF));
    final known = [preview, photo, sharp];
    var current = preview;
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    await holdPinch(tester, provide: () => current, changes: changes);
    final tint = tintOf(tester);

    current = photo;
    changes.value++;
    await pumpInto(tester, fade ~/ 2);
    current = sharp;
    changes.value++;
    await tester.pump();
    expect(painted(tester, known, tint).images, {
      preview: {1.0},
      photo: {0.5},
    });

    await tester.pump(fade); // Ends the first change and starts the next.
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(fade ~/ 2);
    expect(painted(tester, known, tint).images, {
      photo: {1.0},
      sharp: {0.5},
    });
    await tester.pump(fade);
    expect(painted(tester, known, tint).images, {
      sharp: {1.0},
    });
  });

  testWidgets('a photo in two slots of one frame settles on one picture', (tester) async {
    final small = await square(90, const Color(0xFFFF0000));
    final large = await square(140, const Color(0xFFEE0000));
    var twice = false;
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    // What each layout asked for, to know that the frame has such a photo.
    final asked = <int, Set<int>>{};
    await holdPinch(
      tester,
      provide: () => null,
      provideFor: (index, targetSize) {
        final sizes = asked[index] ??= {};
        sizes.add(targetSize);
        twice |= sizes.length > 1;
        return targetSize <= 90 ? small : large;
      },
      changes: changes,
      spread: 14, // The middle of the swap: a photo leaves one slot for another.
    );
    await pumpInto(tester, fade); // The first pictures of the frame may fade.
    await pumpInto(tester, fade);
    for (var i = 0; i < 20; i++) {
      asked.clear();
      twice = false;
      changes.value++;
      await tester.pump(const Duration(milliseconds: 40));
      final shares = painted(tester, [small, large], tintOf(tester)).images;
      expect(twice, isTrue, reason: 'the held frame must show a photo at two sizes');
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'no fade may keep running: $shares');
    }
  });

  testWidgets('a zero imageFade swaps the pictures at once', (tester) async {
    final preview = await square(20, const Color(0xFF00FF00));
    final photo = await square(140, const Color(0xFFFF0000));
    var current = preview;
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    await holdPinch(
      tester,
      provide: () => current,
      changes: changes,
      style: const PinchMorphStyle(imageFade: Duration.zero),
    );

    current = photo;
    changes.value++;
    await tester.pump();
    expect(painted(tester, [preview, photo], tintOf(tester)).images, {
      photo: {1.0},
    });
  });

  testWidgets('a grid removed during a fade releases every picture it held', (tester) async {
    final preview = await square(20, const Color(0xFF00FF00));
    final photo = await square(140, const Color(0xFFFF0000));
    var current = preview;
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    await holdPinch(tester, provide: () => current, changes: changes);
    current = photo;
    changes.value++;
    await pumpInto(tester, fade ~/ 2);
    expect(preview.debugGetOpenHandleStackTraces()!.length, greaterThan(1));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(fade);
    expect(preview.debugGetOpenHandleStackTraces(), hasLength(1), reason: 'only the test still holds it');
    expect(photo.debugGetOpenHandleStackTraces(), hasLength(1));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
