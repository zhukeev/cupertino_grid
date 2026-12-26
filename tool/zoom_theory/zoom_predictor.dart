/// Pure-Dart model of the pinch zoom described in `doc/zoom_theory.md`.
///
/// No Flutter imports, so it runs with plain `dart run`. Given a grid, a pinch
/// and a level it answers: where every cell is, which photo each cell shows,
/// which cells change their photo, and where a given photo comes from and goes.
library;

import 'dart:math' as math;

const double _eps = 1e-6;

/// How a stop gets its layout when a gesture arrives there.
enum Landing {
  /// The stop is laid out again so the pinched photo lands under the fingers.
  keep,

  /// The stop comes back in the layout it had last time.
  remembered,
}

/// What happens when a remembered layout puts the pinched photo away from the fingers.
enum Mismatch {
  /// The photo changes cell inside the reflow window; nothing moves after release.
  hop,

  /// The photo stays under the fingers; after release the grid slides sideways.
  slide,

  /// The stop is laid out again around the photo; its remembered layout is lost.
  rephase,
}

/// Role of a lattice slot within one interval between two neighbouring stops.
enum SlotKind {
  /// Same photo before and after: it only changes size.
  stable,

  /// Old photo before the reflow window, new photo after it: the cell updates.
  swap,

  /// Only the departing grid has this cell: it keeps its photo and rides off screen.
  leaving,

  /// Only the arriving grid has this cell: it rides in already showing its new photo.
  entering,

  /// The cell stays on screen but the arriving grid has no photo for it.
  fadeOut,

  /// The cell was on screen with no photo and the arriving grid has one.
  fadeIn,
}

/// Rules that decide the layout of the stop a gesture arrives at.
class ZoomPolicy {
  /// Creates a policy; the defaults are the ones the theory recommends.
  const ZoomPolicy({
    this.zoomIn = Landing.keep,
    this.zoomOut = Landing.remembered,
    this.mismatch = Mismatch.hop,
    this.edgeKeepsEdge = true,
    this.windowStart = 0.375,
    this.windowEnd = 0.625,
  });

  /// Layout rule when columns get fewer.
  final Landing zoomIn;

  /// Layout rule when columns get more.
  final Landing zoomOut;

  /// Rule for a remembered layout that does not fit the pinch.
  final Mismatch mismatch;

  /// Whether a photo on a screen edge stays on that edge when columns get more.
  ///
  /// False lands it like every other photo, on the column whose centre is
  /// nearest to where its own centre was: the left edge of 5 columns then lands
  /// on column 1 of 16. That is the rule the engine in `lib/` uses.
  final bool edgeKeepsEdge;

  /// Progress at which cells start swapping photos.
  final double windowStart;

  /// Progress at which cells have finished swapping photos.
  final double windowEnd;
}

/// Screen size, spacing and the ladder of column counts.
class GridSpec {
  /// Creates a grid description.
  const GridSpec({
    required this.itemCount,
    this.width = 402,
    this.height = 778,
    this.gap = 2,
    this.ladder = const [1, 3, 5, 16],
    this.reverse = false,
  });

  /// Number of photos, indexed `0 .. itemCount - 1`.
  final int itemCount;

  /// Viewport width.
  final double width;

  /// Viewport height.
  final double height;

  /// Spacing between cells and around the grid.
  final double gap;

  /// Column counts from the sparsest stop to the densest.
  final List<int> ladder;

  /// Whether item 0 sits at the bottom and rows grow upward.
  final bool reverse;

  /// Cell side at a stop.
  double cell(int columns) => (width - (columns + 1) * gap) / columns;

  /// Distance between neighbouring cells at a stop.
  double step(int columns) => (width - gap) / columns;

  /// Position of a stop on the ladder.
  int indexOf(int columns) {
    final index = ladder.indexOf(columns);
    if (index < 0) throw ArgumentError('$columns is not on the ladder $ladder');
    return index;
  }

  /// Distance of a screen y from the edge the list starts at.
  double toAxis(double screenY) => reverse ? height - screenY : screenY;

