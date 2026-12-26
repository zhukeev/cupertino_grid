import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('occlusion stats', () {
    const size = Size(390, 844);
    final stops = [
      for (final c in [1, 3, 5, 16]) MorphGridStop(c, size.width, spacing: 2, aspect: c == 1 ? 4 / 3 : 1),
    ];
    for (final start in [3, 0]) {
      final m = PinchMorph()
        ..begin(
          stops: stops,
          startStop: start,
          focalIndex: 20000,
          focalFraction: const Offset(0.5, 0.5),
          focalPoint: const Offset(195, 420),
          startScroll: stops[start].tileTop(20000, 0) - 400,
          minScroll: 0,
          trailing: 0,
          itemCount: 50000,
          origin: 0,
          headerOrigin: 0,
          viewport: size,
        );
      var total = 0, zero = 0, covered = 0, offscreen = 0;
      const steps = 600;
      for (var i = 0; i <= steps; i++) {
        final level = start == 3 ? 3 - 3 * i / steps : 3 * i / steps;
        m.set(level: level);
        final tiles = m.frame((_) => false).tiles;
        total += tiles.length;
        for (var k = 0; k < tiles.length; k++) {
          final t = tiles[k];
          if (t.opacity <= 1 / 255) {
            zero++;
            continue;
          }
          final r = t.rect;
          if (r.right <= 0 || r.left >= size.width || r.bottom <= 0 || r.top >= size.height) {
            offscreen++;
            continue;
          }
          for (var j = k + 1; j < tiles.length; j++) {
            final o = tiles[j];
            if (o.opacity >= 1 &&
                o.rect.left <= r.left &&
                o.rect.top <= r.top &&
                o.rect.right >= r.right &&
                o.rect.bottom >= r.bottom) {
              covered++;
              break;
            }
          }
        }
      }
      // ignore: avoid_print
      print(
        'start=${stops[start].columns}col: ${total ~/ (steps + 1)} tiles/frame, '
        'zero-opacity ${(100 * zero / total).toStringAsFixed(1)}%, '
        'covered by later opaque ${(100 * covered / total).toStringAsFixed(1)}%, '
        'offscreen ${(100 * offscreen / total).toStringAsFixed(1)}%',
      );
      m.dispose();
    }
  });
}
