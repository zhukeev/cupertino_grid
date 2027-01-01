part of '../pinch_morph.dart';

/// Width of the progress sliver at the interval's arriving edge where the
/// arriving layer may paint outside the next screen (exact stop tiles).
const double _boundaryBand = 0.03;

/// Emits the classified tile layers and section pills for one morph frame.
/// The per-frame constants (lattices, focal coords, fade position, rest
/// windows) arrive via the constructor; [emit] walks the union of both
/// lattices' visible slot windows once and returns the three paint layers
/// plus the pill list.
///
/// The walk keeps the current slot's facts in private fields (set once per
/// slot by [_emitSlot]) so the per-direction steps read them without any
/// per-slot allocation — this is the package's hottest loop. The per-slot
/// steps are `vm:prefer-inline`: as plain calls they measured ~10% slower.
final class _TileEmitter {
  _TileEmitter({
    required this.larger,
    required this.denser,
    required this.emittedFocalLeft,
    required this.focalTop,
    required this.strideX,
    required this.strideY,
    required this.cellWidth,
    required this.cellHeight,
    required this.focalColumnLarger,
    required this.focalRowLarger,
    required this.focalColumnDenser,
    required this.focalRowDenser,
    required this.listLarger,
    required this.listDenser,
    required this.viewport,
    required this.clipTop,
    required this.denserEndFocalTop,
    required this.denserEndClipTop,
    required this.reversed,
    required this.progress,
    required this.crossfade,
    required this.zoomIn,
    required this.restScrolls,
    required this.lowerStop,
    required this.origin,
    required this.isSectionStart,
  });

  /// The larger-tile (sparser) stop of the interval.
  final MorphGridStop larger;

  /// The denser stop of the interval.
  final MorphGridStop denser;

  /// The emitted band's anchor: the focal slot's left edge this frame
  /// (the pinch-start pivot from `PinchMorph._emittedFocalLeftX`) and
  /// its resolved top. Every slot emits at
  /// `emittedFocalLeft + columnOffset·strideX`,
  /// `focalTop + rowOffset·strideY` — one rigid lattice, so adjacent
  /// slots stay adjacent and no gaps open.
  final double emittedFocalLeft;
  final double focalTop;

  /// This frame's interpolated slot pitch and cell size — shared by
  /// every emitted slot.
  final double strideX;
  final double strideY;
  final double cellWidth;
  final double cellHeight;

  /// The focal item's slot coordinates in each stop's lattice.
  final int focalColumnLarger;
  final int focalRowLarger;
  final int focalColumnDenser;
  final int focalRowDenser;

  /// The list each stop's lattice shows, see [_ShownList].
  final _ShownList listLarger;
  final _ShownList listDenser;
  final Size viewport;

  /// Header clearance the band starts under.
  final double clipTop;

  /// The same two at the denser end of the interval with the fingers still
  /// down: the focal slot's top there, and the clip. They say which rows past
  /// the end of the list are off the screen by then.
  final double denserEndFocalTop;
  final double denserEndClipTop;

  /// Mirrored emission about the horizontal axis (reversed scroll axis).
  final bool reversed;

  /// Raw interval progress — `0` means resting at the lower stop (the
  /// denser stop's window then collapses onto the larger's).
  final double progress;

  /// Photo-crossfade position — eased ahead of the position reflow so
  /// images snap
  /// early inside the window (see `frame()`).
  final double crossfade;

  /// Travelling toward the sparser stop (level below the pinch's start).
  final bool zoomIn;

  /// Rest scroll of each stop and this interval's lower index — the
  /// windows each stop actually repaints during the reflow.
  final List<double> restScrolls;
  final int lowerStop;
  final double origin;

  /// Section-start predicate from `frame()` — pills ride these items.
  final bool Function(int index) isSectionStart;

  // Output layers, in paint order, plus the pills.
  final _underTiles = <MorphTile>[];
  final _stableTiles = <MorphTile>[];
  final _overTiles = <MorphTile>[];
  final _pills = <MorphPill>[];