  /// Screen top of a cell whose leading edge sits [axisTop] from the list's start edge.
  double toScreenTop(double axisTop, double size) => reverse ? height - axisTop - size : axisTop;
}

/// A square cell on screen.
class Box {
  /// Creates a cell rectangle.
  const Box(this.left, this.top, this.size);

  /// Left edge.
  final double left;

  /// Top edge.
  final double top;

  /// Side length.
  final double size;

  /// Right edge.
  double get right => left + size;

  /// Bottom edge.
  double get bottom => top + size;

  /// Whether any part of the cell is inside the viewport.
  bool onScreen(GridSpec spec) => right > _eps && left < spec.width - _eps && bottom > _eps && top < spec.height - _eps;

  /// Whether two cells coincide.
  bool sameAs(Box other, [double tolerance = 1e-6]) =>
      (left - other.left).abs() < tolerance &&
      (top - other.top).abs() < tolerance &&
      (size - other.size).abs() < tolerance;

  @override
  String toString() => 'x=${left.toStringAsFixed(1)} y=${top.toStringAsFixed(1)} size=${size.toStringAsFixed(1)}';
}

/// The resting layout of one stop: which photo sits in which column and row.
class StopLayout {
  /// Creates the layout of [columns] with [phase] empty cells before photo 0.
  const StopLayout(this.spec, this.columns, this.phase);

  /// The grid this layout belongs to.
  final GridSpec spec;

  /// Number of columns.
  final int columns;

  /// Empty cells at the start of the first row.
  final int phase;

  /// Cell side.
  double get cell => spec.cell(columns);

  /// Distance between neighbouring cells.
  double get step => spec.step(columns);

  /// Column of a photo.
  int col(int item) => (item + phase) % columns;

  /// Row of a photo.
  int row(int item) => (item + phase) ~/ columns;

  /// Photo at a column and row, or null when the grid has no photo there.
  int? itemAt(int col, int row) {
    if (col < 0 || col >= columns || row < 0) return null;
    final item = row * columns + col - phase;
    return item < 0 || item >= spec.itemCount ? null : item;
  }

  /// Number of rows.
  int get rowCount => (spec.itemCount + phase + columns - 1) ~/ columns;

  /// Largest scroll offset.
  double get maxScroll => math.max(0, spec.gap + rowCount * step - spec.height);

  /// Scroll offset that puts [item] under a finger at [fingerAxis], kept inside the list.
  ///
  /// [v] is how far down the cell the finger is, 0 at its leading edge and 1 at its trailing edge.
  double scrollFor(int item, double fingerAxis, double v) {
    final wanted = spec.gap + row(item) * step - (fingerAxis - v * cell);
    return wanted.clamp(0.0, maxScroll);
  }

  /// Left edge of a column.
  double left(int col) => spec.gap + col * step;

  /// Leading edge of a row, measured from the list's start edge, at [scroll].
  double rowAxisTop(int row, double scroll) => spec.gap + row * step - scroll;

  /// Screen rectangle of a photo at [scroll].
  Box rect(int item, double scroll) =>
      Box(left(col(item)), spec.toScreenTop(rowAxisTop(row(item), scroll), cell), cell);

  /// Every photo visible at [scroll] with its rectangle.
  Map<int, Box> visible(double scroll) {
    final result = <int, Box>{};
    final first = math.max(0, ((scroll - spec.gap - cell) / step).floor());
    final last = math.min(rowCount - 1, ((scroll + spec.height - spec.gap) / step).ceil());
    for (var r = first; r <= last; r++) {
      for (var c = 0; c < columns; c++) {
        final item = itemAt(c, r);
        if (item == null) continue;
        final box = rect(item, scroll);
        if (box.onScreen(spec)) result[item] = box;
      }
    }
    return result;
  }
}

/// What a gesture shows when it reaches one stop.
class StopPlan {
  /// Creates a plan.
  const StopPlan({
    required this.layout,
    required this.anchorCol,
    required this.anchorRow,
    required this.photoCol,
    required this.slideCols,
    required this.settledPhase,
  });

