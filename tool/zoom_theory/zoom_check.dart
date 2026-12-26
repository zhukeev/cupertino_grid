/// Checks the model in `zoom_predictor.dart` against the invariants of
/// `doc/zoom_theory.md` on random pinches. Plain Dart, no test framework:
///
/// ```sh
/// dart run tool/zoom_theory/zoom_check.dart
/// ```
///
/// Exits with code 1 when an invariant breaks.
library;

import 'dart:io';
import 'dart:math' as math;

import 'zoom_predictor.dart';

const _samples = [0.0, 0.05, 0.2, 0.375, 0.45, 0.5, 0.55, 0.625, 0.8, 0.95, 1.0];

final _failures = <String, int>{};
final _examples = <String, String>{};

void _fail(String rule, String detail) {
  _failures[rule] = (_failures[rule] ?? 0) + 1;
  _examples.putIfAbsent(rule, () => detail);
}

bool _sameGrid(Map<int, Box> a, Map<int, Box> b) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    final other = b[entry.key];
    if (other == null || !entry.value.sameAs(other, 1e-6)) return false;
  }
  return true;
}

void main() {
  final random = math.Random(7);
  const specs = [
    GridSpec(itemCount: 400, reverse: true),
    GridSpec(itemCount: 200000, height: 874),
    GridSpec(itemCount: 37, width: 390, height: 844),
    GridSpec(itemCount: 5, reverse: true),
    GridSpec(itemCount: 1200, gap: 0),
  ];
  var pinches = 0;
  var intervals = 0;
  var hops = 0;
  var frames = 0;
  var clampedSlides = 0;

  for (var trial = 0; trial < 6000; trial++) {
    final spec = specs[trial % specs.length];
    final policy = ZoomPolicy(
      zoomIn: random.nextInt(4) == 0 ? Landing.remembered : Landing.keep,
      zoomOut: random.nextInt(4) == 0 ? Landing.keep : Landing.remembered,
      mismatch: Mismatch.values[random.nextInt(Mismatch.values.length)],
    );
    final start = spec.ladder[random.nextInt(spec.ladder.length)];
    final session = ZoomSession(
      spec,
      columns: start,
      phases: {for (final c in spec.ladder) c: random.nextInt(c)},
      policy: policy,
    );
    // Half of the pinches sit near a list end, where the scroll clamps.
    final long = spec.itemCount >= 100000;
    final item = long && trial.isEven ? spec.itemCount ~/ 2 + random.nextInt(2000) : random.nextInt(spec.itemCount);
    session.show(item, y: 20 + random.nextDouble() * (spec.height - 40));
    final cellNow = session.layout.rect(item, session.scroll);
    if (!cellNow.onScreen(spec)) continue;
    final fingerY = (cellNow.top + random.nextDouble() * cellNow.size).clamp(1.0, spec.height - 1);
    final gesture = session.pinch(item: item, fingerY: fingerY, side: random.nextBool() ? 1 : -1);
    final finger = spec.toAxis(fingerY);
    final midList = long && (item - spec.itemCount ~/ 2).abs() < 5000;
    pinches++;

    final index = spec.indexOf(start);
    for (final direction in [-1, 1]) {
      for (var k = index; k + direction >= 0 && k + direction < spec.ladder.length; k += direction) {
        final from = spec.ladder[k];
        final to = spec.ladder[k + direction];
        final d = gesture.plans[from]!;
        final r = gesture.plans[to]!;
        final where =
            'spec ${specs.indexOf(spec)} $from->$to item $item y ${fingerY.toStringAsFixed(1)} '
            'phases ${session.phases} ${policy.zoomIn.name}/${policy.zoomOut.name}/${policy.mismatch.name}';
        intervals++;
        if (!r.tracked) hops++;

        final fraction = gesture.scaleFraction(from, to);
        if (fraction < -1e-9 || fraction > 1 + 1e-9) _fail('scale point on screen', '$where fraction $fraction');

        final restD = d.layout.visible(d.layout.scrollFor(item, finger, gesture.v));
        final restR = r.layout.visible(r.layout.scrollFor(item, finger, gesture.v));
        if (!_sameGrid(gesture.frameBetween(from, to, 0).painted, restD)) _fail('start equals the resting grid', where);
        if (!_sameGrid(gesture.frameBetween(from, to, 1).painted, restR)) _fail('end equals the resting grid', where);

        for (final t in _samples) {
          final frame = gesture.frameBetween(from, to, t);
          frames++;
          for (final slot in frame.slots) {
            final origin = slot.rect.left - slot.dc * frame.step;
            if ((origin - frame.anchor.left).abs() > 1e-6) _fail('one rigid lattice', '$where t $t');
          }
          if (midList && frame.emptyVisible.isNotEmpty) _fail('no empty cell mid-list', '$where t $t');
          // Near a list end an empty cell is fine past the content, never between two rows.
          final tops = <int, List<double>>{};
          for (final slot in frame.slots) {
            (tops[slot.rect.left.round()] ??= []).add(slot.rect.top);
          }
          for (final box in frame.emptyVisible) {
            final column = tops[box.left.round()];
            if (column == null) continue;
            if (column.any((y) => y < box.top - 1e-6) && column.any((y) => y > box.top + 1e-6)) {
              _fail('no hole between rows', '$where t $t $box');
            }
          }
          if (d.tracked && r.tracked && t > 0 && t < 1) {
            final sparse = from < to ? d : r;
            final expected = {
              for (var c = 0; c < sparse.layout.columns; c++) ?sparse.layout.itemAt(c, sparse.anchorRow),
            };
            final stable = {
              for (final slot in frame.slots)
                if (slot.kind == SlotKind.stable) slot.oldItem!,
            };
            if (stable.length != expected.length || !stable.containsAll(expected)) {
              _fail('stable cells are the row under the fingers', '$where t $t $stable vs $expected');
            }
          }
        }

        if (r.slideCols != 0) {
          final settled = StopLayout(spec, to, r.settledPhase);
          final anchorTop = r.layout.rowAxisTop(r.anchorRow, r.layout.scrollFor(item, finger, gesture.v));
          final wanted = spec.gap + settled.row(item) * settled.step - anchorTop;
          if (!_sameGrid(gesture.slideFrame(to, 0), restR)) _fail('slide starts from the gesture grid', where);
          // At a list end the remembered layout may be a row short: the slide then also moves vertically.
          if (wanted < -1e-9 || wanted > settled.maxScroll + 1e-9) {
            clampedSlides++;
          } else if (!_sameGrid(gesture.slideFrame(to, 1), settled.visible(wanted))) {
            _fail('slide ends on the remembered grid', where);
          }
        }
      }
    }
  }

  // Round trip on one photo: zooming in and back out returns the same dense grid.
  var trips = 0;
  for (var trial = 0; trial < 3000; trial++) {
    const spec = GridSpec(itemCount: 200000, height: 874);
    final dense = spec.ladder[1 + random.nextInt(spec.ladder.length - 1)];
    final sparser = spec.ladder.where((c) => c < dense).toList();
    final sparse = sparser[random.nextInt(sparser.length)];
    final phases = {for (final c in spec.ladder) c: random.nextInt(c)};
    final session = ZoomSession(spec, columns: dense, phases: phases);
    final item = 90000 + random.nextInt(20000);
    final y = 40 + random.nextDouble() * (spec.height - 80);
    session.show(item, y: y);
    final before = session.visible;
    final zoomIn = session.pinch(item: item);
    session.settle(zoomIn, spec.indexOf(sparse).toDouble());
    final zoomOut = session.pinch(item: item);
    final plan = zoomOut.plans[dense]!;
    session.settle(zoomOut, spec.indexOf(dense).toDouble());
    trips++;
    if (!plan.tracked) _fail('round trip keeps the photo in its cell', '$dense->$sparse->$dense item $item');
    if (!_sameGrid(session.visible, before)) {
      _fail('round trip returns the same grid', '$dense->$sparse->$dense item $item');
    }
  }

  // Mirror: a pinch on the mirrored column gives the mirrored lattice.
  var mirrors = 0;
  for (var trial = 0; trial < 2000; trial++) {
    const spec = GridSpec(itemCount: 200000, height: 874);
    const policy = ZoomPolicy(zoomOut: Landing.keep);
    final start = spec.ladder[random.nextInt(spec.ladder.length)];
    final row = 4000 + random.nextInt(1000);
    final a = random.nextInt(start);
    final side = random.nextBool() ? 1 : -1;
    ZoomSession session(int column) => ZoomSession(spec, columns: start, policy: policy)..show(row * start + column);
    final left = session(a).pinch(item: row * start + a, side: side);
    final right = session(start - 1 - a).pinch(item: row * start + start - 1 - a, side: -side);
    mirrors++;
    for (final columns in spec.ladder) {
      if (left.plans[columns]!.anchorCol != columns - 1 - right.plans[columns]!.anchorCol) {
        _fail('mirrored column lands mirrored', 'start $start col $a at $columns');
      }
    }
    final level = random.nextDouble() * (spec.ladder.length - 1);
    final l = left.frame(level).anchor;
    final r = right.frame(level).anchor;
    if ((l.left - (spec.width - r.right)).abs() > 1e-6) {
      _fail('mirrored column moves mirrored', 'start $start col $a level $level');
    }
  }

  stdout.writeln('$pinches pinches, $intervals intervals ($hops with the photo changing cell), $frames frames');
  stdout.writeln('$trips round trips, $mirrors mirror pairs, $clampedSlides slides skipped at a list end');
  if (_failures.isEmpty) {
    stdout.writeln('all invariants hold');
    return;
  }
  for (final entry in _failures.entries) {
    stdout.writeln('BROKEN ${entry.value}x: ${entry.key}\n   e.g. ${_examples[entry.key]}');
  }
  exitCode = 1;
}