  // Per-frame facts, set at the top of [emit].
  int _windowTopSparser = 0;
  int _windowBottomSparser = 0;
  int _windowTopDenser = 0;
  int _windowBottomDenser = 0;
  int _denserLastRow = 0;
  int _sparserTileSize = 0;
  int _denserTileSize = 0;

  // The current slot's facts, set by [_emitSlot] — see the comments there.
  int _columnOffset = 0;
  int _rowOffset = 0;
  Rect _tile = Rect.zero;
  int _sparserItem = 0;
  int _denserItem = 0;
  bool _hasSparser = false;
  bool _hasDenser = false;
  bool _sparserInRect = false;
  bool _onNextScreen = false;
  bool _arrivingVisible = false;
  bool _arrivingPaints = false;
  bool _rowSlidesOut = false;

  /// Runs the emission: returns (under, stable, over) tile layers in paint
  /// order and the section pills.
  (List<MorphTile>, List<MorphTile>, List<MorphTile>, List<MorphPill>) emit() {
    // The emitted band is a single lattice anchored at
    // (emittedFocalLeft, focalTop), so the visible slot-offset range is
    // one interval — each margin below covers slots slivered on an edge.
    // Every range includes offset 0: the focal slot always emits (see
    // [_emitSlot]).
    final minColumnOffset = math.min(((-cellWidth - emittedFocalLeft) / strideX).floor() - 1, 0);
    final maxColumnOffset = math.max(((viewport.width - emittedFocalLeft) / strideX).floor() + 1, 0);
    final minRowOffset = math.min(((clipTop - cellHeight - focalTop) / strideY).floor() - 1, 0);
    final maxRowOffset = math.max(((viewport.height - focalTop) / strideY).floor() + 1, 0);

    _denserLastRow = denser.rowOf(listDenser.itemCount - 1);

    final (windowTopSparser, windowBottomSparser) = _nextScreen(larger, focalRowLarger, restScrolls[lowerStop]);
    final (windowTopDenser, windowBottomDenser) = progress == 0
        ? (windowTopSparser, windowBottomSparser)
        : _nextScreen(denser, focalRowDenser, restScrolls[lowerStop + 1]);
    _windowTopSparser = windowTopSparser;
    _windowBottomSparser = windowBottomSparser;
    _windowTopDenser = windowTopDenser;
    _windowBottomDenser = windowBottomDenser;
    _sparserTileSize = larger.tileWidth.ceil();
    _denserTileSize = denser.tileWidth.ceil();

    for (var rowOffset = minRowOffset; rowOffset <= maxRowOffset; rowOffset++) {
      for (var columnOffset = minColumnOffset; columnOffset <= maxColumnOffset; columnOffset++) {
        _emitSlot(columnOffset, rowOffset);
      }
    }
    return (_underTiles, _stableTiles, _overTiles, _pills);
  }

  /// A stop's "next screen": the rows its own grid shows at scroll [rest],
  /// counted off the focal row. A row belongs to it when any of its tiles
  /// would be emitted on the landed frame, by the same half-pixel slack as in
  /// [_emitSlot]; a row that only reaches the screen with the gap after it
  /// does not. Only slots inside the window update their photo during the
  /// reflow; slots outside keep the photo they already had instead of
  /// remapping to an item the destination screen doesn't have (iOS's ghost
  /// edges on a 16→5 pinch).
  (int, int) _nextScreen(MorphGridStop stop, int focalRow, double rest) {
    final focalRowTop = stop.rowTop(focalRow, origin) - rest;
    return (
      focalRow - ((focalRowTop - stop.spacing - 0.5) / stop.rowStride).ceil(),
      focalRow + ((viewport.height - 0.5 - focalRowTop) / stop.rowStride).ceil() - 1,
    );
  }

