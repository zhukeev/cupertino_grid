part of '../cupertino_grid.dart';

/// Dark translucent capsule naming a section on dense grids.
final class _SectionPill extends StatelessWidget {
  const _SectionPill({required this.label, required this.extent});

  final String label;

  /// Band height — always `PinchMorphStyle.pillExtent`; the render object
  /// enforces the same value at layout, so geometry and paint agree.
  final double extent;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: extent,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(8)),
      child: Text(
        label,
        maxLines: 1,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Slot identity of an [_MorphOverlay] child — which frame slot it fills.
final class _OverlayChildData extends ContainerBoxParentData<RenderBox> {
  /// Grid item for tile children, -1 otherwise.
  int tileIndex = -1;

  /// Pill layer (0 = larger-tile stop, 1 = denser) and the section's item
  /// index — pill slots only.
  int pillLayer = -1;
  int pillIndex = -1;

  bool isHeader = false;
}

/// Marks an [_MorphOverlay] child as a tile, section pill or the header so
/// the render object can lay it out at its frame slot.
final class _OverlaySlot extends ParentDataWidget<_OverlayChildData> {
  const _OverlaySlot.tile(this.tileIndex, {super.key, required super.child})
    : pillLayer = -1,
      pillIndex = -1,
      isHeader = false;

  const _OverlaySlot.pill(this.pillLayer, this.pillIndex, {super.key, required super.child})
    : tileIndex = -1,
      isHeader = false;

  const _OverlaySlot.header({super.key, required super.child})
    : tileIndex = -1,
      pillLayer = -1,
      pillIndex = -1,
      isHeader = true;

  final int tileIndex;
  final int pillLayer;
  final int pillIndex;
  final bool isHeader;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as _OverlayChildData;
    var needsLayout = false;
    if (data.tileIndex != tileIndex) {
      data.tileIndex = tileIndex;
      needsLayout = true;
    }
    if (data.pillLayer != pillLayer) {
      data.pillLayer = pillLayer;
      needsLayout = true;
    }
    if (data.pillIndex != pillIndex) {
      data.pillIndex = pillIndex;
      needsLayout = true;
    }
    if (data.isHeader != isHeader) {
      data.isHeader = isHeader;
      needsLayout = true;
    }
    if (needsLayout) renderObject.parent?.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => _MorphOverlay;
}

/// What the overlay asks the widget layer to mount next — tile indices and
/// `(layer, sectionIndex)` pill slots appearing in the current frame. Tile
/// requests are streak-gated: a slot must stay unpainted for a few layouts
/// before it lands here, so a decode racing the pointer never pays a mount.
typedef _OverlaySlotsNeeded = void Function(Set<int> tileIndices, Set<(int, int)> pillSlots);

/// The morph overlay as one render object. Per pinch frame it relayouts —
/// the frame math, per-child offsets and opacities live in layout, paint
/// order comes straight from the frame — so no widget subtree rebuilds
/// while the fingers move. Tiles with a decoded [ui.Image] skip child
/// widgets entirely and are painted with [Canvas.drawImageRect].
final class _MorphOverlay extends MultiChildRenderObjectWidget {
  const _MorphOverlay({
    required this.morph,
    required this.sectionStarts,
    required this.background,
    required this.missingTile,
    required this.spacing,
    required this.imageFor,
    required this.imagesInvalidated,
    required this.tileEffect,
    required this.onSlotsNeeded,
    required this.onVisibleItemsChanged,
    required this.style,
    required this.devicePixelRatio,
    required super.children,
  });

  final PinchMorph morph;
  final Set<int> sectionStarts;
  final Color background;
  final Color missingTile;
  final double spacing;
  final ui.Image? Function(int index, int targetSize)? imageFor;
  final Listenable? imagesInvalidated;

  /// Pixel transform for decoded-image tiles — `null` keeps the plain
  /// cover-fit draw; widget-painted slots are unaffected.
  final TileMorphEffect? tileEffect;
  final _OverlaySlotsNeeded? onSlotsNeeded;

  /// Fires when the index set the emitted frame paints changes — the
  /// priority set an image cache should serve first.
  final void Function(Set<int> indices)? onVisibleItemsChanged;

  /// Morph tuning — pills, the sticky-image cache and the image fade read it.
  final PinchMorphStyle style;

  /// Turns a tile's logical `targetSize` into the pixels it can show.
  final double devicePixelRatio;

  @override
  _RenderMorphOverlay createRenderObject(BuildContext context) => _RenderMorphOverlay(
    morph: morph,
    sectionStarts: sectionStarts,
    background: background,
    missingTile: missingTile,
    spacing: spacing,
    imageFor: imageFor,
    imagesInvalidated: imagesInvalidated,
    tileEffect: tileEffect,
    onSlotsNeeded: onSlotsNeeded,
    onVisibleItemsChanged: onVisibleItemsChanged,
    style: style,
    devicePixelRatio: devicePixelRatio,
  );

  @override
  void updateRenderObject(BuildContext context, covariant _RenderMorphOverlay renderObject) {
    renderObject
      ..morph = morph
      ..sectionStarts = sectionStarts
      ..background = background
      ..missingTile = missingTile
      ..spacing = spacing
      ..imageFor = imageFor
      ..imagesInvalidated = imagesInvalidated
      ..tileEffect = tileEffect
      ..onSlotsNeeded = onSlotsNeeded
      ..onVisibleItemsChanged = onVisibleItemsChanged
      ..style = style
      ..devicePixelRatio = devicePixelRatio;
  }
}

/// One paint op of the current frame, in back-to-front order: a decoded
/// [image], a laid-out [child], or — neither set — the placeholder tint for
/// a slot whose content is not ready yet. One allocation per op, like the
/// record it replaced; the named constructors fill every field per kind.
final class _OverlayPaintOp {
  /// A decoded-image tile. With [morphFrom] set the op is the arriving half
  /// of a swap pair and paints the pair morph [morphFrom]→[image] at its
  /// opacity, along the flow field keyed [swapKey].
  _OverlayPaintOp.image(
    MorphTile tile,
    ui.Image this.image,
    this.debugColor, {
    this.morphFrom,
    this.swapKey,
    this.fade,
    this.child,
  }) : assert((morphFrom == null) == (swapKey == null)),
       rect = tile.rect,
       opacity = tile.opacity,
       onNextScreen = tile.onNextScreen,
       arriving = tile.arriving;

  /// A tile with neither a decoded image nor a mounted child.
  _OverlayPaintOp.placeholder(MorphTile tile, this.debugColor)
    : image = null,
      child = null,
      rect = tile.rect,
      opacity = tile.opacity,
      morphFrom = null,
      swapKey = null,
      fade = null,
      onNextScreen = tile.onNextScreen,
      arriving = tile.arriving;

  /// A tile painted by its mounted widget [child].
  _OverlayPaintOp.tileChild(MorphTile tile, RenderBox this.child, this.debugColor)
    : image = null,
      rect = tile.rect,
      opacity = tile.opacity.clamp(0.0, 1.0),
      morphFrom = null,
      swapKey = null,
      fade = null,
      onNextScreen = tile.onNextScreen,
      arriving = tile.arriving;

  /// A section pill's mounted [child].
  _OverlayPaintOp.pill(RenderBox this.child, this.rect, double opacity)
    : image = null,
      opacity = opacity.clamp(0.0, 1.0),
      morphFrom = null,
      swapKey = null,
      fade = null,
      debugColor = null,
      onNextScreen = false,
      arriving = false;

  final ui.Image? image;

  /// The mounted widget of a tile or pill. Next to an [image] it is the
  /// widget the picture fades in over.
  final RenderBox? child;
  final Rect rect;
  final double opacity;

  /// The departing photo of a swap pair — set only on the pair's arriving op.
  final ui.Image? morphFrom;

  /// `(departingIndex, arrivingIndex)` of a swap pair — set with [morphFrom].
  final (int, int)? swapKey;

  /// The change of picture this tile is in the middle of, if any.
  final _ImageFade? fade;
  final Color? debugColor;
  final bool onNextScreen;

  /// Destination-lattice content — the arriving stop's item at the slot.
  /// Arriving ops may morph in through the tile effect; departing
  /// coverage and stable copies stay rigid.
  final bool arriving;
}

/// The overlay's own handle of the last decoded image painted per item
/// index. [_MorphOverlay.imageFor] can lapse under cache pressure
/// mid-gesture; repainting the last frame keeps the slot from flashing the
/// placeholder tint (or remounting a child) for pixels it already showed.
///
/// Invariants:
/// * Every handle in the cache is a clone the cache owns; the byte count is
///   their decoded size, kept within the budget [remember] is given.
/// * A handle leaving the cache (eviction, replacement, [retireAll]) is
///   retired, not disposed: paint ops reference sticky handles directly (no
///   per-op clone), so it may still be painted this frame. [disposeRetired]
///   runs at the start of the next layout, after that paint.
/// * Entries are valid for one item epoch only (see [resetForEpoch]).
final class _StickyImageCache {
  final _images = <int, ui.Image>{};
  int _bytes = 0;
  int _epoch = -1;
  final _retired = <ui.Image>[];

  ui.Image? operator [](int index) => _images[index];

  /// Retires every entry when [epoch] differs from the one the cache was
  /// filled under, and returns whether it did. A resync renumbers every
  /// index, so a stale hit would repaint the item that USED to sit at an
  /// index — a one-frame wrong photo — until the real decode lands.
  bool resetForEpoch(int epoch) {
    if (epoch == _epoch) return false;
    retireAll();
    _epoch = epoch;
    return true;
  }

  /// Keeps an owned handle of a just-resolved tile [image] and returns it,
  /// valid at least until the next [disposeRetired]. Past [budget] bytes the
  /// oldest entries outside [visible] (the indices the frame paints) evict
  /// first, so a fast scroll or a random-date jump keeps the screen the user
  /// is looking at; a visible entry evicts only when every one is visible.
  ///
  /// The common case — the provider hands back the image already retained
  /// for this index — only bumps the entry's recency: no clone, no dispose,
  /// no budget walk.
  ui.Image remember(int index, ui.Image image, {required int budget, required Set<int> visible}) {
    final previous = _images.remove(index);
    if (previous != null && previous.isCloneOf(image)) {
      _images[index] = previous;
      return previous;
    }
    if (previous != null) _retire(previous);
    final clone = image.clone();
    _images[index] = clone;
    _bytes += _sizeOf(clone);
    while (_bytes > budget && _images.isNotEmpty) {
      var evictKey = _images.keys.first;
      for (final k in _images.keys) {
        if (!visible.contains(k)) {
          evictKey = k;
          break;
        }
      }
      _retire(_images.remove(evictKey)!);
    }
    return clone;
  }

  /// Retires every entry.
  void retireAll() {
    _retired.addAll(_images.values);
    _images.clear();
    _bytes = 0;
  }

  /// Disposes the handles retired since the last call.
  void disposeRetired() {
    for (final image in _retired) {
      image.dispose();
    }
    _retired.clear();
  }

  void _retire(ui.Image image) {
    _bytes -= _sizeOf(image);
    _retired.add(image);
  }

  static int _sizeOf(ui.Image image) => image.width * image.height * _bytesPerPixel;
}

/// One tile's change from what it showed to a better picture.
final class _ImageFade {
  _ImageFade(this.from, {required this.fromChild});

  /// The picture the tile showed, or null when it showed its widget or the
  /// placeholder tint. An own handle; valid while [progress] is below 1.
  final ui.Image? from;

  /// Whether the tile showed its mounted widget.
  final bool fromChild;

  Duration? _start;

  /// 0 — only [from] shows; 1 — only the new picture does.
  double progress = 0;
}

/// The picture changes running in the overlay, per item index. They run on
/// frame time, not on the morph level, so a tile finishes its change while
/// the fingers hold still.
///
/// Invariant: every [_ImageFade.from] is a clone this class owns, disposed
/// when its fade ends or in [clear]. Ops may still hold an ended fade: at
/// progress 1 paint never touches `from`.
final class _ImageFades {
  _ImageFades({required this.onTick, required this.onReleased});

  /// Called on every frame a fade moved.
  final void Function() onTick;

  /// Called when a fade ended that had held back a newer picture.
  final void Function() onReleased;

  final _fades = <int, _ImageFade>{};
  final _heldBack = <int>{};
  Duration duration = Duration.zero;
  int? _frameCallback;

  _ImageFade? operator [](int index) => _fades[index];

  /// Starts the change of [index] away from [from]; without one, from the
  /// tile's widget ([fromChild]) or the placeholder tint.
  void start(int index, {ui.Image? from, bool fromChild = false}) {
    if (duration <= Duration.zero) return;
    assert(!_fades.containsKey(index), 'one change at a time per tile');
    _fades[index] = _ImageFade(from?.clone(), fromChild: fromChild);
    _schedule();
  }

  /// Notes that a picture for [index] waits for the running fade to end.
  void holdBack(int index) => _heldBack.add(index);

  void clear() {
    for (final fade in _fades.values) {
      _end(fade);
    }
    _fades.clear();
    _heldBack.clear();
    final callback = _frameCallback;
    if (callback != null) SchedulerBinding.instance.cancelFrameCallbackWithId(callback);
    _frameCallback = null;
  }

  void _schedule() => _frameCallback ??= SchedulerBinding.instance.scheduleFrameCallback(_tick);

  void _tick(Duration now) {
    _frameCallback = null;
    var released = false;
    _fades.removeWhere((index, fade) {
      final elapsed = now - (fade._start ??= now);
      if (elapsed < duration) {
        fade.progress = elapsed.inMicroseconds / duration.inMicroseconds;
        return false;
      }
      _end(fade);
      released |= _heldBack.remove(index);
      return true;
    });
    if (_fades.isNotEmpty) _schedule();
    onTick();
    if (released) onReleased();
  }

  static void _end(_ImageFade fade) {
    fade.progress = 1;
    fade.from?.dispose();
  }
}

/// Block-matched A→B displacement fields for swap pairs, keyed
/// `(departingIndex, arrivingIndex)` — a record, so building the key per
/// paired op each frame allocates no string. Each is computed once per pair
/// on an isolate through [TileMorphEffect.flowImage] and then sampled by the
/// pair-morph shader. Tiny (24×24) textures.
///
/// Invariant: the cache owns every field it holds and disposes them in
/// [clear]. A compute still in flight at [clear] belongs to a dead
/// generation — its field is disposed on arrival and never stored, and the
/// owner is not called back.
final class _FlowFieldCache {
  _FlowFieldCache(this._onLanded);

  /// Called when a field lands — the owner relayouts, because op-build is
  /// where queued pairs retry: without it the pairs that lost the
  /// concurrency cap never reschedule once the pointer holds still
  /// mid-window.
  final void Function() _onLanded;

  final _fields = <(int, int), ui.Image>{};

  /// Where each pair's swap stood when its field was first painted.
  final _since = <(int, int), double>{};

  /// Part of a swap over which a field that has just landed takes hold.
  static const _easeIn = 0.25;

  final _pending = <(int, int)>{};
  int _generation = 0;

  /// In-flight computes — a swap burst queues instead of spawning a fresh
  /// isolate per pair at once; skipped pairs retry next frame.
  static const _maxInFlight = 6;

  ui.Image? operator []((int, int) key) => _fields[key];

  /// Whether another field may be computed now.
  bool get hasRoom => _pending.length < _maxInFlight;

  /// How much of the field of [key] applies with its swap at [t]: all of it
  /// when the field was there from the start, eased in when it landed later.
  double share((int, int) key, double t) {
    if (!_fields.containsKey(key)) return 0;
    final since = _since[key] ??= t < 0.02 ? -1 : t;
    return since < 0 ? 1 : ((t - since).abs() / _easeIn).clamp(0.0, 1.0);
  }

  /// Kicks off the field for a just-discovered swap pair — the pair morphs
  /// with it on later frames; until it lands the shader falls back to a
  /// two-texture blend. Cloned handles keep the sources alive across the
  /// async gap — the provider may evict its own copies before toByteData
  /// runs, which would throw and leave the pair on the blend fallback for
  /// the whole swap.
  void ensure((int, int) key, ui.Image from, ui.Image to, TileMorphEffect effect) {
    if (_fields.containsKey(key) || !hasRoom || !_pending.add(key)) {
      return;
    }
    final generation = _generation;
    final fromClone = from.clone();
    final toClone = to.clone();
    unawaited(
      effect
          .flowImage(fromClone, toClone)
          .then(
            (flow) {
              fromClone.dispose();
              toClone.dispose();
              if (generation != _generation) {
                flow?.dispose();
                return;
              }
              _pending.remove(key);
              if (flow != null) {
                _fields[key] = flow;
                _onLanded();
              }
            },
            onError: (Object e) {
              debugPrint('flow compute failed: $e');
              fromClone.dispose();
              toClone.dispose();
              if (generation == _generation) _pending.remove(key);
            },
          ),
    );
  }

  /// Disposes every field and orphans the computes in flight.
  void clear() {
    for (final field in _fields.values) {
      field.dispose();
    }
    _fields.clear();
    _since.clear();
    _pending.clear();
    _generation++;
  }
}

/// Tones of the photos in swap pairs, keyed by item index.
///
/// All photos a layout asks for are measured together after it, so a swap
/// that begins on a whole screen of tiles costs one small offscreen pass.
/// A photo keeps its tone while a sharper picture of it arrives.
final class _ToneCache {
  _ToneCache(this._onLanded);

  /// Called when tones land — the owner repaints.
  final void Function() _onLanded;

  final _tones = <int, TileTone>{};

  /// Asked for and not answered. A photo that cannot be measured stays here:
  /// it paints as it is, and is not tried again on every frame.
  final _asked = <int>{};
  final _queue = <int, ui.Image>{};
  int _generation = 0;

  TileTone? operator [](int index) => _tones[index];

  void want(int index, ui.Image image) {
    if (!_tones.containsKey(index) && _asked.add(index)) _queue[index] = image;
  }

  /// Measures what the layout asked for.
  void flush() {
    if (_queue.isEmpty) return;
    final indices = _queue.keys.toList(growable: false);
    final images = _queue.values.toList(growable: false);
    _queue.clear();
    final generation = _generation;
    unawaited(
      TileTone.measure(images).then((tones) {
        if (generation != _generation) return;
        for (var i = 0; i < indices.length; i++) {
          _tones[indices[i]] = tones[i];
        }
        _asked.removeAll(indices);
        _onLanded();
      }, onError: (Object e) => debugPrint('tone measuring failed: $e')),
    );
  }

  /// Forgets everything; measurements in flight are dropped on arrival.
  void clear() {
    _tones.clear();
    _asked.clear();
    _queue.clear();
    _generation++;
  }
}

final class _RenderMorphOverlay extends RenderBox with ContainerRenderObjectMixin<RenderBox, _OverlayChildData> {
  _RenderMorphOverlay({
    required PinchMorph morph,
    required PinchMorphStyle style,
    required this.devicePixelRatio,
    required Set<int> sectionStarts,
    required Color background,
    required Color missingTile,
    required double spacing,
    required ui.Image? Function(int index, int targetSize)? imageFor,
    required Listenable? imagesInvalidated,
    required this.onSlotsNeeded,
    required this.onVisibleItemsChanged,
    TileMorphEffect? tileEffect,
  }) : _morph = morph,
       _style = style,
       _sectionStarts = sectionStarts,
       _background = background,
       _missingTile = missingTile,
       _spacing = spacing,
       _imageFor = imageFor,
       _imagesInvalidated = imagesInvalidated,
       _tileEffect = tileEffect {
    _backgroundPaint.color = background;
    _missingTilePaint.color = missingTile;
    _fades.duration = style.imageFade;
  }

  PinchMorph _morph;
  PinchMorphStyle _style;

  /// Morph tuning — pills and the sticky-image cache read it.
  PinchMorphStyle get style => _style;
  set style(PinchMorphStyle value) {
    if (identical(_style, value)) return;
    _style = value;
    _fades.duration = value.imageFade;
    // pillExtent/pillGap feed performLayout — a style swap is a relayout,
    // not just a repaint.
    markNeedsLayout();
  }

  /// Read when a new picture arrives, so a change needs no layout.
  double devicePixelRatio;

  PinchMorph get morph => _morph;
  set morph(PinchMorph value) {
    if (identical(value, _morph)) return;
    if (attached) _morph.removeListener(markNeedsLayout);
    _morph = value;
    if (attached) _morph.addListener(markNeedsLayout);
    markNeedsLayout();
  }

  Set<int> _sectionStarts;
  Set<int> get sectionStarts => _sectionStarts;
  set sectionStarts(Set<int> value) {
    if (identical(value, _sectionStarts)) return;
    _sectionStarts = value;
    markNeedsLayout();
  }

  Color _background;
  Color get background => _background;
  set background(Color value) {
    if (value == _background) return;
    _background = value;
    _backgroundPaint.color = value;
    markNeedsPaint();
  }

  Color _missingTile;
  Color get missingTile => _missingTile;
  set missingTile(Color value) {
    if (value == _missingTile) return;
    _missingTile = value;
    _missingTilePaint.color = value;
    markNeedsPaint();
  }

  double _spacing;
  double get spacing => _spacing;
  set spacing(double value) {
    if (value == _spacing) return;
    _spacing = value;
    markNeedsLayout();
  }

  ui.Image? Function(int index, int targetSize)? _imageFor;
  ui.Image? Function(int index, int targetSize)? get imageFor => _imageFor;
  set imageFor(ui.Image? Function(int index, int targetSize)? value) {
    if (identical(value, _imageFor)) return;
    _imageFor = value;
    markNeedsLayout();
  }

  Listenable? _imagesInvalidated;
  Listenable? get imagesInvalidated => _imagesInvalidated;
  set imagesInvalidated(Listenable? value) {
    if (identical(value, _imagesInvalidated)) return;
    if (attached) _imagesInvalidated?.removeListener(markNeedsLayout);
    _imagesInvalidated = value;
    if (attached) _imagesInvalidated?.addListener(markNeedsLayout);
    markNeedsLayout();
  }

  /// Pixel transform for image-painted tiles — `null` keeps the plain
  /// cover-fit draw. Repaint-only: geometry never depends on the effect.
  TileMorphEffect? _tileEffect;
  TileMorphEffect? get tileEffect => _tileEffect;
  set tileEffect(TileMorphEffect? value) {
    if (identical(value, _tileEffect)) return;
    _tileEffect = value;
    markNeedsPaint();
  }

  _OverlaySlotsNeeded? onSlotsNeeded;

  /// Called when the emitted frame's painted index set changes — the
  /// report an image cache uses to prioritize its decode queue.
  void Function(Set<int> indices)? onVisibleItemsChanged;

  final _ops = <_OverlayPaintOp>[];
  final _missingTiles = <int>{};
  final _missingPills = <(int, int)>{};
  final _requestedTiles = <int>{};
  final _requestedPills = <(int, int)>{};

  /// Consecutive layouts an index emitted without a decoded image or a
  /// mounted child. Below [_mountStreak] a miss paints the placeholder
  /// tint and requests no child — a decode that lands before the streak
  /// matures never pays a widget mount. The streak doubles as the
  /// miss's retry budget: while any miss sits below [_missRetryLayouts]
  /// the overlay keeps scheduling one follow-up layout per frame (see
  /// [_settleMissStreaks]).
  final _missStreaks = <int, int>{};

  /// Layouts an unpainted slot waits before the widget layer mounts a
  /// child for it.
  static const _mountStreak = 3;

  /// Follow-up layouts a still-unpainted slot gets before the overlay
  /// stops re-laying out on its own. A decode lands through
  /// [_imagesInvalidated], but background thumbnail warming fills the
  /// tile cache silently — a held pinch that stops feeding pointer
  /// deltas would strand those slots on the placeholder tint until the
  /// fingers moved. ~45 frames ≈ ¾s covers decode plus short warming
  /// gaps; a permanently absent tile doesn't burn a layout per frame.
  static const _missRetryLayouts = 45;

  /// Last decoded image painted per index, ~[style.stickyImageBytes] retained.
  final _sticky = _StickyImageCache();

  /// Tiles changing to a better picture right now.
  late final _fades = _ImageFades(onTick: markNeedsPaint, onReleased: markNeedsLayout);

  /// Tiles the last layout painted through their mounted widget.
  var _shownByChild = <int>{};
  var _scratchByChild = <int>{};

  /// Flow fields of the current swap pairs.
  late final _flows = _FlowFieldCache(markNeedsLayout);

  /// Below this width a tile gets no field. Zooming out, the tiles shrink:
  /// movement inside them cannot be seen, and the swap starts on a screen of
  /// pairs with no time to compute a field for each.
  static const _minFlowExtent = 56.0;

  /// The same for a zoom in, where the tiles grow under the swap and its pairs
  /// are known from the start of the pinch: fields computed from this width on
  /// are there when the photos begin to change, about 38 wide from 16 columns
  /// to 5 on a phone.
  static const _minFlowExtentGrowing = 28.0;

  /// Swap pairs of this layout that have no field yet, with how far their slot
  /// is from the pinched one. Only a few are computed at a time, and the ones
  /// near the fingers come first.
  final _wantedFlows = <({int distance, (int, int) key, ui.Image from, ui.Image to})>[];

  /// Tones of the photos in the current swap pairs, for effects that use them.
  late final _tones = _ToneCache(markNeedsPaint);

  /// The visible-index set last reported through [onVisibleItemsChanged] —
  /// deduped so the callback only fires when the painted set changes.
  Set<int>? _reportedVisible;

  // Per-layout scratch collections, reused fields cleared by the step that
  // fills them — layout runs once per pinch frame, and fresh maps/sets a
  // frame are pure GC churn at 120 Hz.
  final _scratchTiles = <int, RenderBox>{};
  final _scratchPills = <(int, int), RenderBox>{};
  final _scratchSeen = <(int, int), (int, ui.Image)>{};
  final _scratchPaired = <(int, int)>{};
  final _scratchUsed = <RenderBox>{};
  final _scratchTinted = <(int, int)>{};
  final _scratchUnpainted = <int>{};
  final _scratchLargest = <int, int>{};
  final _scratchSortedPills = <MorphPill>[];

  final _backgroundPaint = Paint();
  final _missingTilePaint = Paint();
  final _imagePaint = Paint();
  RenderBox? _headerChild;
  double _clipTop = 0;
  double _clipBottom = 0;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _morph.addListener(markNeedsLayout);
    _imagesInvalidated?.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _morph.removeListener(markNeedsLayout);
    _imagesInvalidated?.removeListener(markNeedsLayout);
    _sticky.retireAll();
    _fades.clear();
    _dropImageOps();
    _flows.clear();
    _tones.clear();
    // Scratch maps hold child boxes between layouts — release them.
    _scratchTiles.clear();
    _scratchPills.clear();
    _scratchUsed.clear();
    super.detach();
  }

  @override
  void dispose() {
    _sticky.retireAll();
    _fades.clear();
    _dropImageOps();
    _flows.clear();
    _tones.clear();
    super.dispose();
  }

  /// Clears the frame's paint ops and disposes the sticky handles retired
  /// during the previous layout. Ops own no handles: every image they
  /// reference is a sticky handle (or a retired one, kept alive until now).
  void _dropImageOps() {
    _ops.clear();
    _scratchSeen.clear();
    _sticky.disposeRetired();
  }

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! _OverlayChildData) {
      child.parentData = _OverlayChildData();
    }
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    _dropImageOps();
    _missingTiles.clear();
    _missingPills.clear();
    _headerChild = null;
    if (_morph.stops.isEmpty || _morph.itemCount == 0) return;

    if (_sticky.resetForEpoch(_morph.itemEpoch)) {
      _missStreaks.clear();
      _shownByChild.clear();
      _fades.clear();
      _tones.clear();
    }

    final frame = _morph.frame(_sectionStarts.contains);
    _reportVisibleItems();
    _clipTop = frame.clipTop;
    _clipBottom = frame.clipBottom;
    final scrollBy = Offset(0, -frame.clipTop);

    final header = _indexChildren();
    _buildTileOps(frame.tiles, scrollBy);
    _computeWantedFlows();
    _tones.flush();
    _settleMissStreaks();
    _layoutPills(frame, scrollBy);
    _layoutHeader(header, frame.headerTop);
    _layoutUnusedChildren();
    _requestMissingSlots();
  }

  /// Reports the frame's painted index set when it changed. Deferred to
  /// after the frame, like [onSlotsNeeded]: this runs inside
  /// [performLayout], where a host's setState (or any markNeedsBuild) would
  /// throw. The snapshot is the set this frame painted.
  void _reportVisibleItems() {
    final visible = _morph.visibleIndices;
    if (setEquals(visible, _reportedVisible)) return;
    final snapshot = Set<int>.unmodifiable(visible);
    _reportedVisible = snapshot;
    final report = onVisibleItemsChanged;
    if (report != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (attached) report(snapshot);
      });
    }
  }

  /// Indexes mounted tile and pill children by slot into [_scratchTiles] /
  /// [_scratchPills], and returns the header child.
  RenderBox? _indexChildren() {
    _scratchTiles.clear();
    _scratchPills.clear();
    RenderBox? header;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as _OverlayChildData;
      if (data.isHeader) {
        header = child;
      } else if (data.pillLayer >= 0) {
        _scratchPills[(data.pillLayer, data.pillIndex)] = child;
      } else {
        _scratchTiles[data.tileIndex] = child;
      }
    }
    return header;
  }

  /// One paint op per tile, in frame order — that is the paint order (back
  /// to front): the decoded image when there is one (live or sticky), else
  /// the mounted child, else the placeholder tint.
  void _buildTileOps(List<MorphTile> tiles, Offset scrollBy) {
    _scratchSeen.clear();
    _scratchPaired.clear();
    _scratchUsed.clear();
    _scratchTinted.clear();
    _scratchUnpainted.clear();
    _scratchByChild.clear();
    _scratchLargest.clear();
    if (_imageFor != null) {
      for (final tile in tiles) {
        final known = _scratchLargest[tile.index];
        if (known == null || known < tile.targetSize) _scratchLargest[tile.index] = tile.targetSize;
      }
    }
    final mountStreak = _imageFor == null ? 1 : _mountStreak;
    for (final tile in tiles) {
      // Degenerate geometry would reach the canvas as NaN — an engine-side
      // abort rather than a catchable Dart error.
      if (!tile.rect.isFinite) continue;
      final debugColor = _debugColorFor(tile);
      final provided = _imageFor?.call(tile.index, tile.targetSize);
      // Ops hold the overlay's OWN sticky handle, never the provider's: a
      // later `imageFor` call can evict the provider's copy mid-pass (a
      // provider stream may complete synchronously and run a cache
      // eviction). When the provider lapses, the last image it gave this
      // index repaints rather than dropping to a placeholder.
      final image = provided != null ? _bestImage(tile, provided) : _sticky[tile.index];
      if (image != null) {
        _addImageOp(tile, image, debugColor, scrollBy);
        continue;
      }
      final child = _scratchTiles[tile.index];
      if (child == null) {
        _addPlaceholderOp(tile, debugColor, mountStreak);
      } else {
        _addChildOp(tile, child, debugColor, scrollBy);
      }
    }
    final shown = _shownByChild;
    _shownByChild = _scratchByChild;
    _scratchByChild = shown;
  }

  /// The picture [tile] shows now that the provider answered [provided]: the
  /// new one, or the one already on screen when the new one would be a step
  /// down. Starts the fade when the change would be visible.
  ///
  /// Only pixels the tile can show count as better, so an answer sized for
  /// a smaller tile still replaces a larger one it needs no more — at once,
  /// because both look the same there. One change runs at a time: a picture
  /// that lands during a fade is taken when the fade ends.
  ///
  /// One item can fill two slots of a frame at two sizes, and the provider
  /// then answers twice. Both slots share the picture the larger one needs;
  /// judged by their own sizes they would trade it back and forth.
  ui.Image _bestImage(MorphTile tile, ui.Image provided) {
    final index = tile.index;
    final needed = (_scratchLargest[index] ?? tile.targetSize) * devicePixelRatio;
    final shown = _sticky[index];
    var next = provided;
    if (shown == null) {
      // A live streak means the last frame painted the tint here. A tile
      // that showed neither the tint nor its widget is new to the overlay
      // and has nothing to fade from.
      final fromChild = _shownByChild.contains(index);
      if (_fades[index] == null && (fromChild || _missStreaks.containsKey(index))) {
        _fades.start(index, fromChild: fromChild);
      }
    } else if (!shown.isCloneOf(provided)) {
      final shownSide = math.min(shown.width, shown.height);
      final nextSide = math.min(provided.width, provided.height);
      if (nextSide < shownSide && nextSide < needed) {
        next = shown;
      } else if (_fades[index] != null) {
        _fades.holdBack(index);
        next = shown;
      } else if (shownSide < needed) {
        _fades.start(index, from: shown);
      }
    }
    return _sticky.remember(index, next, budget: style.stickyImageBytes, visible: _morph.visibleIndices);
  }

  /// The debug heatmap tint for [tile], or null. Tints only while the zoom
  /// is in flight — level sits between stops while pinching and through the
  /// settle; on the landed frame it equals settleStop and the heatmap goes
  /// away with the morph. One tint per slot — its first VISIBLE op: an
  /// invisible keyed carrier paints nothing, and a second op's own ring
  /// would mark the cell twice, spreading the heatmap to every slot a swap
  /// passes through rather than the band that actually morphs.
  Color? _debugColorFor(MorphTile tile) =>
      _morph.debugPaint &&
          _morph.level != _morph.settleStop &&
          tile.opacity > 0.01 &&
          _scratchTinted.add((tile.columnOffset, tile.rowOffset))
      ? _debugRingColor(tile)
      : null;

  /// Adds a decoded-image op, pairing it with the image op already emitted
  /// at its slot when it completes a swap.
  ///
  /// The emitter stacks swap pairs at one slot: the departing photo first
  /// (under layer), the arriving photo last (over layer) — so the second
  /// image op at a slot is the arriving one, and its emitted opacity IS the
  /// swap ramp in both pinch directions (zoom-out crossfade rises 0→1;
  /// zoom-in runs the same ramp as progress unwinds 1→0). The pair paints
  /// through [TileMorphEffect.paintPair]; [_scratchPaired] guards the
  /// boundary band, which can stack a keyed carrier third at a slot.
  /// Co-rect pairs are strangers by construction (same-photo slots take the
  /// stable arm), so the bend melts one photo into a different one — a
  /// stylistic choice, not a physically-real remap. Pairing keys on the slot
  /// offset, not the rect: under the rigid band both name the same pair, but
  /// the slot key survives any per-layer position change.
  void _addImageOp(MorphTile tile, ui.Image image, Color? debugColor, Offset scrollBy) {
    final slot = (tile.columnOffset, tile.rowOffset);
    final departing = _scratchSeen[slot];
    final effect = _tileEffect;
    final swaps = effect != null && _morph.level != _morph.startStop && departing != null && departing.$1 != tile.index;
    if (swaps) _wantFlow(tile, departing, image, effect);
    if (swaps &&
        // Below the opacity gate the arriving op is a keyed carrier — a ~0
        // morph would still draw the departing photo opaque through the
        // shader, resurrecting a tile the emitter meant invisible.
        tile.opacity > 0.01 &&
        _scratchPaired.add(slot)) {
      final swapKey = (departing.$1, tile.index);
      if (effect is TonedTileMorphEffect) {
        _tones
          ..want(departing.$1, departing.$2)
          ..want(tile.index, image);
      }
      _ops.add(_OverlayPaintOp.image(tile, image, debugColor, morphFrom: departing.$2, swapKey: swapKey));
      return;
    }
    if (departing == null) _scratchSeen[slot] = (tile.index, image);
    final fade = _fades[tile.index];
    final under = fade != null && fade.fromChild ? _scratchTiles[tile.index] : null;
    if (under != null) _layoutTileChild(tile, under, scrollBy);
    _ops.add(_OverlayPaintOp.image(tile, image, debugColor, fade: fade, child: under));
  }

  /// Notes that the pair [departing] and [tile] needs a field. Zooming in, the
  /// emitter keeps the arriving photo at its slot, unseen, from the start of
  /// the pinch, so its field is asked for before the photos begin to change.
  void _wantFlow(MorphTile tile, (int, ui.Image) departing, ui.Image image, TileMorphEffect effect) {
    final growing = _morph.level < _morph.startStop;
    // Zooming in, only the slots of the next screen change their photo.
    if (growing ? !tile.onNextScreen : tile.opacity <= 0.01) return;
    final smallest = growing ? _minFlowExtentGrowing : _minFlowExtent;
    if (effect is TonedTileMorphEffect && tile.rect.width < smallest) return;
    final key = (departing.$1, tile.index);
    if (_flows[key] != null) return;
    final (dx, dy) = (tile.columnOffset, tile.rowOffset);
    _wantedFlows.add((distance: dx * dx + dy * dy, key: key, from: departing.$2, to: image));
  }

  /// Computes the fields the layout asked for, the nearest to the fingers
  /// first. The rest is asked for again when these land.
  void _computeWantedFlows() {
    final effect = _tileEffect;
    if (effect != null && _wantedFlows.isNotEmpty && _flows.hasRoom) {
      _wantedFlows.sort((a, b) => a.distance.compareTo(b.distance));
      for (final want in _wantedFlows) {
        if (!_flows.hasRoom) break;
        _flows.ensure(want.key, want.from, want.to, effect);
      }
    }
    _wantedFlows.clear();
  }

  /// Adds the placeholder tint for a slot with no decoded image and no
  /// mounted child, so it reads as a loading tile rather than a backdrop
  /// hole, and counts the miss toward mounting a child.
  void _addPlaceholderOp(MorphTile tile, Color? debugColor, int mountStreak) {
    _scratchUnpainted.add(tile.index);
    // With a decoded-image path a miss is usually a decode racing the
    // pointer — mounting a widget for it costs a whole frame while the tint
    // costs a rect, so only a persistent miss asks for a child. Without
    // imageFor the mounted child IS the paint path — mount on the first miss.
    if ((_missStreaks[tile.index] = (_missStreaks[tile.index] ?? 0) + 1) >= mountStreak) {
      _missingTiles.add(tile.index);
    }
    _ops.add(_OverlayPaintOp.placeholder(tile, debugColor));
  }

  void _addChildOp(MorphTile tile, RenderBox child, Color? debugColor, Offset scrollBy) {
    _layoutTileChild(tile, child, scrollBy);
    _ops.add(_OverlayPaintOp.tileChild(tile, child, debugColor));
    _scratchByChild.add(tile.index);
  }

  void _layoutTileChild(MorphTile tile, RenderBox child, Offset scrollBy) {
    child.layout(BoxConstraints.tight(tile.rect.size), parentUsesSize: true);
    (child.parentData! as _OverlayChildData).offset = tile.rect.topLeft + scrollBy;
    _scratchUsed.add(child);
  }

  /// Drops the streaks of slots that painted this frame and schedules a
  /// retry layout while any miss still has budget.
  void _settleMissStreaks() {
    final unpainted = _scratchUnpainted;
    // A streak lives only while its slot stays unpainted — an index that
    // painted (image or child) or left the window starts fresh next time.
    _missStreaks.removeWhere((index, _) => !unpainted.contains(index));

    // Content can arrive without notifying [_imagesInvalidated] (a
    // background warm writes the tile cache directly), so a held pinch that
    // stops producing pointer deltas would otherwise strand these slots on
    // the placeholder tint. Bounded per miss by its streak.
    if (unpainted.any((index) => (_missStreaks[index] ?? 0) <= _missRetryLayouts)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (attached) markNeedsLayout();
      });
    }
  }

  /// Section pills share the tiles' clip and scroll offset, spaced by the
  /// same rule the rest-state pill layer uses.
  void _layoutPills(MorphFrame frame, Offset scrollBy) {
    final sorted = _scratchSortedPills
      ..clear()
      ..addAll(frame.pills)
      ..sort((a, b) => a.top.compareTo(b.top));
    final lastTop = [double.negativeInfinity, double.negativeInfinity];
    for (final pill in sorted) {
      final top = pill.top + style.pillGap;
      if (top < frame.clipTop ||
          top + style.pillExtent > frame.clipBottom ||
          top - lastTop[pill.layer] < style.pillExtent + style.pillGap) {
        continue;
      }
      lastTop[pill.layer] = top;
      final slot = (pill.layer, pill.index);
      final child = _scratchPills[slot];
      if (child == null) {
        _missingPills.add(slot);
        continue;
      }
      // Height pinned to style.pillExtent — the dedup/clip math above is
      // computed in the same units, so a custom pill taller than the
      // extent would overlap the band below it.
      child.layout(
        // Width unbounded like the rest layer's `Positioned(left:, top:)`,
        // so the pill hugs its label in both layers.
        BoxConstraints(minHeight: style.pillExtent, maxHeight: style.pillExtent),
        parentUsesSize: true,
      );
      final at = Offset(_spacing + _pillInset, top);
      (child.parentData! as _OverlayChildData).offset = at + scrollBy;
      // Paint places child ops at their rect — in frame coordinates, like
      // a tile's — not at the parent-data offset.
      _ops.add(_OverlayPaintOp.pill(child, at & child.size, pill.opacity));
      _scratchUsed.add(child);
    }
  }

  /// The header floats above the clip, riding the frame's headerTop.
  void _layoutHeader(RenderBox? header, double headerTop) {
    if (header == null) return;
    header.layout(BoxConstraints.tightFor(width: size.width), parentUsesSize: true);
    (header.parentData! as _OverlayChildData).offset = Offset(0, headerTop);
    _headerChild = header;
  }

  /// Children not in this frame still need a layout pass — a freshly
  /// inserted child that stays dirty trips the semantics flush.
  void _layoutUnusedChildren() {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (!_scratchUsed.contains(child) && !identical(child, _headerChild)) {
        child.layout(BoxConstraints.tight(Size.zero), parentUsesSize: true);
      }
    }
  }

  /// Slots without children: ask for them once per new slot set — the
  /// widget mounts them and the next layout picks them up.
  void _requestMissingSlots() {
    final needTiles = _missingTiles.isNotEmpty && !setEquals(_missingTiles, _requestedTiles);
    final needPills = _missingPills.isNotEmpty && !setEquals(_missingPills, _requestedPills);
    if ((needTiles || needPills) && onSlotsNeeded != null) {
      _requestedTiles
        ..clear()
        ..addAll(_missingTiles);
      _requestedPills
        ..clear()
        ..addAll(_missingPills);
      final tileSet = Set.of(_missingTiles);
      final pillSet = Set.of(_missingPills);
      WidgetsBinding.instance.addPostFrameCallback((_) => onSlotsNeeded?.call(tileSet, pillSet));
    }
  }

  /// This render pushes layers (clip + per-tile opacity), so ancestors must
  /// treat its subtree as composited.
  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    // Fully opaque backdrop — the resting grid is covered while the morph
    // owns the frame. Drawn before any layer push so it lands in the first
    // recording segment.
    context.canvas.drawRect(offset & size, _backgroundPaint);

    // Tiles and pills under the header band's clip. The clip goes through
    // pushClipRect's layer path — composited children are clipped too, and
    // a canvas-level save/restore would not survive the painter's own
    // layer pushes (they finalize the recording).
    context.pushClipRect(
      needsCompositing,
      offset,
      Rect.fromLTWH(0, _clipTop, size.width, math.max(0.0, _clipBottom - _clipTop)),
      (ctx, off) {
        for (final op in _ops) {
          // Zero-opacity ops stay in the frame for identity — keyed
          // children, swap pairing, warm-up — but paint nothing: their
          // alpha rounds to 0. Up to ~40% of a zoom-in frame's tiles are
          // such carriers; skipping them drops those draw calls (and
          // their opacity layers on the widget path) entirely. The debug
          // tint only marks ops above 0.01 opacity, so nothing is lost.
          if (op.opacity * 255 < 0.5) continue;
          final dst = op.rect.translate(off.dx, off.dy - _clipTop);
          final image = op.image;
          if (image != null) {
            if (dst.isFinite && !dst.isEmpty) {
              final fade = op.fade;
              final under = op.child;
              if (fade != null && under != null && fade.progress < 1) {
                _paintOpChild(ctx, under, dst.topLeft, _alphaUnder(op));
              }
              _paintTileImage(ctx.canvas, image, dst, op);
            }
          } else {
            final child = op.child;
            if (child == null) {
              // Requested child hasn't mounted yet — placeholder tint.
              if (dst.isFinite && !dst.isEmpty) {
                ctx.canvas.drawRect(dst, _missingTilePaint..color = _missingTile.withValues(alpha: op.opacity));
              }
            } else {
              _paintOpChild(ctx, child, dst.topLeft, op.opacity);
            }
          }
          // Debug heatmap — a translucent tint over the real tile: the focal
          // cell is the hot centre, rings cool outward, and off-next-screen
          // slots get a faint dark veil over the photo they keep.
          final debugColor = op.debugColor;
          if (debugColor != null && dst.isFinite && !dst.isEmpty) {
            ctx.canvas.drawRect(
              dst,
              Paint()..color = debugColor.withValues(alpha: debugColor.a * op.opacity.clamp(0.0, 1.0)),
            );
          }
        }
      },
    );

    final header = _headerChild;
    if (header != null) {
      context.paintChild(header, offset + (header.parentData! as _OverlayChildData).offset);
    }
  }

  /// Paints a mounted [child] at [at]. The position comes from the op's own
  /// rect, not the child's parentData — the helical remap can emit one index
  /// at two slots (departing at one, arriving at another), so the same child
  /// paints at each rect with each op's own opacity.
  void _paintOpChild(PaintingContext context, RenderBox child, Offset at, double opacity) {
    // A child detached mid-frame (slot churn) must not be painted —
    // paintChild on a detached render is undefined behaviour.
    if (!child.attached || !at.isFinite) return;
    if (opacity < 0.999) {
      context.pushOpacity(at, (opacity * 255).round(), (c, o) => c.paintChild(child, o));
    } else {
      context.paintChild(child, at);
    }
  }

  /// The new picture's own alpha during [op]'s change.
  static double _alphaOver(_OverlayPaintOp op) => op.opacity.clamp(0.0, 1.0) * (op.fade?.progress ?? 1);

  /// The alpha of what [op]'s new picture is drawn over: it leaves the old
  /// content exactly the rest of the tile's opacity, so a tile that is
  /// itself fading in does not get denser during the change.
  static double _alphaUnder(_OverlayPaintOp op) {
    final over = _alphaOver(op);
    return over < 1 ? (op.opacity.clamp(0.0, 1.0) - over) / (1 - over) : 0;
  }

  /// Debug-paint tint for [tile]'s slot — a translucent heatmap radiating
  /// from the focal cell: hot red centre cooling through orange, yellow,
  /// green and blue per ring outward, and a dark veil on slots whose
  /// destination lands off the next screen (see [PinchMorph.debugPaint]).
  Color _debugRingColor(MorphTile tile) {
    if (!tile.onNextScreen) return const Color(0x99000000);
    const heat = [
      Color(0xCCFF1744), // focal — hot red
      Color(0xCCFF9100), // ring 1 — orange
      Color(0xCCFFEA00), // ring 2 — yellow
      Color(0xCC00E676), // ring 3 — green
      Color(0xCC00E5FF), // ring 4 — cyan
      Color(0xCC2979FF), // ring 5 — blue
      Color(0xCCD500F9), // ring 6+ — purple
    ];
    final ring = math.max(tile.columnOffset.abs(), tile.rowOffset.abs());
    return heat[math.min(ring, heat.length - 1)];
  }

  /// Center-crops [image] into [dst] — the same cover fit the tiles use.
  /// With [tileEffect] the tile goes through the shader: swap pairs
  /// (op.morphFrom set) morph morphFrom→[image] along the block-matched field,
  /// lone tiles get the focal warp + dissolve. Fallback without the effect
  /// is a plain cover-fit draw. A tile in the middle of a picture change
  /// (op.fade) draws the old picture under the new one; a swap pair does
  /// not, it is a blend already. The pair-carrying op is the second image
  /// op at its rect — always the arriving photo — so the morph runs
  /// departing→arriving in both pinch directions.
  void _paintTileImage(Canvas canvas, ui.Image image, Rect dst, _OverlayPaintOp op) {
    final effect = _morph.level != _morph.startStop ? _tileEffect : null;
    final fade = op.fade;
    final fading = fade != null && fade.progress < 1;
    final from = fading ? fade.from : null;
    final over = _alphaOver(op);
    if (fading && from == null && op.child == null) {
      canvas.drawRect(dst, _missingTilePaint..color = _missingTile.withValues(alpha: _alphaUnder(op)));
    }
    if (effect != null) {
      // Interval progress (0..1 within the current stop crossing) and the
      // pinch focal in tile-local UV — the effect clamps focal to 0..1, so
      // pass the raw ratio.
      final pinch = _morph.focalPoint;
      final focal = Offset((pinch.dx - dst.left) / dst.width, (pinch.dy - dst.top) / dst.height);
      final morphFrom = op.morphFrom;
      if (morphFrom != null && effect is TonedTileMorphEffect) {
        final (departing, arriving) = op.swapKey!;
        effect.paintTonedPair(
          canvas,
          from: morphFrom,
          to: image,
          fromTone: _tones[departing],
          toTone: _tones[arriving],
          flow: _flows[op.swapKey!],
          flowShare: _flows.share(op.swapKey!, op.opacity),
          rect: dst,
          t: op.opacity.clamp(0.0, 1.0),
        );
        return;
      }
      if (morphFrom != null) {
        effect.paintPair(
          canvas,
          from: morphFrom,
          to: image,
          flow: _flows[op.swapKey!],
          rect: dst,
          t: op.opacity.clamp(0.0, 1.0),
          progress: _morph.interval.$2,
          focal: focal,
        );
        return;
      }
      // Lone-tile shader use is confined to the destination rectangle and
      // to content that may deform: zoom-in keeps its established look —
      // every unpaired in-rectangle op warps (departing photos inside the
      // morph region bend with it). Zoom-out adds the ARRIVING side: an
      // unpaired arriving photo materialises through the shader instead
      // of an alpha ramp — the effect consumes opacity as a per-pixel
      // dissolve threshold, so it reads as a morph, not a fade. Departing
      // coverage and off-rectangle ops stay on the plain draw: a warp
      // deforms rigid coverage, and off-window arrivals are new
      // territory that slides in undeformed.
      if (op.onNextScreen && (_morph.level < _morph.startStop || op.arriving)) {
        final progress = _morph.interval.$2;
        // The effect reads opacity as a dissolve threshold, so the old
        // picture keeps the full value and the new one dissolves over it.
        if (from != null) {
          effect.paint(canvas, image: from, rect: dst, progress: progress, focal: focal, opacity: op.opacity);
        }
        effect.paint(canvas, image: image, rect: dst, progress: progress, focal: focal, opacity: over);
        return;
      }
    }
    if (from != null) _drawCover(canvas, from, dst, _alphaUnder(op));
    // The first frame of a change shows the old picture alone.
    if (over * 255 >= 0.5) _drawCover(canvas, image, dst, over);
  }

  void _drawCover(Canvas canvas, ui.Image image, Rect dst, double opacity) {
    final srcSize = Size(image.width.toDouble(), image.height.toDouble());
    final fitted = applyBoxFit(BoxFit.cover, srcSize, dst.size);
    final src = Alignment.center.inscribe(fitted.source, Offset.zero & srcSize);
    _imagePaint
      ..color = Colors.white.withValues(alpha: opacity)
      ..filterQuality = FilterQuality.low
      ..imageFilter = null;
    canvas.drawImageRect(image, src, dst, _imagePaint);
  }
}
