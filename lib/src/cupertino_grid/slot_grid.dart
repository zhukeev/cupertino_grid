part of '../cupertino_grid.dart';

/// One change of the list while it animates: items that leave, items that
/// arrive, and the tiles around them that glide to their new places. All of it
/// runs on one controller, so a batch of any size ends in one frame.
final class _GridChange {
  _GridChange(TickerProvider vsync, Duration duration)
    : controller = AnimationController(vsync: vsync, duration: duration);

  final AnimationController controller;

  /// 1 → 0. Done before the tiles around have closed the gap, so that a tile
  /// never shrinks on top of one that has arrived.
  late final Animation<double> leaving = controller.drive(
    Tween<double>(begin: 1, end: 0).chain(CurveTween(curve: const Interval(0, 0.7, curve: Curves.easeOut))),
  );

  /// 0 → 1, once the tiles around have begun to make room.
  late final Animation<double> arriving = controller.drive(
    CurveTween(curve: const Interval(0.3, 1, curve: Curves.easeOut)),
  );

  late final Animation<double> gliding = controller.drive(CurveTween(curve: Curves.fastOutSlowIn));
}

/// A removed item that still animates out at the place it had. It takes no slot:
/// the tiles after it glide over that place meanwhile.
final class _Ghost {
  _Ghost({
    required this.key,
    required this.before,
    required this.slot,
    required this.shift,
    required this.change,
    required this.animation,
    this.builder,
  });

  /// The key of the item. Its tile keeps the element it had, and with it the
  /// picture it shows.
  final Object? key;

  /// The live slot this ghost is painted in front of. Shifted as later
  /// structural changes move the live slots around it.
  int before;

  /// The slot it had, which says where it is.
  final int slot;

  /// How far it is from there, along the cross axis and the scroll axis: the
  /// scroll offset was corrected since, or the tile was gliding itself when it
  /// was removed.
  Offset shift;

  final _GridChange change;

  /// 1 → 0, or from less for a tile that had not arrived yet.
  final Animation<double> animation;

  /// Draws it in place of the tile it had.
  final Widget Function(BuildContext context, Animation<double> animation)? builder;
}

/// What the committed grid animates on top of its slot list: outgoing ghosts,
/// incoming items and the tiles that glide to a new place.
///
/// Replaces `SliverAnimatedGrid`'s bookkeeping, which runs one
/// `AnimationController` per inserted or removed item and re-sorts its
/// active-item lists on every call — so a single page append of N items cost
/// N controllers and O(N² log N) sorting, even with zero durations. Here the
/// live slot count is not tracked at all: it is derived (`itemCount + phase`)
/// because every slot's content already resolves through the stop's
/// slot↔item mapping. Only animations are state, and each sync drives its
/// animated items from ONE controller.
final class _SlotGridModel extends ChangeNotifier {
  _SlotGridModel(this._vsync);

  final TickerProvider _vsync;

  /// Ordered by [_Ghost.before]; ghosts sharing a position keep insertion
  /// order.
  final _ghosts = <_Ghost>[];

  /// Fade/scale-in animations of freshly inserted items, by item key.
  final _incoming = <Object?, (_GridChange, Animation<double>)>{};

  /// How far the tiles that changed their place started from it, by item key.
  /// Of the last change only: it begins where the one before had got to.
  var _glides = const <Object?, Offset>{};
  _GridChange? _glideChange;

  final _running = <_GridChange>{};

  /// The layout the running changes were measured in.
  MorphGridStop? _measuredIn;

  /// Whether a [_SlotGrid] is mounted on this model — the diff only issues
  /// structural changes once the grid exists (the first build lays out the
  /// initial list as-is).
  bool attached = false;

  List<_Ghost> get ghosts => _ghosts;

  Map<Object?, Offset> get glides => _glides;

  /// 0 → 1 while the tiles of [glides] are on their way.
  Animation<double> get gliding => _glideChange?.gliding ?? kAlwaysCompleteAnimation;

  /// The animation an item's tile runs: its insert fade while one is in
  /// flight, otherwise complete.
  Animation<double> incomingFor(Object? key) => _incoming[key]?.$2 ?? kAlwaysCompleteAnimation;

