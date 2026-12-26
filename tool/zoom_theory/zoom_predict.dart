/// Prints the state of the grid at one moment of a pinch, from the model in
/// `zoom_predictor.dart`.
///
/// ```sh
/// dart run tool/zoom_theory/zoom_predict.dart --from 16 --to 5 --item 219 --t 0.5
/// ```
///
/// Options (defaults match the example app on a 402 pt wide phone):
///
/// - `--from`, `--to`: column counts; they need not be neighbours.
/// - `--item`: photo under the fingers. `--y`: screen y it sits at (mid-screen).
/// - `--t`: progress 0..1 over the whole way, or a list such as `0,0.5,1`.
/// - `--phase 16=0,5=0,3=0`: remembered layout of each stop.
/// - `--mismatch hop|slide|rephase`, `--zoom-in keep|remembered`,
///   `--zoom-out keep|remembered`, `--side left|right`.
/// - `--track 219,222`: say where these photos come from, go to, and are now.
/// - `--width`, `--height`, `--gap`, `--count`, `--no-reverse`.
library;

import 'dart:io';

import 'zoom_predictor.dart';

void main(List<String> arguments) {
  final args = _parse(arguments);
  final spec = GridSpec(
    itemCount: int.parse(args['count'] ?? '400'),
    width: double.parse(args['width'] ?? '402'),
    height: double.parse(args['height'] ?? '778'),
    gap: double.parse(args['gap'] ?? '2'),
    reverse: !args.containsKey('no-reverse'),
  );
  final from = int.parse(args['from'] ?? '16');
  final to = int.parse(args['to'] ?? '5');
  final item = int.parse(args['item'] ?? '200');
  final policy = ZoomPolicy(
    zoomIn: Landing.values.byName(args['zoom-in'] ?? 'keep'),
    zoomOut: Landing.values.byName(args['zoom-out'] ?? 'remembered'),
    mismatch: Mismatch.values.byName(args['mismatch'] ?? 'hop'),
  );
  final phases = <int, int>{
    for (final pair in (args['phase'] ?? '').split(',').where((p) => p.contains('=')))
      int.parse(pair.split('=')[0]): int.parse(pair.split('=')[1]),
  };
  final session = ZoomSession(spec, columns: from, phases: phases, policy: policy);
  session.show(item, y: args['y'] == null ? null : double.parse(args['y']!));
  final gesture = session.pinch(item: item, side: args['side'] == 'right' ? 1 : -1);
  final tracked = [for (final t in (args['track'] ?? '').split(',').where((t) => t.isNotEmpty)) int.parse(t)];

  stdout.writeln(describePlans(gesture, from, to));
  for (final text in (args['t'] ?? '0.5').split(',')) {
    final t = double.parse(text);
    final frame = gesture.frameBetween(from, to, t);
    stdout.writeln();
    stdout.writeln(render(frame, focal: item));
    for (final other in tracked) {
      stdout.writeln(describeItem(gesture, frame, other));
    }
  }
  final plan = gesture.plans[to]!;
  if (plan.slideCols != 0) {
    stdout.writeln();
    stdout.writeln('after release the grid slides ${plan.slideCols} columns; it rests as:');
    stdout.writeln(renderRest(spec, gesture.slideFrame(to, 1)));
  }
}

Map<String, String> _parse(List<String> arguments) {
  final result = <String, String>{};
  for (var i = 0; i < arguments.length; i++) {
    final arg = arguments[i];
    if (!arg.startsWith('--')) throw ArgumentError('unexpected argument "$arg"');
    final hasValue = i + 1 < arguments.length && !arguments[i + 1].startsWith('--');
    result[arg.substring(2)] = hasValue ? arguments[++i] : '';
  }
  return result;
}

String _n(double value) => value.toStringAsFixed(1);

/// What each stop on the way shows and where the lattice scales about.
String describePlans(PinchGesture gesture, int from, int to) {
  final spec = gesture.spec;
  final a = spec.indexOf(from);
  final b = spec.indexOf(to);
  final out = StringBuffer('pinch on photo ${gesture.focal} at y=${_n(gesture.fingerY)}, $from -> $to columns\n');
  for (var k = a; k != b + (b > a ? 1 : -1); k += b > a ? 1 : -1) {
    final columns = spec.ladder[k];
    final plan = gesture.plans[columns]!;
    out.write('  $columns columns: phase ${plan.layout.phase}, photo in column ${plan.photoCol}');
    if (!plan.tracked) out.write(', slot under the fingers lands on column ${plan.anchorCol} (photo changes cell)');
    if (plan.slideCols != 0) out.write(', then slides ${plan.slideCols} columns after release');
    if (k != a) {
      final previous = spec.ladder[k - (b > a ? 1 : -1)];
      final fraction = gesture.scaleFraction(previous, columns);
      out.write('; $previous -> $columns scales about ${(fraction * 100).round()}% of the width');
    }
    out.writeln();
  }
  return out.toString().trimRight();
}