  /// Layout shown while the fingers are down.
  final StopLayout layout;

  /// Column of this stop that the slot under the fingers lands on.
  final int anchorCol;

  /// Row of this stop that the slot under the fingers lands on.
  final int anchorRow;

  /// Column of the pinched photo in [layout].
  final int photoCol;

  /// Columns the grid slides after settling here ([Mismatch.slide] only).
  final int slideCols;

  /// Phase the stop keeps once the gesture has settled here.
  final int settledPhase;

  /// Whether the pinched photo sits in the slot under the fingers.
  bool get tracked => anchorCol == photoCol;
}

/// One cell of the moving lattice at one moment.
class SlotState {
  /// Creates a slot state.
  const SlotState({
    required this.dc,
    required this.dr,
    required this.rect,
    required this.kind,
    required this.oldItem,
    required this.newItem,
    required this.newOpacity,
  });

  /// Columns to the right of the slot under the fingers.
  final int dc;

  /// Rows after the slot under the fingers, along the list's direction.
  final int dr;

  /// Where the cell is on screen.
  final Box rect;

  /// Role of the cell in this interval.
  final SlotKind kind;

  /// Photo the departing grid has in this cell.
  final int? oldItem;

  /// Photo the arriving grid has in this cell.
  final int? newItem;

  /// How far the reflow window has got, 0 before it and 1 after it.
  final double newOpacity;

  /// Whether the cell ends up with a different photo.
  bool get updates => kind == SlotKind.swap;

  /// Photos painted in this cell right now, with their opacity.
  List<({int item, double opacity, bool arriving})> get shown => switch (kind) {
    SlotKind.stable || SlotKind.leaving => [(item: oldItem!, opacity: 1, arriving: false)],
    SlotKind.entering => [(item: newItem!, opacity: 1, arriving: true)],
    SlotKind.swap => [
      if (newOpacity < 1) (item: oldItem!, opacity: 1 - newOpacity, arriving: false),
      if (newOpacity > 0) (item: newItem!, opacity: newOpacity, arriving: true),
    ],
    SlotKind.fadeOut => [if (newOpacity < 1) (item: oldItem!, opacity: 1 - newOpacity, arriving: false)],
    SlotKind.fadeIn => [if (newOpacity > 0) (item: newItem!, opacity: newOpacity, arriving: true)],
  };
}

/// Where one photo starts and ends within an interval.
class ItemPath {
  /// Creates a path.
  const ItemPath({
    required this.item,
    required this.fromSlot,
    required this.fromRect,
    required this.toSlot,
    required this.toRect,
  });

  /// The photo.
  final int item;

  /// Slot the photo occupies at the departing stop.
  final (int dc, int dr) fromSlot;

  /// Rectangle of the photo at the departing stop.
  final Box fromRect;

  /// Slot the photo occupies at the arriving stop.
  final (int dc, int dr) toSlot;

  /// Rectangle of the photo at the arriving stop.
  final Box toRect;

  /// Whether the photo keeps its slot and so travels smoothly with it.
  bool get inPlace => fromSlot == toSlot;
}

/// Everything on screen at one moment of a gesture.
class ZoomFrame {
  /// Creates a frame.
  const ZoomFrame({
    required this.spec,
    required this.from,
    required this.to,
    required this.progress,
    required this.level,
    required this.cell,
    required this.anchor,
    required this.scaleX,
    required this.scaleY,
    required this.newOpacity,
    required this.slots,
    required this.emptyVisible,
  });

  /// The grid.
  final GridSpec spec;

  /// Plan of the stop the interval departs from.
  final StopPlan from;

  /// Plan of the stop the interval arrives at.
  final StopPlan to;

  /// Position inside the interval, 0 at [from] and 1 at [to].
  final double progress;

  /// Position on the ladder.
  final double level;

  /// Cell side.
  final double cell;

  /// Rectangle of the slot under the fingers.
  final Box anchor;

  /// Screen x the lattice scales about.
  final double scaleX;