  /// Whether the row at [rowOffset] is on screen at the denser end of the
  /// interval.
  ///
  /// It decides what becomes of a whole row past the end of the denser stop's
  /// list. A row that is off the screen by then slides out there as the
  /// lattice moves, so it stays solid: fading it would show the background for
  /// a moment. A row that would still be there is not on the next screen. It
  /// goes with the photos that change; kept solid, it would stand below the
  /// last row to the end of the pinch and vanish in one frame. That is so for
  /// a list shorter than the screen, which no edge of the screen pulls on, and
  /// in the inset after the last row of any list.
  bool _onScreenAtDenserEnd(int rowOffset) {
    final top = denserEndFocalTop + rowOffset * denser.rowStride;
    return top + denser.tileHeight > denserEndClipTop + 0.5 && top < viewport.height - 0.5;
  }

  /// Resolves the facts of the slot at ([columnOffset], [rowOffset]) and
  /// emits its tiles and pills.
  @pragma('vm:prefer-inline')
  void _emitSlot(int columnOffset, int rowOffset) {
    // The slot's emitted rect — anchored directly on the band: the focal
    // slot's glide position plus this slot's offset at the shared stride.
    // No blend needed: both stops' slot spaces anchor the same focal slot,
    // so their position difference is a uniform translation.
    final rect = Rect.fromLTWH(
      emittedFocalLeft + columnOffset * strideX,
      focalTop + rowOffset * strideY,
      cellWidth,
      cellHeight,
    );
    // Half-pixel slack: slivers resting exactly on an edge would otherwise
    // flicker in and out with float noise. The focal slot itself is
    // exempt: under the centre-scale anchor an off-centre focal
    // legitimately slides fully past a bezel mid-gesture, and callers (and
    // tests) rely on its tile being emitted (position reads, layer keys,
    // the "focal is always in the frame" invariant) even while it paints
    // nothing onscreen.
    if (rowOffset != 0 || columnOffset != 0) {
      if (rect.right <= 0.5 ||
          rect.left >= viewport.width - 0.5 ||
          rect.bottom <= clipTop + 0.5 ||
          rect.top >= viewport.height - 0.5) {
        return;
      }
    }
    _columnOffset = columnOffset;
    _rowOffset = rowOffset;
    // Emit in real screen coords — mirrored about the horizontal axis when
    // the scroll axis is reversed.
    _tile = reversed
        ? Rect.fromLTRB(rect.left, viewport.height - rect.bottom, rect.right, viewport.height - rect.top)
        : rect;

    // The item each slot holds resolves through the stop's real slot→item
    // mapping: interior rows are linear in ±columnOffset either way
    // (mirrored rows descend), and the clamped head/tail rows and phase
    // holes report −1 so the partner lattice — not an extrapolated item —
    // fills them, exactly as the committed grid leaves them empty.
    final denserRow = focalRowDenser + rowOffset;
    _denserItem = _itemIn(denser, listDenser, denserRow * denser.columns + focalColumnDenser + columnOffset);
    _hasDenser = _denserItem >= 0;
    final horizontallyVisible = rect.center.dx >= 0 && rect.center.dx < viewport.width;

    // The larger-tile stop's photo in this slot: same slot offset from the
    // focal photo, in that stop's (helical) column count.
    final sparserRow = focalRowLarger + rowOffset;
    _sparserItem = _itemIn(larger, listLarger, sparserRow * larger.columns + focalColumnLarger + columnOffset);
    _hasSparser = _sparserItem >= 0;

    // Gate on the SLOT's destination coordinates (a strict rectangle), never
    // on item membership — AGENTS.md "Image gating (next screen)".
    _sparserInRect =
        (focalColumnLarger + columnOffset) >= 0 &&
        (focalColumnLarger + columnOffset) < larger.columns &&
        sparserRow >= _windowTopSparser &&
        sparserRow <= _windowBottomSparser;
    final denserInRect =
        (focalColumnDenser + columnOffset) >= 0 &&
        (focalColumnDenser + columnOffset) < denser.columns &&
        denserRow >= _windowTopDenser &&
        denserRow <= _windowBottomDenser;
    _onNextScreen = zoomIn ? _sparserInRect : denserInRect;
    final arrivingBoundary = zoomIn ? progress < _boundaryBand : progress > 1 - _boundaryBand;
    // The single predicate behind every "may the arriving layer paint
    // here" question: inside the destination rectangle (plus, zoom-out,
    // new territory — slots outside the departing stop's own rectangle),
    // or inside the boundary band the arriving side owns. Every emit
    // condition and opacity below keys off it — if any drifted to a copy,
    // the departing layer could be dropped while nothing arrives to cover
    // it.
    _arrivingVisible = zoomIn
        ? _onNextScreen || arrivingBoundary
        : _onNextScreen || !_sparserInRect || arrivingBoundary;
    // Does the arriving copy actually cover this slot this frame — the
    // arriving lattice has an item here, it differs from the departing
    // one, and its paint gate is open. The keep-departing guard keys on
    // it: a slot whose arriving item paints nothing keeps its departing
    // photo to the interval end.
    _arrivingPaints = (zoomIn ? _hasSparser : _hasDenser) && _denserItem != _sparserItem && _arrivingVisible;

    // `denserItem == sparserItem` means the same item occupies this slot
    // offset in both lattices — it is real content at both ends of the
    // transition, so it stays solid regardless of where the rest-screen
    // window currently sits — as long as its destination slot is on the
    // next screen (otherwise it is departing-only).
    if (_hasDenser && _hasSparser && _denserItem == _sparserItem && _onNextScreen) {
      _stableTiles.add(_tileOf(_denserItem, 1.0, _sparserTileSize, arriving: false));
    } else {
      _rowSlidesOut = !_hasDenser && (denserRow < 0 || denserRow > _denserLastRow) && !_onScreenAtDenserEnd(rowOffset);
      if (zoomIn) {
        _emitZoomIn();
      } else {
        _emitZoomOut();
      }
    }
    _emitPills(horizontallyVisible);
  }