  /// Where the tile of [key] is painted now, from the place it has.
  Offset glideOf(Object? key) => (_glides[key] ?? Offset.zero) * (1 - gliding.value);

  /// [count] live slots were inserted at [slot]: ghosts in front of a
  /// later slot move with it; a ghost in front of [slot] stays in front of
  /// the inserted ones (the `List.insert` semantics the diff assumes).
  void shiftForInsert(int slot, [int count = 1]) {
    for (final ghost in _ghosts) {
      if (ghost.before > slot) ghost.before += count;
    }
  }

  /// The live slot [slot] was removed.
  void shiftForRemove(int slot) {
    for (final ghost in _ghosts) {
      if (ghost.before > slot) ghost.before -= 1;
    }
  }

  /// A change that is measured in [stop]. Nothing moves before [run].
  _GridChange begin(Duration duration, MorphGridStop stop) {
    settleUnlessMeasuredIn(stop);
    _measuredIn = stop;
    final change = _GridChange(_vsync, duration);
    _running.add(change);
    return change;
  }

  void addGhost(_Ghost ghost) {
    var at = _ghosts.length;
    while (at > 0 && _ghosts[at - 1].before > ghost.before) {
      at--;
    }
    _ghosts.insert(at, ghost);
  }

  /// The scroll offset was corrected by [delta]: what is on its way out stays
  /// where it is on the screen.
  void followScroll(double delta) {
    for (final ghost in _ghosts) {
      ghost.shift += Offset(0, delta);
    }
  }

  /// The item [key] arrives with [change]. One that was still on its way out
  /// turns around where it is.
  void addIncoming(Object? key, _GridChange change) {
    final ghost = _ghosts.where((ghost) => ghost.key == key).firstOrNull;
    final from = ghost?.animation.value ?? 0;
    _ghosts.remove(ghost);
    _incoming[key] = (change, change.arriving.drive(Tween<double>(begin: from, end: 1)));
  }

  /// Ends the way out of items that are in the list again.
  void dropGhostsOf(Map<Object?, int> live) => _ghosts.removeWhere((ghost) => live.containsKey(ghost.key));

  /// Starts [change], with the tiles of [glides] that far from their places.
  void run(_GridChange change, Map<Object?, Offset> glides) {
    _glides = glides;
    _glideChange = change;
    change.controller.forward().then((_) {
      if (!_running.remove(change)) return;
      _forget(change);
      change.controller.dispose();
      notifyListeners();
    });
  }

  void _forget(_GridChange change) {
    _ghosts.removeWhere((ghost) => identical(ghost.change, change));
    _incoming.removeWhere((_, incoming) => identical(incoming.$1, change));
    if (!identical(_glideChange, change)) return;
    _glides = const {};
    _glideChange = null;
  }

  /// Ends every change at once when the grid is laid out in another way than
  /// they were measured in: the density, the width or the holes at the head are
  /// different, and the places they know mean nothing there.
  void settleUnlessMeasuredIn(MorphGridStop stop) {
    final measured = _measuredIn;
    if (_running.isEmpty || measured == null) return;
    if (measured.columns == stop.columns &&
        measured.phase == stop.phase &&
        measured.tileWidth == stop.tileWidth &&
        measured.tileHeight == stop.tileHeight) {
      return;
    }
    settle();
  }

  /// Ends every change at once. The grid has to be built again after it.
  void settle() {
    for (final change in _running) {
      change.controller.dispose();
    }
    _running.clear();
    _ghosts.clear();
    _incoming.clear();
    _glides = const {};
    _glideChange = null;
  }

  /// The live slot count changed or ghosts moved — rebuild the grid.
  void structureChanged() => notifyListeners();