  /// Screen y the lattice scales about; under the fingers unless a list end holds the grid.
  final double scaleY;

  /// How far the reflow window has got, 0 before it and 1 after it.
  final double newOpacity;

  /// Every visible cell that has a photo.
  final List<SlotState> slots;

  /// Visible cells with no photo in either grid.
  final List<Box> emptyVisible;

  /// Distance between neighbouring cells.
  double get step => cell + spec.gap;

  /// Number of visible cells of each kind.
  Map<SlotKind, int> get counts {
    final result = <SlotKind, int>{};
    for (final slot in slots) {
      result[slot.kind] = (result[slot.kind] ?? 0) + 1;
    }
    return result;
  }

  /// Every place a photo is painted right now: none, one or two.
  List<({Box rect, double opacity, bool arriving, SlotKind kind})> whereIs(int item) => [
    for (final slot in slots)
      for (final shown in slot.shown)
        if (shown.item == item) (rect: slot.rect, opacity: shown.opacity, arriving: shown.arriving, kind: slot.kind),
  ];

  /// Photos painted right now with their rectangle, strongest copy first.
  Map<int, Box> get painted {
    final result = <int, Box>{};
    final strength = <int, double>{};
    for (final slot in slots) {
      for (final shown in slot.shown) {
        if (shown.opacity > (strength[shown.item] ?? 0)) {
          strength[shown.item] = shown.opacity;
          result[shown.item] = slot.rect;
        }
      }
    }
    return result;
  }
}

/// One pinch, from the moment the fingers land.
class PinchGesture {
  PinchGesture._({
    required this.spec,
    required this.policy,
    required this.startColumns,
    required this.focal,
    required this.fingerY,
    required this.v,
    required this.plans,
  });

  /// The grid.
  final GridSpec spec;

  /// Landing rules.
  final ZoomPolicy policy;

  /// Stop the pinch started at.
  final int startColumns;

  /// Photo under the fingers when the pinch started.
  final int focal;

  /// Screen y of the fingers when the pinch started.
  final double fingerY;

  /// How far down the pinched cell the fingers are, 0 to 1.
  final double v;

  /// Plan for every stop on the ladder, keyed by column count.
  final Map<int, StopPlan> plans;

  /// Ladder position of a point [t] of the way from one stop to another.
  double levelBetween(int fromColumns, int toColumns, double t) {
    final a = spec.indexOf(fromColumns).toDouble();
    return a + (spec.indexOf(toColumns) - a) * t;
  }

  /// Fraction of the screen width the lattice scales about between two neighbouring stops.
  double scaleFraction(int fromColumns, int toColumns) =>
      (plans[fromColumns]!.anchorCol - plans[toColumns]!.anchorCol) / (fromColumns - toColumns);

  /// Scroll offset the grid rests at after settling on [columns] with the fingers at [fingerY].
  double restScroll(int columns, {double? fingerY}) {
    final plan = plans[columns]!;
    final finger = spec.toAxis(fingerY ?? this.fingerY);
    final anchorTop = _anchorAxisTop(plan, finger);
    final settled = StopLayout(spec, columns, plan.settledPhase);
    final wanted = spec.gap + settled.row(focal) * settled.step - anchorTop;
    return wanted.clamp(0.0, settled.maxScroll);
  }

  double _anchorAxisTop(StopPlan plan, double fingerAxis) {
    final layout = plan.layout;
    return layout.rowAxisTop(plan.anchorRow, layout.scrollFor(focal, fingerAxis, v));
  }

  /// The frame at a ladder position; [fingerY] follows a vertical pan of the fingers.
  ZoomFrame frame(double level, {double? fingerY}) {
    final last = spec.ladder.length - 1;
    final clamped = level.clamp(0.0, last.toDouble());
    final start = spec.indexOf(startColumns);
    final int di;
    final int ri;
    if (clamped == start) {
      di = start;
      ri = start < last ? start + 1 : start - 1;
    } else if (clamped > start) {
      di = clamped.ceil() - 1;
      ri = di + 1;
    } else {
      di = clamped.floor() + 1;
      ri = di - 1;
    }
    final t = (clamped - di).abs();
    return _interval(
      plans[spec.ladder[di]]!,
      plans[spec.ladder[ri]]!,
      t,
      clamped,
      spec.toAxis(fingerY ?? this.fingerY),
    );
  }