  /// The item in [slot] of [stop]'s lattice, by its index in the current
  /// list; -1 for none.
  @pragma('vm:prefer-inline')
  int _itemIn(MorphGridStop stop, _ShownList list, int slot) {
    final item = stop.itemAt(slot, list.itemCount);
    if (item < 0 || item >= list.itemCount) return -1;
    final now = list.now;
    return now == null ? item : now(item);
  }

  /// Zoom-in arm: departing `denser` coverage, the arriving `sparser` rest
  /// carrier, and the `sparser` ghost over it.
  @pragma('vm:prefer-inline')
  void _emitZoomIn() {
    // Departing `denser` stays solid — it is both the coverage and the
    // ghost: outside the larger stop's window the old photo simply remains
    // until its slot slides off. Where the arriving stop has no item in
    // this slot at all it is new content rather than a ghost, so it fades
    // in with the window instead of snapping to full opacity the moment
    // crossfade leaves 0. Off the next screen the departing photo also
    // covers the pre-window region (`progress > 0`) where `crossfade` is
    // still 0 — otherwise the pure-lattice frame would swap the cell to the
    // arriving photo before the window; it may only be replaced at the
    // commit itself.
    //
    // Its onNextScreen flag drives the lone warp: a departing photo inside
    // the morph region warps with it; outside it stays rigid coverage.
    if (_hasDenser && (crossfade > 0 || (!_arrivingPaints && progress > 0))) {
      _underTiles.add(_tileOf(_denserItem, _hasSparser ? 1.0 : crossfade, _denserTileSize, arriving: false));
    }
    // The arriving stop's rest tile always emits (`crossfade <= 0` keeps
    // stop-boundary frames exact) — but off-screen slots only inside the
    // boundary band, so their cells hold the departing photo until the
    // stop is actually reached. A padding slot's fade-in stays keyed at
    // off-screen slots too, but paints at 0 outside its boundary band —
    // popping the key in or out mid-window would break continuity. The
    // rest-keyed carrier and the padding are both arriving content.
    if (_hasSparser && ((crossfade <= 0 && _arrivingVisible) || (!_hasDenser && crossfade < 1))) {
      _underTiles.add(
        _tileOf(
          _sparserItem,
          // A slot past the end of the denser list showed nothing until now.
          // It comes in with the photos that change, on the next screen or in
          // a row that slides in from outside; elsewhere it stays empty.
          _arrivingVisible || _rowSlidesOut ? 1 - crossfade : 0.0,
          _sparserTileSize,
          arriving: true,
        ),
      );
    }
    // `denserItem == sparserItem` lands here only when the slot is off the
    // next screen — the "arriving" side is the same departing photo, so no
    // ghost layer may emit for it. The ghost itself stays keyed but paints
    // at 0 off the next screen outside the boundary band.
    if (_hasSparser && _hasDenser && crossfade > 0 && _denserItem != _sparserItem) {
      _overTiles.add(_tileOf(_sparserItem, _arrivingVisible ? 1 - crossfade : 0.0, _sparserTileSize, arriving: true));
    }
  }