  /// How many of the ghosts are in front of live slot [slot] or one before it.
  int _ghostsUpTo(int slot, int liveCount) {
    var low = 0;
    var high = _ghosts.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (math.min(_ghosts[middle].before, liveCount) <= slot) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  /// Grid child index of live [slot]: the slot plus every ghost rendered
  /// in front of it.
  int childOf(int slot, int liveCount) => slot + _ghostsUpTo(slot, liveCount);

  /// The first child at live [slot], a ghost in front of it included.
  int firstChildAt(int slot, int liveCount) => slot + _ghostsUpTo(slot - 1, liveCount);

  /// Grid child index of [ghost], or null once it is gone.
  int? childOfGhost(_Ghost ghost, int liveCount) {
    final rank = _ghosts.indexOf(ghost);
    return rank < 0 ? null : math.min(ghost.before, liveCount) + rank;
  }

  /// Grid child index of the item [key] that is on its way out, or null.
  int? childOfLeaving(Object? key, int liveCount) {
    for (final ghost in _ghosts) {
      if (ghost.builder == null && ghost.key == key) return childOfGhost(ghost, liveCount);
    }
    return null;
  }

  /// Resolves grid child [child] to a live slot, or to the ghost occupying
  /// it (then the slot is -1).
  (int, _Ghost?) resolve(int child, int liveCount) {
    var low = 0;
    var high = _ghosts.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (math.min(_ghosts[middle].before, liveCount) + middle < child) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    if (low < _ghosts.length && math.min(_ghosts[low].before, liveCount) + low == child) return (-1, _ghosts[low]);
    return (child - low, null);
  }

  @override
  void dispose() {
    settle();
    super.dispose();
  }
}

/// The places of the children of a [_SlotGrid] with ghosts: a live child is at
/// its slot as if there were none, a ghost is where its item was.
final class _GhostGridDelegate extends SliverGridDelegate {
  _GhostGridDelegate({required this.grid, required this.model, required this.liveCount});

  final SliverGridDelegate grid;
  final _SlotGridModel model;
  final int liveCount;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) =>
      _GhostGridLayout(grid.getLayout(constraints), model, liveCount);

  // Made anew with every build of the grid, and the ghosts of the model have
  // changed by then.
  @override
  bool shouldRelayout(_GhostGridDelegate oldDelegate) => true;
}

final class _GhostGridLayout extends SliverGridLayout {
  const _GhostGridLayout(this.grid, this.model, this.liveCount);

  final SliverGridLayout grid;
  final _SlotGridModel model;
  final int liveCount;

  @override
  double computeMaxScrollOffset(int childCount) => grid.computeMaxScrollOffset(liveCount);

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) =>
      model.firstChildAt(grid.getMinChildIndexForScrollOffset(scrollOffset), liveCount);

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) =>
      model.childOf(grid.getMaxChildIndexForScrollOffset(scrollOffset), liveCount);

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final (slot, ghost) = model.resolve(index, liveCount);
    if (ghost == null) return grid.getGeometryForChildIndex(slot);
    final place = grid.getGeometryForChildIndex(ghost.slot);
    return SliverGridGeometry(
      scrollOffset: place.scrollOffset + ghost.shift.dy,
      crossAxisOffset: place.crossAxisOffset + ghost.shift.dx,
      mainAxisExtent: place.mainAxisExtent,
      crossAxisExtent: place.crossAxisExtent,
    );
  }
}

/// A [SliverGrid] that paints some of its children on the way to their places.
///
/// The children are laid out where they end up, so those that come into view
/// are there from the first frame. Only their offset changes while they glide:
/// nothing is built, laid out or recorded again.
final class _GlidingSliverGrid extends SliverGrid {
  const _GlidingSliverGrid({
    required super.delegate,
    required super.gridDelegate,
    required this.glides,
    required this.gliding,
  });

  /// How far a child starts from its place, by its index. The offset is along
  /// the cross axis and the scroll axis.
  final Map<int, Offset> glides;
  final Animation<double> gliding;

  @override
  RenderSliverGrid createRenderObject(BuildContext context) => _RenderGlidingSliverGrid(
    childManager: context as SliverMultiBoxAdaptorElement,
    gridDelegate: gridDelegate,
    glides: glides,
    gliding: gliding,
  );

  @override
  void updateRenderObject(BuildContext context, RenderSliverGrid renderObject) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _RenderGlidingSliverGrid).glide(glides, gliding);
  }
}

final class _RenderGlidingSliverGrid extends RenderSliverGrid {
  _RenderGlidingSliverGrid({
    required super.childManager,
    required super.gridDelegate,
    required Map<int, Offset> glides,
    required Animation<double> gliding,
  }) : _glides = glides,
       _gliding = gliding;

  Map<int, Offset> _glides;
  Animation<double> _gliding;