  /// The frame [t] of the way from one stop to another; the stops need not be neighbours.
  ZoomFrame frameBetween(int fromColumns, int toColumns, double t, {double? fingerY}) =>
      frame(levelBetween(fromColumns, toColumns, t), fingerY: fingerY);

  ZoomFrame _interval(StopPlan d, StopPlan r, double t, double level, double fingerAxis) {
    final a = d.layout.columns;
    final b = r.layout.columns;
    final wd = spec.cell(a);
    final wr = spec.cell(b);
    final w = t <= 0 ? wd : (t >= 1 ? wr : math.pow(wd, 1 - t).toDouble() * math.pow(wr, t).toDouble());
    final lambda = (w - wd) / (wr - wd);
    final step = w + spec.gap;

    final leftD = d.layout.left(d.anchorCol);
    final leftR = r.layout.left(r.anchorCol);
    final left = leftD + (leftR - leftD) * lambda;
    final topD = _anchorAxisTop(d, fingerAxis);
    final topR = _anchorAxisTop(r, fingerAxis);
    final top = topD + (topR - topD) * lambda;

    final window = policy.windowEnd - policy.windowStart;
    final x = window <= 0 ? (t >= policy.windowEnd ? 1.0 : 0.0) : ((t - policy.windowStart) / window).clamp(0.0, 1.0);
    final alpha = x * x * (3 - 2 * x);

    bool onRest(StopPlan plan, int dc, int dr, double anchorTop) {
      final col = plan.anchorCol + dc;
      if (col < 0 || col >= plan.layout.columns) return false;
      final rowTop = anchorTop + dr * plan.layout.step;
      return rowTop + plan.layout.cell > _eps && rowTop < spec.height - _eps;
    }

    final slots = <SlotState>[];
    final empty = <Box>[];
    final dcFirst = ((-w - left) / step).floor();
    final dcLast = ((spec.width - left) / step).ceil();
    final drFirst = ((-w - top) / step).floor();
    final drLast = ((spec.height - top) / step).ceil();
    for (var dr = drFirst; dr <= drLast; dr++) {
      for (var dc = dcFirst; dc <= dcLast; dc++) {
        final rect = Box(left + dc * step, spec.toScreenTop(top + dr * step, w), w);
        if (!rect.onScreen(spec)) continue;
        final oldItem = d.layout.itemAt(d.anchorCol + dc, d.anchorRow + dr);
        final newItem = r.layout.itemAt(r.anchorCol + dc, r.anchorRow + dr);
        final onD = onRest(d, dc, dr, topD);
        final onR = onRest(r, dc, dr, topR);
        final hasD = onD && oldItem != null;
        final hasR = onR && newItem != null;
        final SlotKind kind;
        if (hasD && hasR) {
          kind = oldItem == newItem ? SlotKind.stable : SlotKind.swap;
        } else if (hasD) {
          kind = onR ? SlotKind.fadeOut : SlotKind.leaving;
        } else if (hasR) {
          kind = onD ? SlotKind.fadeIn : SlotKind.entering;
        } else {
          empty.add(rect);
          continue;
        }
        slots.add(
          SlotState(dc: dc, dr: dr, rect: rect, kind: kind, oldItem: oldItem, newItem: newItem, newOpacity: alpha),
        );
      }
    }

    final stepD = spec.step(a);
    final stepR = spec.step(b);
    final scaleAxisY = topD - (topR - topD) / (stepR - stepD) * stepD;
    return ZoomFrame(
      spec: spec,
      from: d,
      to: r,
      progress: t,
      level: level,
      cell: w,
      anchor: Box(left, spec.toScreenTop(top, w), w),
      scaleX: spec.gap + (d.anchorCol - r.anchorCol) / (a - b) * (spec.width - spec.gap),
      scaleY: spec.toAxis(scaleAxisY),
      newOpacity: alpha,
      slots: slots,
      emptyVisible: empty,
    );
  }