  /// Zoom-out arm: departing `sparser` coverage and the arriving `denser`
  /// ghost over it.
  @pragma('vm:prefer-inline')
  void _emitZoomOut() {
    // Departing `sparser` stays solid and rigid under `denser`, which
    // materialises only inside the denser stop's next screen. A slot whose
    // arriving copy can't paint keeps it to the interval end
    // (`progress < 1`) since nothing arrives to cover it — `crossfade`
    // saturates early and would drop it mid-frame leaving an uncovered
    // pop. A wrapped slot (off the departing stop's own screen) whose
    // destination has no photo at all — past the list's head or tail — is
    // not held: its photo repeats one shown at its real slot, so it fades
    // with the crossfade like any content the destination doesn't have.
    //
    // Its onNextScreen flag only steers the debug veil (a departing op
    // never lone-warps).
    if (_hasSparser &&
        (_rowSlidesOut || crossfade < 1 || (!_arrivingPaints && progress < 1 && (_sparserInRect || _hasDenser)))) {
      _underTiles.add(
        _tileOf(_sparserItem, _hasDenser || _rowSlidesOut ? 1.0 : 1 - crossfade, _sparserTileSize, arriving: false),
      );
    }
    // `denserItem == sparserItem` lands here only when the slot is off the
    // next screen — no ghost of the departing photo. The ghost stays keyed
    // but paints at 0 off the next screen outside the boundary band, where
    // the rest-key identity needs it opaque.
    if (_hasDenser && crossfade > 0 && _denserItem != _sparserItem) {
      _overTiles.add(_tileOf(_denserItem, _arrivingVisible ? crossfade : 0.0, _denserTileSize, arriving: true));
    }
  }

  /// Pills ride their tile's emitted top; arriving-layer pills follow the
  /// same next-screen gate as their tiles.
  @pragma('vm:prefer-inline')
  void _emitPills(bool horizontallyVisible) {
    if (horizontallyVisible &&
        larger.showsLabels &&
        _hasSparser &&
        isSectionStart(_sparserItem) &&
        (zoomIn ? _onNextScreen : crossfade < 1)) {
      _pills.add((
        index: _sparserItem,
        columnOffset: _columnOffset,
        rowOffset: _rowOffset,
        top: _tile.top,
        opacity: 1 - crossfade,
        layer: 0,
      ));
    }
    if (horizontallyVisible &&
        denser.showsLabels &&
        _hasDenser &&
        isSectionStart(_denserItem) &&
        (zoomIn ? crossfade > 0 : _onNextScreen && crossfade > 0)) {
      _pills.add((
        index: _denserItem,
        columnOffset: _columnOffset,
        rowOffset: _rowOffset,
        top: _tile.top,
        opacity: zoomIn ? 1.0 : crossfade,
        layer: 1,
      ));
    }
  }

  /// The current slot's tile: only what differs between call sites is
  /// passed; slot offsets, rect and the next-screen flag are shared.
  @pragma('vm:prefer-inline')
  MorphTile _tileOf(int index, double opacity, int targetSize, {required bool arriving}) => (
    index: index,
    columnOffset: _columnOffset,
    rowOffset: _rowOffset,
    rect: _tile,
    opacity: opacity,
    targetSize: targetSize,
    onNextScreen: _onNextScreen,
    arriving: arriving,
  );
}