  void glide(Map<int, Offset> glides, Animation<double> gliding) {
    if (_glides.isEmpty && glides.isEmpty) return;
    if (attached) _gliding.removeListener(markNeedsPaint);
    _glides = glides;
    _gliding = gliding;
    if (attached) _gliding.addListener(markNeedsPaint);
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _gliding.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _gliding.removeListener(markNeedsPaint);
    super.detach();
  }

  Offset _offPlace(RenderBox child) {
    if (_glides.isEmpty) return Offset.zero;
    return (_glides[indexOf(child)] ?? Offset.zero) * (1 - _gliding.value);
  }

  // Painting, hit tests and transforms all ask for these two.
  @override
  double childMainAxisPosition(RenderBox child) => super.childMainAxisPosition(child) + _offPlace(child).dy;

  @override
  double childCrossAxisPosition(RenderBox child) => super.childCrossAxisPosition(child) + _offPlace(child).dx;
}

/// Spreads the tiles of a grid that is about to land over several frames.
///
/// A screen of tiles and the rows kept ready around it take several frames'
/// time to build. The overlay still covers the grid at the end of a glide, so
/// the tiles are built a few at a time under it, the ones on screen first.
final class _TileTurns {
  final _waiting = <_TileTurnState>{};

  /// Whether tiles that are built or updated now wait for their turn. On only
  /// while the landed grid is laid out: a tile that a scroll brings in later
  /// has nothing over it.
  bool queueing = false;

  bool get isEmpty => _waiting.isEmpty;

  /// Builds up to [count] waiting tiles, the nearest to [slot] first.
  void open(int count, {required int slot}) {
    final next = _waiting.toList();
    if (next.length > count) next.sort((a, b) => (a.widget.slot - slot).abs().compareTo((b.widget.slot - slot).abs()));
    for (final tile in next.take(count)) {
      _waiting.remove(tile);
      tile._open();
    }
  }
}

/// A tile that is built when its turn comes. Until then a tile that was there
/// before stays as it was, and a new one is empty.
final class _TileTurn extends StatefulWidget {
  const _TileTurn({required this.turns, required this.slot, required this.builder});

  final _TileTurns turns;
  final int slot;

  /// Null for an item that has left the list: its tile stays as it was.
  final WidgetBuilder? builder;

  @override
  State<_TileTurn> createState() => _TileTurnState();
}

final class _TileTurnState extends State<_TileTurn> {
  Widget _tile = const SizedBox.expand();

  @override
  void initState() {
    super.initState();
    _queue();
  }

  @override
  void didUpdateWidget(_TileTurn oldWidget) {
    super.didUpdateWidget(oldWidget);
    _queue();
  }

  void _queue() {
    if (widget.turns.queueing && widget.builder != null) widget.turns._waiting.add(this);
  }

  void _open() => setState(() {});

  @override
  void dispose() {
    widget.turns._waiting.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final builder = widget.builder;
    if (builder == null || widget.turns._waiting.contains(this)) return _tile;
    return _tile = builder(context);
  }
}

/// The committed grid: a plain [SliverGrid] over the slot space plus the
/// ghosts and insert animations of [_SlotGridModel]. Rebuilds itself when
/// the model changes outside the host's build (a phase stamp on release, a
/// ghost collapsing).
final class _SlotGrid extends StatefulWidget {
  const _SlotGrid({required this.host});

  final _CupertinoGridState host;

  @override
  State<_SlotGrid> createState() => _SlotGridState();
}

final class _SlotGridState extends State<_SlotGrid> {
  _SlotGridModel get _model => widget.host._gridModel;

  @override
  void initState() {
    super.initState();
    _model
      ..attached = true
      ..addListener(_changed);
  }

  @override
  void dispose() {
    _model
      ..removeListener(_changed)
      ..attached = false;
    super.dispose();
  }

  /// The grid as last built and what it was built from. A pinch rebuilds the
  /// host for its overlay, and the same grid again would cost every tile of it.
  Widget? _built;
  (CupertinoGrid, MorphGridStop)? _builtFrom;