  /// Where [item] starts and ends between two neighbouring stops.
  ItemPath pathOf(int item, int fromColumns, int toColumns, {double? fingerY}) {
    final finger = spec.toAxis(fingerY ?? this.fingerY);
    (int, int) slot(StopPlan plan) => (plan.layout.col(item) - plan.anchorCol, plan.layout.row(item) - plan.anchorRow);
    Box rect(StopPlan plan) => plan.layout.rect(item, plan.layout.scrollFor(focal, finger, v));
    final d = plans[fromColumns]!;
    final r = plans[toColumns]!;
    return ItemPath(item: item, fromSlot: slot(d), fromRect: rect(d), toSlot: slot(r), toRect: rect(r));
  }

  /// The grid sliding sideways after settling on [columns] ([Mismatch.slide] only).
  ///
  /// [t] runs from 0, the grid as the fingers left it, to 1, the remembered layout.
  Map<int, Box> slideFrame(int columns, double t, {double? fingerY}) {
    final plan = plans[columns]!;
    final layout = plan.layout;
    final scroll = layout.scrollFor(focal, spec.toAxis(fingerY ?? this.fingerY), v);
    final shift = plan.slideCols * layout.step * t;
    final reach = plan.slideCols.abs() + 1;
    final result = <int, Box>{};
    final first = math.max(-1, ((scroll - spec.gap - layout.cell) / layout.step).floor());
    final last = ((scroll + spec.height - spec.gap) / layout.step).ceil();
    for (var row = first; row <= last; row++) {
      for (var col = -reach; col < columns + reach; col++) {
        final item = row * columns + col - layout.phase;
        if (item < 0 || item >= spec.itemCount) continue;
        final box = Box(
          layout.left(col) + shift,
          spec.toScreenTop(layout.rowAxisTop(row, scroll), layout.cell),
          layout.cell,
        );
        if (box.onScreen(spec)) result[item] = box;
      }
    }
    return result;
  }
}

/// The grid across several gestures: it remembers each stop's layout.
class ZoomSession {
  /// Creates a session resting on [columns].
  ZoomSession(
    this.spec, {
    required this.columns,
    Map<int, int>? phases,
    this.scroll = 0,
    this.policy = const ZoomPolicy(),
  }) : phases = {for (final c in spec.ladder) c: (phases?[c] ?? 0) % c};

  /// The grid.
  final GridSpec spec;

  /// Landing rules.
  final ZoomPolicy policy;

  /// Remembered phase of every stop.
  final Map<int, int> phases;

  /// Stop the grid rests on.
  int columns;

  /// Scroll offset at rest, measured from the edge the list starts at.
  double scroll;

  /// Layout of the stop the grid rests on.
  StopLayout get layout => StopLayout(spec, columns, phases[columns]!);

  /// Every photo on screen at rest with its rectangle.
  Map<int, Box> get visible => layout.visible(scroll);

  /// Photo at a screen point, or null.
  int? itemAtPoint(double x, double y) {
    for (final entry in visible.entries) {
      final box = entry.value;
      if (x >= box.left && x < box.right && y >= box.top && y < box.bottom) return entry.key;
    }
    return null;
  }

  /// Scrolls so the centre of [item] sits at screen [y] (mid-screen by default), inside the list.
  void show(int item, {double? y}) {
    scroll = layout.scrollFor(item, spec.toAxis(y ?? spec.height / 2), 0.5);
  }

