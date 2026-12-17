part of '../cupertino_grid.dart';

/// A removed item still animating out: it keeps a grid position of its own
/// — immediately before live slot [before] — until its animation ends, then
/// collapses instantly.
final class _Ghost {
  _Ghost(this.before, this.builder, this.animation);

  /// The live slot this ghost renders in front of. Shifted as later
  /// structural changes move the live slots around it.
  int before;
  final Widget Function(BuildContext context, Animation<double> animation) builder;
  final Animation<double> animation;
}

/// What the committed grid animates on top of its slot list: outgoing
/// ghosts and incoming items.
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
  final _incoming = <Object?, Animation<double>>{};
  final _controllers = <AnimationController>{};

  /// Whether a [_SlotGrid] is mounted on this model — the diff only issues
  /// structural changes once the grid exists (the first build lays out the
  /// initial list as-is).
  bool attached = false;

  int get ghostCount => _ghosts.length;

  /// The animation an item's tile runs: its insert fade while one is in
  /// flight, otherwise complete.
  Animation<double> incomingFor(Object? key) => _incoming[key] ?? kAlwaysCompleteAnimation;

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

  /// A controller for one sync's animated batch, owned (and disposed) by
  /// the model.
  AnimationController controller(Duration duration, {double value = 0}) {
    final controller = AnimationController(vsync: _vsync, duration: duration, value: value);
    _controllers.add(controller);
    return controller;
  }

  /// Leaves a ghost in front of live slot [before], animated by [animation]
  /// (a batch controller from [controller], started by [runGhosts]).
  void addGhost(int before, Widget Function(BuildContext, Animation<double>) builder, Animation<double> animation) {
    var at = _ghosts.length;
    while (at > 0 && _ghosts[at - 1].before > before) {
      at--;
    }
    _ghosts.insert(at, _Ghost(before, builder, animation));
  }

  /// Runs a ghost batch 1 → 0, then collapses its ghosts.
  void runGhosts(AnimationController controller) {
    controller.reverse(from: 1).then((_) {
      if (!_controllers.remove(controller)) return;
      _ghosts.removeWhere((ghost) => identical(ghost.animation, controller));
      controller.dispose();
      notifyListeners();
    }, onError: (_) {});
  }

  /// Runs an insert batch 0 → 1 for [keys]. Completion needs no rebuild:
  /// the tiles already sit at full opacity and scale.
  void runIncoming(AnimationController controller, Iterable<Object?> keys) {
    for (final key in keys) {
      _incoming[key] = controller;
    }
    controller.forward(from: 0).then((_) {
      if (!_controllers.remove(controller)) return;
      _incoming.removeWhere((_, animation) => identical(animation, controller));
      controller.dispose();
    }, onError: (_) {});
  }

  /// The live slot count changed or ghosts moved — rebuild the grid.
  void structureChanged() => notifyListeners();

  /// Grid child index of live [slot]: the slot plus every ghost rendered
  /// in front of it.
  int childOf(int slot, int liveCount) {
    var ghosts = 0;
    for (final ghost in _ghosts) {
      if (math.min(ghost.before, liveCount) > slot) break;
      ghosts++;
    }
    return slot + ghosts;
  }

  /// Grid child index of [ghost], or null once it collapsed.
  int? childOfGhost(_Ghost ghost, int liveCount) {
    final rank = _ghosts.indexOf(ghost);
    return rank < 0 ? null : math.min(ghost.before, liveCount) + rank;
  }

  /// Resolves grid child [child] to a live slot, or to the ghost occupying
  /// it (then the slot is -1).
  (int, _Ghost?) resolve(int child, int liveCount) {
    for (var rank = 0; rank < _ghosts.length; rank++) {
      final ghost = _ghosts[rank];
      final at = math.min(ghost.before, liveCount) + rank;
      if (child == at) return (-1, ghost);
      if (child < at) return (child - rank, null);
    }
    return (child - _ghosts.length, null);
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    _controllers.clear();
    _ghosts.clear();
    _incoming.clear();
    super.dispose();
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

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.host;
    final model = _model;
    // Read live — a phase stamped outside the host's build (release)
    // rebuilds only this widget, and a stop captured at the host's last
    // build would map slots through the old phase.
    final stop = host._currentStop;
    final itemCount = host.widget.itemCount;
    final liveCount = itemCount + host._phase;
    final spacing = host.widget.spacing;
    final tileSize = stop.tileWidth.ceil();
    return SliverGrid(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: stop.columns,
        mainAxisSpacing: spacing,
        crossAxisSpacing: spacing,
        childAspectRatio: stop.childAspectRatio,
      ),
      delegate: SliverChildBuilderDelegate(
        (context, child) {
          final (slot, ghost) = model.resolve(child, liveCount);
          if (ghost != null) {
            return KeyedSubtree(key: ObjectKey(ghost), child: ghost.builder(context, ghost.animation));
          }
          // Slots the mapping returns no item for are the layout's holes.
          final item = stop.itemAt(slot, itemCount);
          if (item < 0 || item >= itemCount) return const SizedBox.shrink();
          final key = host._keyOf(item);
          final animation = model.incomingFor(key);
          return FadeTransition(
            key: ValueKey<Object?>(key),
            opacity: animation,
            child: ScaleTransition(scale: animation, child: host.widget.itemBuilder(context, item, tileSize)),
          );
        },
        childCount: liveCount + model.ghostCount,
        // Keyed children relocate instead of churning: an item key maps to
        // its slot, a ghost key to its own position.
        findChildIndexCallback: (Key key) {
          if (key is ObjectKey) {
            final ghost = key.value;
            return ghost is _Ghost ? model.childOfGhost(ghost, liveCount) : null;
          }
          final item = key is ValueKey<Object?> ? host._indexByKey[key.value] : null;
          if (item == null || item >= itemCount) return null;
          return model.childOf(stop.slotOf(item, itemCount), liveCount);
        },
      ),
    );
  }
}