  void _changed() {
    if (!mounted) return;
    setState(() => _builtFrom = null);
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.host;
    if (host._heldGrid != null) {
      if (_built case final built?) return built;
    }
    final model = _model;
    // Read live — a phase stamped outside the host's build (release)
    // rebuilds only this widget, and a stop captured at the host's last
    // build would map slots through the old phase.
    final stop = host._currentStop;
    if (_builtFrom case (final grid, final shown)
        when identical(grid, host.widget) &&
            shown.columns == stop.columns &&
            shown.phase == stop.phase &&
            shown.tileWidth == stop.tileWidth &&
            shown.tileHeight == stop.tileHeight) {
      return _built!;
    }
    _builtFrom = (host.widget, stop);
    model.settleUnlessMeasuredIn(stop);
    final itemCount = host.widget.itemCount;
    final liveCount = itemCount + host._phase;
    final spacing = host.widget.spacing;
    final tileSize = stop.tileWidth.ceil();
    final gridDelegate = SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: stop.columns,
      mainAxisSpacing: spacing,
      crossAxisSpacing: spacing,
      childAspectRatio: stop.childAspectRatio,
    );
    return _built = _GlidingSliverGrid(
      gridDelegate: model.ghosts.isEmpty
          ? gridDelegate
          : _GhostGridDelegate(grid: gridDelegate, model: model, liveCount: liveCount),
      gliding: model.gliding,
      glides: {
        for (final MapEntry(:key, :value) in model.glides.entries)
          if (host._indexByKey[key] case final item? when item < itemCount)
            model.childOf(stop.slotOf(item, itemCount), liveCount): value,
      },
      delegate: SliverChildBuilderDelegate(
        (context, child) {
          // A held grid is hidden, and the list may have moved on without it.
          if (host._heldGrid != null) return const SizedBox.shrink();
          final (slot, ghost) = model.resolve(child, liveCount);
          if (ghost != null) {
            final animation = ghost.animation;
            if (ghost.builder case final builder?) {
              return KeyedSubtree(
                key: ObjectKey(ghost),
                child: HeroMode(
                  enabled: false,
                  child: IgnorePointer(child: ExcludeSemantics(child: builder(context, animation))),
                ),
              );
            }
            return _TileArrival(
              key: ValueKey<Object?>(ghost.key),
              animation: animation,
              isLeaving: true,
              // A page that closes over the grid must not fly to what is gone.
              child: HeroMode(
                enabled: false,
                child: _TileTurn(turns: host._tileTurns, slot: ghost.slot, builder: null),
              ),
            );
          }
          // Slots the mapping returns no item for are the layout's holes.
          final item = stop.itemAt(slot, itemCount);
          if (item < 0 || item >= itemCount) return const SizedBox.shrink();
          final key = host._keyOf(item);
          final animation = model.incomingFor(key);
          return _TileArrival(
            key: ValueKey<Object?>(key),
            animation: animation,
            // Here for the tile to keep its place in the tree when it leaves.
            child: HeroMode(
              child: _TileTurn(
                turns: host._tileTurns,
                slot: slot,
                // The list may have got shorter since.
                builder: (context) => item < host.widget.itemCount
                    ? host.widget.itemBuilder(context, item, tileSize)
                    : const SizedBox.shrink(),
              ),
            ),
          );
        },
        childCount: liveCount + model.ghosts.length,
        addRepaintBoundaries: host.widget.tileRepaintBoundariesFor?.call(stop.columns) ?? true,
        // Keyed children relocate instead of churning: an item key maps to
        // its slot, and to its ghost once the item has left.
        findChildIndexCallback: (Key key) {
          if (key is ObjectKey) {
            final ghost = key.value;
            return ghost is _Ghost ? model.childOfGhost(ghost, liveCount) : null;
          }
          if (key is! ValueKey<Object?>) return null;
          final item = host._indexByKey[key.value];
          if (item == null || item >= itemCount) return model.childOfLeaving(key.value, liveCount);
          return model.childOf(stop.slotOf(item, itemCount), liveCount);
        },
      ),
    );
  }
}

/// A tile's insert animation: its child fades and scales in about its
/// centre while [animation] runs 0 → 1, and out while it runs back, what a
/// `FadeTransition` over a
/// `ScaleTransition` paints. The difference is at rest. A `FadeTransition`
/// keeps its child in an opacity layer at full opacity too, so every tile
/// of the grid would stay a layer of its own for as long as it is built;
/// here a finished animation leaves nothing between the tile and its
/// parent.
final class _TileArrival extends SingleChildRenderObjectWidget {
  const _TileArrival({super.key, required this.animation, this.isLeaving = false, super.child});