  /// Starts a pinch on [item].
  ///
  /// [fingerY] defaults to the centre of the photo. [side] breaks a tie between
  /// two landing columns: negative for fingers left of centre, positive for right.
  PinchGesture pinch({required int item, double? fingerY, int side = 0}) {
    final start = layout;
    final axisTop = start.rowAxisTop(start.row(item), scroll);
    final fingerAxis = fingerY == null ? axisTop + start.cell / 2 : spec.toAxis(fingerY);
    final v = (fingerAxis - axisTop) / start.cell;
    final a = start.col(item);
    final u = (a + 0.5) / columns;

    StopPlan next(StopPlan prev, int target, {required bool zoomIn}) {
      final span = (prev.layout.columns - target).abs();
      final lo = zoomIn ? math.max(0, prev.anchorCol - span) : prev.anchorCol;
      final hi = zoomIn ? math.min(target - 1, prev.anchorCol) : math.min(target - 1, prev.anchorCol + span);
      final nearest = zoomIn
          ? (u * target).floor()
          : _landOut(a, columns, target, side, edgeKeepsEdge: policy.edgeKeepsEdge);
      final geo = nearest.clamp(lo, hi);
      StopPlan build(int phase, int anchorCol, {int slide = 0, int? settled}) {
        final laid = StopLayout(spec, target, phase);
        return StopPlan(
          layout: laid,
          anchorCol: anchorCol,
          anchorRow: laid.row(item),
          photoCol: laid.col(item),
          slideCols: slide,
          settledPhase: settled ?? phase,
        );
      }

      final around = (geo - item) % target;
      if ((zoomIn ? policy.zoomIn : policy.zoomOut) == Landing.keep) return build(around, geo);
      final remembered = phases[target]!;
      final p = (item + remembered) % target;
      // The photo may stay in the slot under the fingers when its cell there
      // overlaps the cell the pinch started on.
      final cellLeft = spec.gap + p * spec.step(target);
      final fits = cellLeft < start.left(a) + start.cell - _eps && cellLeft + spec.cell(target) > start.left(a) + _eps;
      if (prev.tracked && fits && p >= lo && p <= hi) return build(remembered, p);
      return switch (policy.mismatch) {
        Mismatch.hop => build(remembered, geo),
        Mismatch.slide => build(around, geo, slide: p - geo, settled: remembered),
        Mismatch.rephase => build(around, geo),
      };
    }

    final plans = <int, StopPlan>{
      columns: StopPlan(
        layout: start,
        anchorCol: a,
        anchorRow: start.row(item),
        photoCol: a,
        slideCols: 0,
        settledPhase: start.phase,
      ),
    };
    final index = spec.indexOf(columns);
    var prev = plans[columns]!;
    for (var k = index - 1; k >= 0; k--) {
      plans[spec.ladder[k]] = prev = next(prev, spec.ladder[k], zoomIn: true);
    }
    prev = plans[columns]!;
    for (var k = index + 1; k < spec.ladder.length; k++) {
      plans[spec.ladder[k]] = prev = next(prev, spec.ladder[k], zoomIn: false);
    }
    return PinchGesture._(
      spec: spec,
      policy: policy,
      startColumns: columns,
      focal: item,
      fingerY: spec.toScreenTop(fingerAxis, 0),
      v: v,
      plans: plans,
    );
  }

  /// Ends [gesture] on the stop nearest to [level].
  ///
  /// Every stop from the start to that one, itself included, remembers the
  /// layout the gesture gave it: a stop the fingers only passed through must
  /// come back the same on the way out.
  void settle(PinchGesture gesture, double level, {double? fingerY}) {
    final index = level.round().clamp(0, spec.ladder.length - 1);
    final target = spec.ladder[index];
    scroll = gesture.restScroll(target, fingerY: fingerY);
    final start = spec.indexOf(gesture.startColumns);
    for (var k = start; k != index;) {
      k += index > start ? 1 : -1;
      phases[spec.ladder[k]] = gesture.plans[spec.ladder[k]]!.settledPhase;
    }
    columns = target;
  }

  static int _landOut(int a, int from, int to, int side, {required bool edgeKeepsEdge}) {
    if (edgeKeepsEdge && from > 1 && a == 0) return 0;
    if (edgeKeepsEdge && from > 1 && a == from - 1) return to - 1;
    final x = (a + 0.5) * to / from;
    if ((x - x.roundToDouble()).abs() < 1e-9) return x.round() - (side <= 0 ? 1 : 0);
    return x.floor();
  }
}