/// The frame as a table of photo numbers, top of the screen first.
String render(ZoomFrame frame, {int? focal}) {
  final out = StringBuffer();
  final atStop = frame.progress <= 0 || frame.progress >= 1;
  out.writeln(
    '${frame.from.layout.columns} -> ${frame.to.layout.columns}  t=${frame.progress.toStringAsFixed(2)}  '
    'cell ${_n(frame.cell)}  step ${_n(frame.step)}',
  );
  out.writeln(
    'slot under the fingers: x=${_n(frame.anchor.left)} y=${_n(frame.anchor.top)}   '
    'scale point: x=${_n(frame.scaleX)} y=${_n(frame.scaleY)}',
  );
  final counts = frame.counts;
  out.writeln(
    'on screen: ${[for (final kind in SlotKind.values)
      if (counts[kind] != null) '${counts[kind]} ${kind.name}'].join(', ')}'
    '${atStop ? '' : '   new photo opacity ${frame.newOpacity.toStringAsFixed(2)}'}',
  );
  if (!atStop) {
    out.writeln(
      'legend: 12 stable   12>34 swap (old>new)   12- leaving   +34 entering   12~ fading out   ~34 fading in',
    );
  }

  String token(SlotState slot) {
    if (frame.progress <= 0) return slot.oldItem == null ? '' : '${slot.oldItem}';
    if (frame.progress >= 1) return slot.newItem == null ? '' : '${slot.newItem}';
    return switch (slot.kind) {
      SlotKind.stable => '${slot.oldItem}',
      SlotKind.swap => '${slot.oldItem}>${slot.newItem}',
      SlotKind.leaving => '${slot.oldItem}-',
      SlotKind.entering => '+${slot.newItem}',
      SlotKind.fadeOut => '${slot.oldItem}~',
      SlotKind.fadeIn => '~${slot.newItem}',
    };
  }

  final byRow = <int, Map<int, SlotState>>{};
  for (final slot in frame.slots) {
    (byRow[slot.dr] ??= {})[slot.dc] = slot;
  }
  if (byRow.isEmpty) return (out..writeln('(nothing on screen)')).toString().trimRight();
  final columns = {for (final slot in frame.slots) slot.dc}.toList()..sort();
  var width = 6;
  for (final slot in frame.slots) {
    final length = token(slot).length + (slot.dc == 0 && slot.dr == 0 ? 2 : 0);
    if (length > width) width = length;
  }
  width += 1;
  final rows = byRow.keys.toList()
    ..sort((p, q) => byRow[p]!.values.first.rect.top.compareTo(byRow[q]!.values.first.rect.top));
  final lefts = {for (final slot in frame.slots) slot.dc: slot.rect.left};
  out.writeln('${'x'.padLeft(8)} |${[for (final dc in columns) _n(lefts[dc]!).padLeft(width)].join()}');
  for (final dr in rows) {
    final row = byRow[dr]!;
    final line = StringBuffer('${'y=${_n(row.values.first.rect.top)}'.padLeft(8)} |');
    for (final dc in columns) {
      final slot = row[dc];
      var text = slot == null ? '' : token(slot);
      if (slot != null && dc == 0 && dr == 0) text = '[$text]';
      line.write(text.padLeft(width));
    }
    out.writeln(line.toString().trimRight());
  }
  return out.toString().trimRight();
}

/// A resting grid as a table of photo numbers, top of the screen first.
String renderRest(GridSpec spec, Map<int, Box> cells) {
  final rows = <double, Map<double, int>>{};
  for (final entry in cells.entries) {
    final top = (entry.value.top * 10).round() / 10;
    (rows[top] ??= {})[entry.value.left] = entry.key;
  }
  final out = StringBuffer();
  for (final top in rows.keys.toList()..sort()) {
    final row = rows[top]!;
    final lefts = row.keys.toList()..sort();
    out.writeln('${'y=${_n(top)}'.padLeft(8)} |${[for (final left in lefts) '${row[left]}'.padLeft(5)].join()}');
  }
  return out.toString().trimRight();
}

/// Where a photo comes from, where it goes and where it is painted in [frame].
String describeItem(PinchGesture gesture, ZoomFrame frame, int item) {
  final from = frame.from.layout;
  final to = frame.to.layout;
  final path = gesture.pathOf(item, from.columns, to.columns);
  final out = StringBuffer('photo $item: ');
  out.write('${from.columns}-grid col ${from.col(item)} slot ${path.fromSlot} ${path.fromRect}');
  out.write('  ->  ${to.columns}-grid col ${to.col(item)} slot ${path.toSlot} ${path.toRect}');
  out.writeln(path.inPlace ? '   keeps its slot: travels with it' : '   changes slot: fades out there, appears here');
  final places = frame.whereIs(item);
  if (places.isEmpty) {
    out.write('   now: not painted');
  } else {
    out.write('   now: ');
    out.write(
      [
        for (final place in places)
          '${place.arriving ? 'new' : 'old'} copy ${place.rect} opacity ${place.opacity.toStringAsFixed(2)} (${place.kind.name})',
      ].join(';  '),
    );
  }
  return out.toString();
}