  final Animation<double> animation;

  /// Whether the item has left the list. Its tile can still be seen, but it
  /// answers no touch and no screen reader.
  final bool isLeaving;

  @override
  _RenderTileArrival createRenderObject(BuildContext context) => _RenderTileArrival(animation, isLeaving);

  @override
  void updateRenderObject(BuildContext context, _RenderTileArrival renderObject) {
    renderObject
      ..animation = animation
      ..isLeaving = isLeaving;
  }
}

final class _RenderTileArrival extends RenderProxyBox {
  _RenderTileArrival(this._animation, this._isLeaving) : _progress = _clamped(_animation.value);

  bool _isLeaving;
  set isLeaving(bool value) {
    if (_isLeaving == value) return;
    _isLeaving = value;
    markNeedsSemanticsUpdate();
  }

  static double _clamped(double value) => value.clamp(0.0, 1.0);

  Animation<double> get animation => _animation;
  Animation<double> _animation;
  set animation(Animation<double> value) {
    if (identical(_animation, value)) return;
    if (attached) _animation.removeListener(_progressed);
    _animation = value;
    if (attached) _animation.addListener(_progressed);
    _progressed();
  }

  /// The animation's value this object last painted with.
  double _progress;

  int get _alpha => ui.Color.getAlphaFromOpacity(_progress);

  /// The animation has finished: the child paints as if this object were
  /// not there.
  bool get _settled => _progress >= 1.0;

  /// The scale layer of an arrival that paints composited children; the
  /// opacity layer is [layer].
  final _scaleLayer = LayerHandle<TransformLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _animation.addListener(_progressed);
    _progressed();
  }

  @override
  void detach() {
    _animation.removeListener(_progressed);
    super.detach();
  }

  @override
  void dispose() {
    _scaleLayer.layer = null;
    super.dispose();
  }

  void _progressed() {
    final progress = _clamped(_animation.value);
    if (progress == _progress) return;
    final hadLayer = alwaysNeedsCompositing;
    final wasHidden = _alpha == 0;
    _progress = progress;
    if (alwaysNeedsCompositing != hadLayer) markNeedsCompositingBitsUpdate();
    if ((_alpha == 0) != wasHidden) markNeedsSemanticsUpdate();
    markNeedsPaint();
  }

  /// Only a partly transparent child needs a layer, for its opacity.
  @override
  bool get alwaysNeedsCompositing => child != null && _alpha > 0 && _alpha < 255;

  Matrix4 get _scaleAboutCentre {
    final centre = size.center(Offset.zero);
    return Matrix4.identity()
      ..translateByDouble(centre.dx, centre.dy, 0, 1)
      ..scaleByDouble(_progress, _progress, 1, 1)
      ..translateByDouble(-centre.dx, -centre.dy, 0, 1);
  }

  @override
  bool paintsChild(RenderBox child) => _alpha > 0;

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null || _alpha == 0) {
      layer = null;
      _scaleLayer.layer = null;
      return;
    }
    if (_settled) {
      layer = null;
      _scaleLayer.layer = null;
      context.paintChild(child, offset);
      return;
    }
    if (_alpha == 255) {
      layer = null;
      _paintScaled(context, offset);
      return;
    }
    layer = context.pushOpacity(offset, _alpha, _paintScaled, oldLayer: layer as OpacityLayer?);
  }

  void _paintScaled(PaintingContext context, Offset offset) {
    _scaleLayer.layer = context.pushTransform(
      child!.needsCompositing,
      offset,
      _scaleAboutCentre,
      super.paint,
      oldLayer: _scaleLayer.layer,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (_isLeaving) return false;
    if (_settled) return super.hitTestChildren(result, position: position);
    return result.addWithPaintTransform(
      transform: _scaleAboutCentre,
      position: position,
      hitTest: (result, position) => super.hitTestChildren(result, position: position),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (!_settled) transform.multiply(_scaleAboutCentre);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    final child = this.child;
    if (child != null && _alpha != 0 && !_isLeaving) visitor(child);
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DiagnosticsProperty<Animation<double>>('animation', animation));
  }
}
