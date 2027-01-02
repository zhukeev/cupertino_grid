part of '../cupertino_grid.dart';

/// Scroll anchoring: keeping the committed grid glued to the same content
/// across cell-list reshapes (inserts, merges, column changes), scroll
/// notifications, and the edge-anchor callbacks.
extension _ScrollAnchor on _CupertinoGridState {
  /// Reads the grid and header slivers' scroll-content origins from their
  /// last layout. Returns whether the grid origin moved. Never call during
  /// build.
  bool _measureGridOrigin() {
    final header = _headerSliverKey.currentContext?.findRenderObject();
    if (header is RenderSliver && header.geometry != null) {
      _headerOrigin = header.constraints.precedingScrollExtent;
    }
    final sliver = _gridSliverKey.currentContext?.findRenderObject();
    if (sliver is! RenderSliver || sliver.geometry == null) return false;
    final origin = sliver.constraints.precedingScrollExtent;
    if ((origin - _gridOrigin).abs() < 0.5) return false;
    _gridOrigin = origin;
    return true;
  }

  void _updateScrollOffset() {
    if (_scrollController.hasClients) {
      _lastValidScrollOffset = _scrollController.offset;
    }
  }

  void _jumpToClamped(double offset) {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    _scrollController.jumpTo(offset.clamp(position.minScrollExtent, position.maxScrollExtent));
  }

  Offset _toLocal(Offset global, Offset fallback) {
    final box = context.findRenderObject() as RenderBox?;
    return (box != null && box.hasSize) ? box.globalToLocal(global) : fallback;
  }

  /// Moves the grid's leading-hole count to [next]: the keyed children
  /// re-map through `findChildIndexCallback` (slot = item + _phase), the
  /// leading slots appear/collapse instantly at the grid's head.
  ///
  /// [forColumns] is the column count [next] was computed for. A landing
  /// phase can exceed the CURRENT grid's column count while a controlled
  /// parent still owns the old density — `MorphGridStop` throws on
  /// phase >= columns, and the sliver would render a foreign hole count —
  /// so the stamp is held in [_pendingPhase] until the columns commit.
  /// The overlay covers the interim.
  void _applyPhase(int next, {int? forColumns}) {
    _pendingPhase = null;
    if (forColumns != null && forColumns != _effectiveColumns) {
      _pendingPhase = (forColumns, next);
      return;
    }
    if (next == _phase) return;
    _phase = next;
    // The slot count follows `_phase` by itself, and tiles that were on their
    // way settle with the next build.
    _gridModel.structureChanged();
  }

  /// Diffs the current item keys against [_syncedKeys] — what the grid last
  /// displayed — and issues insert/remove calls. Runs in build so a merged
  /// or filtered list stays synced even when [CupertinoGrid.itemCount] is
  /// unchanged.
  void _syncGrid() {
    // An external landing (controller.scrollToIndex with a target count)
    // arms this for the commit it rides — consume it here so it can never
    // leak into an unrelated later diff.
    final suppressHold = _suppressAnchorHold;
    _suppressAnchorHold = false;
    // The morph captured the item count when the pinch began — a merge or
    // stack-collapse landing mid-gesture shrinks it under the overlay's
    // feet, so frames would emit indices the page no longer has. Keep the
    // lattice count current and drop slots that now point past the tail.
    _morph.itemCount = widget.itemCount;
    if (_morphActive) {
      _overlayTiles.removeWhere((index) => index >= widget.itemCount);
      _overlayTileSizes.removeWhere((index, _) => index >= widget.itemCount);
      _overlayPills.removeWhere((slot) => slot.$2 >= widget.itemCount);
    }
    final version = widget.itemsVersion;
    if (_syncedCount == widget.itemCount && identical(_syncedVersion, version)) {
      return;
    }
    _syncedCount = widget.itemCount;
    _syncedVersion = version;
    final oldKeys = _syncedKeys;
    final oldIndexByKey = _indexByKey;
    final newKeys = List<Object?>.generate(widget.itemCount, _keyOf, growable: false);
    // Pagination is the common resync: the old list survives as an
    // unchanged prefix. Detect it with plain equality and extend the
    // key→index map in place — the general diff below hashes every key
    // into two sets and rebuilds the map, O(n) hashing per page on a
    // 50k-item library.
    var appendOnly = newKeys.length >= oldKeys.length;
    for (var i = 0; appendOnly && i < oldKeys.length; i++) {
      if (newKeys[i] != oldKeys[i]) appendOnly = false;
    }
    if (appendOnly) {
      // Same last-index-wins result the rebuild below produces.
      for (var i = oldKeys.length; i < newKeys.length; i++) {
        _indexByKey[newKeys[i]] = i;
      }
    } else {
      _indexByKey = {for (var i = 0; i < newKeys.length; i++) newKeys[i]: i};
    }
    _syncedKeys = newKeys;
    final pinched = _stage == _PinchStage.tracking || _stage == _PinchStage.settling;
    if (pinched && !appendOnly) _keepPinchedList(oldKeys);
    final provenAppend = appendOnly && widget.itemKey != null && newKeys.length > oldKeys.length;
    _appendedFrom = provenAppend ? oldKeys.length : -1;
    _appendedTo = provenAppend ? newKeys.length : -1;
    _morph.itemEpoch++;
    // The layout pass below emits the morph frame from LIVE fields:
    // stamping itemCount while focalIndex/phase still resolve against
    // the OLD list hands every emitted slot a shifted index for one
    // frame — the whole band paints a column off and snaps back (the
    // post-land blink). Re-resolve the focal + landing phase in-build;
    // the post-frame retarget only re-aims the settle glide's rest.
    if (_morphActive) {
      _syncFocalIndex();
      if (_stage == _PinchStage.settling) {
        _morph.restScrolls[_settleTarget] = _morph.restScrollFor(_settleTarget);
      }
    }
    // First build: the grid lays the initial list out as-is.
    if (!_gridModel.attached) return;

    final insertions = <int>[];
    final removals = <int>[];
    if (appendOnly) {
      for (var i = oldKeys.length; i < newKeys.length; i++) {
        insertions.add(i);
      }
    } else {
      final oldSet = oldKeys.toSet();
      final newSet = newKeys.toSet();
      for (var i = 0; i < newKeys.length; i++) {
        if (!oldSet.contains(newKeys[i])) insertions.add(i);
      }
      for (var i = 0; i < oldKeys.length; i++) {
        if (!newSet.contains(oldKeys[i])) removals.add(i);
      }
    }
    if (insertions.isEmpty && removals.isEmpty) return;

    // Resolve the anchor — the first item at or beyond the viewport's
    // leading edge that survives into the new list — before mutating.
    final scrollPosition = _scrollController.hasClients ? _scrollController.position : null;
    var anchorIndex = -1;
    var leadingIndex = -1;
    if (scrollPosition != null && scrollPosition.hasPixels && scrollPosition.hasContentDimensions) {
      final stop = _currentStop;
      final maxRow = math.max(0, stop.rowCount(oldKeys.length) - 1);
      // rowAtY·columns is a SLOT — the first item of that row sits phase
      // slots later (or the row is all holes at the grid's head).
      leadingIndex = math.max(
        0,
        stop.rowAtY(scrollPosition.pixels, _gridOrigin).clamp(0, maxRow) * stop.columns - stop.phase,
      );
      for (var i = leadingIndex; i < oldKeys.length; i++) {
        if (_indexByKey.containsKey(oldKeys[i])) {
          anchorIndex = i;
          break;
        }
      }
    }
    // While an external actor owns the position (a seek landing), the whole
    // visible window is being swapped to different content — no insert or
    // removal animation can read as meaningful there; they stagger in under
    // the teleported viewport and present as pop-in. Resolve everything at
    // final geometry for this commit.
    final atomicSwap = suppressHold || !widget.holdScrollAnchor || _heldGrid != null;
    final stop = _currentStop;
    final pixelsBefore = scrollPosition != null && scrollPosition.hasPixels ? scrollPosition.pixels : 0.0;
    _holdLeadingRow(oldKeys, anchorIndex, suppressHold: suppressHold);

    final pixelsAfter = scrollPosition != null && scrollPosition.hasPixels ? scrollPosition.pixels : 0.0;
    _gridModel.followScroll(pixelsAfter - pixelsBefore);

    bool isOnScreen(int index, double pixels, {double by = 0}) {
      final top = stop.tileTop(index, _gridOrigin) - pixels;
      return top + by < _viewportHeight && top + stop.tileHeight - by > 0;
    }

    // Only what can be seen animates, and the tiles glide only when it can be
    // seen why: a list that changes off the screen moves them at once.
    // Appends land below the viewport — animating a whole page is jank.
    final isPureAppend = removals.isEmpty && insertions.first >= oldKeys.length;
    final canAnimate = widget.changeAnimationDuration > Duration.zero && !atomicSwap && !_morphActive && !isPureAppend;
    final leaving = <int>{
      if (canAnimate)
        for (final index in removals)
          if (isOnScreen(index, pixelsBefore) && (insertions.isEmpty || index != oldKeys.length - 1)) index,
    };
    final arriving = <int>{
      if (canAnimate)
        for (final index in insertions)
          // Items that land past the edge show a line of pixels at most, and
          // the whole grid would glide for it.
          if (isOnScreen(index, pixelsAfter, by: stop.tileHeight / 2)) index,
    };
    final change = leaving.isEmpty && arriving.isEmpty ? null : _gridModel.begin(widget.changeAnimationDuration, stop);
    widget.debugLog?.call(
      'grid:diff +${insertions.length} -${removals.length} '
      'animated=${leaving.length}/${arriving.length} '
      'atomic=$atomicSwap '
      'anchor=$anchorIndex lead=$leadingIndex '
      'px=${pixelsBefore.toStringAsFixed(0)}',
    );
    final glides = change == null
        ? const <Object?, Offset>{}
        : _glidesFor(oldKeys, oldIndexByKey, stop, pixelsBefore, pixelsAfter);

    // Removal positions are the doomed child's CURRENT slot — under a
    // mirrored layout that is not `index + phase` (runs flip inside their
    // rows). Process in descending slot order so each positional removal
    // leaves the lower slots it still points at untouched.
    final removalOrder = [...removals]
      ..sort((a, b) => stop.slotOf(b, oldKeys.length).compareTo(stop.slotOf(a, oldKeys.length)));
    for (final index in removalOrder) {
      final slot = stop.slotOf(index, oldKeys.length);
      _gridModel.shiftForRemove(slot);
      if (change == null || !leaving.contains(index)) continue;
      final key = oldKeys[index];
      final removedItemBuilder = widget.removedItemBuilder;
      _gridModel.addGhost(
        _Ghost(
          key: key,
          before: slot,
          slot: slot,
          shift: Offset(0, pixelsAfter - pixelsBefore) + _gridModel.glideOf(key),
          change: change,
          animation: change.leaving.drive(Tween<double>(begin: 0, end: _gridModel.incomingFor(key).value)),
          builder: removedItemBuilder == null
              ? null
              : (context, animation) => removedItemBuilder(context, index, animation),
        ),
      );
    }
    // Insert positions are the item's slot in the FINAL list — the same
    // approximation `index + phase` made, generalised to the mirrored
    // mapping (the evolving child list is only slot-accurate for inserts
    // processed in ascending slot order).
    final insertionOrder = [...insertions]
      ..sort((a, b) => stop.slotOf(a, newKeys.length).compareTo(stop.slotOf(b, newKeys.length)));
    var modelLength = oldKeys.length - removals.length + _phase;
    for (final index in insertionOrder) {
      _gridModel.shiftForInsert(stop.slotOf(index, newKeys.length).clamp(0, modelLength));
      modelLength++;
      if (change != null && arriving.contains(index)) _gridModel.addIncoming(newKeys[index], change);
    }
    _gridModel.dropGhostsOf(_indexByKey);
    if (change != null) _gridModel.run(change, glides);
    _gridModel.structureChanged();

    if (_morphActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _retargetSettle());
    }
  }

  /// How far the tiles on the screen start from the place they have now, by
  /// key: the tiles that are on it after the change, and those that were.
  Map<Object?, Offset> _glidesFor(
    List<Object?> oldKeys,
    Map<Object?, int> oldIndexByKey,
    MorphGridStop stop,
    double pixelsBefore,
    double pixelsAfter,
  ) {
    Iterable<int> onScreen(double pixels, int count) sync* {
      final first = math.max(0, stop.rowAtY(pixels, _gridOrigin) * stop.columns - stop.phase);
      final end = (stop.rowAtY(pixels + _viewportHeight, _gridOrigin) + 1) * stop.columns - stop.phase;
      for (var i = first; i < math.min(end, count); i++) {
        yield i;
      }
    }

    final keys = {
      for (final index in onScreen(pixelsAfter, _syncedKeys.length)) _syncedKeys[index],
      for (final index in onScreen(pixelsBefore, oldKeys.length)) oldKeys[index],
      ..._gridModel.glides.keys,
    };
    final isRtl = Directionality.maybeOf(context) == TextDirection.rtl;
    final glides = <Object?, Offset>{};
    for (final key in keys) {
      final from = oldIndexByKey[key];
      final to = _indexByKey[key];
      if (from == null || to == null) continue;
      final way =
          stop.tileRect(from, -pixelsBefore, oldKeys.length).topLeft -
          stop.tileRect(to, -pixelsAfter, _syncedKeys.length).topLeft;
      final offset = Offset(isRtl ? -way.dx : way.dx, way.dy) + _gridModel.glideOf(key);
      if (offset.distanceSquared < 0.25) continue;
      // From no further than a screen away: a tile that comes from a thousand
      // rows below would rush through the picture in a frame or two.
      glides[key] = Offset(offset.dx, offset.dy.clamp(-_viewportHeight, _viewportHeight));
    }
    return glides;
  }

  /// The list changed under a pinch: what is on screen stays drawn from the
  /// old one ([keys]), and only the stop a release is gliding to takes the
  /// new one. Both are drawn with the photos of the current list, found by
  /// their keys; a photo that is gone gives its place to the one that stands
  /// for it now, the header of the pile it folded into.
  void _keepPinchedList(List<Object?> keys) {
    final anchorOf = _itemAnchorKeyBefore;
    _morph.keepShownList(
      itemCount: keys.length,
      landing: _stage == _PinchStage.settling ? _settleTarget : null,
      now: (index) => _indexByKey[keys[index]] ?? (anchorOf == null ? -1 : _indexOfAnchor(anchorOf(index))),
    );
  }

  /// The first item of the current list with the anchor [anchorKey], or -1.
  int _indexOfAnchor(Object? anchorKey) {
    if (!identical(_anchorsOf, _syncedKeys)) {
      _anchorsOf = _syncedKeys;
      _indexByAnchor = {for (var i = widget.itemCount - 1; i >= 0; i--) _anchorKeyOf(i): i};
    }
    return _indexByAnchor[anchorKey] ?? -1;
  }

  /// Scroll-space compensation for keyed children relocating. A keyed
  /// insert — or an instantly-collapsed removal — before the visible window
  /// shifts every later item to a different index — RenderSliverGrid
  /// (unlike RenderSliverList) reports no `scrollOffsetCorrection` for the
  /// move, so `pixels` stays put and the visible rows teleport by the
  /// displaced extent. Keep the leading row where it was: [_syncGrid]
  /// resolves the first surviving item at or beyond the viewport's
  /// leading edge (the anchor) and hands its old index here; the offset
  /// corrects by that item's row-top delta — inside the same build pass
  /// that issued the changes, before layout, so the shift never paints.
  ///
  /// The layout has its final geometry from the first frame of an animated
  /// change on (see [_RenderGlidingSliverGrid]), so the anchor's row-top delta
  /// that this one-shot correction computes is exact.
  ///
  /// Skipped while a morph owns the focal geometry and while parked at the
  /// leading edge itself (arriving items should visibly enter there).
  /// [suppressHold] carries [_syncGrid]'s consumed [_suppressAnchorHold]
  /// flag — an external seek landing positioned the viewport itself.
  void _holdLeadingRow(List<Object?> oldKeys, int anchorIndex, {required bool suppressHold}) {
    if (_morphActive || anchorIndex < 0 || oldKeys.isEmpty || !_scrollController.hasClients) {
      return;
    }
    if (suppressHold || !widget.holdScrollAnchor) {
      widget.debugLog?.call('grid:hold skip=external anchor=$anchorIndex');
      return;
    }
    final position = _scrollController.position;
    if (!position.hasPixels || !position.hasContentDimensions) return;
    if (position.pixels <= position.minScrollExtent) {
      widget.debugLog?.call('grid:hold skip=parked anchor=$anchorIndex');
      return;
    }
    final stop = _currentStop;
    final newIndex = _indexByKey[oldKeys[anchorIndex]];
    if (newIndex == null) {
      widget.debugLog?.call('grid:hold skip=evicted anchor=$anchorIndex');
      return;
    }
    final delta = stop.rowTop(stop.rowOf(newIndex), _gridOrigin) - stop.rowTop(stop.rowOf(anchorIndex), _gridOrigin);
    // Never write past the post-diff extents: when a merge shrinks the
    // list, an unclamped correction leaves px > the new maxScrollExtent and
    // the next layout creeps the overshoot back ballistically — a slow
    // visible slide. The live max is still pre-layout, so project the
    // grid's own extent delta onto it — the live max already carries the
    // header/footer extent rowTop can't see; clamping to a bare grid-end
    // projection systematically under-shoots by that extent and slips the
    // anchor every merge near the end.
    final projectedMax = math.max(
      0.0,
      position.maxScrollExtent +
          stop.rowTop(stop.rowCount(widget.itemCount), _gridOrigin) -
          stop.rowTop(stop.rowCount(oldKeys.length), _gridOrigin),
    );
    final applied = (position.pixels + delta).clamp(position.minScrollExtent, projectedMax) - position.pixels;
    if (applied.abs() > precisionErrorTolerance) {
      position.correctBy(applied);
      _updateScrollOffset();
      widget.debugLog?.call(
        'grid:hold anchor=$anchorIndex delta=${applied.toStringAsFixed(1)} raw=${delta.toStringAsFixed(1)}',
      );
    } else {
      widget.debugLog?.call('grid:hold anchor=$anchorIndex delta=0 raw=${delta.toStringAsFixed(1)}');
    }
  }

  void _handleScrollNotification(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.pixels >= metrics.maxScrollExtent - widget.nearEndExtent) {
      widget.onNearEnd?.call();
    }

    if (notification is UserScrollNotification) {
      _lastDirection = switch (notification.direction) {
        ScrollDirection.forward => -1,
        ScrollDirection.reverse => 1,
        ScrollDirection.idle => _lastDirection,
      };
      // Finger lifted mid-session — the coast that follows produces
      // ballistic drive-by anchors. When this arrives at session end
      // (after ScrollEnd) the driver is already idle — don't reopen it.
      if (notification.direction == ScrollDirection.idle && _scrollDriver != GridScrollDriver.idle) {
        _scrollDriver = GridScrollDriver.ballistic;
      }
    } else if (notification is ScrollStartNotification) {
      // dragDetails marks a finger-driven session; a programmatic
      // jump/correction starts a session with none.
      _scrollDriver = notification.dragDetails != null ? GridScrollDriver.drag : GridScrollDriver.programmatic;
    } else if (notification is ScrollUpdateNotification) {
      if (notification.dragDetails != null) {
        _scrollDriver = GridScrollDriver.drag;
      } else if (_scrollDriver == GridScrollDriver.drag) {
        _scrollDriver = GridScrollDriver.ballistic;
      }
    } else if (notification is ScrollEndNotification) {
      // A selection drag's edge auto-scroll jumps once per frame, and each
      // jump is its own start/end pair — hold the session open until the
      // auto-scroll stops ([_endEdgeScrollSession]) instead of reporting a
      // "settle" every frame.
      if (_edgeScrolling) {
        _scrollDriver = GridScrollDriver.programmatic;
      } else {
        _reportScrollSettled();
      }
    }

    if (notification is ScrollUpdateNotification || notification is UserScrollNotification) {
      _fireAnchor(direction: _lastDirection);
    }
  }

  /// Closes a scroll session: the driver goes idle and
  /// [CupertinoGrid.onScrollSettled] reports where it landed.
  void _reportScrollSettled() {
    _scrollDriver = GridScrollDriver.idle;
    final settled = widget.onScrollSettled;
    if (settled != null && widget.itemCount > 0 && _scrollController.hasClients) {
      settled(_anchorIndex(), _lastDirection);
    }
  }

  /// The selection drag's edge auto-scroll stopped — the one settle the
  /// held per-frame jumps add up to.
  void _endEdgeScrollSession() {
    if (_scrollDriver == GridScrollDriver.programmatic) _reportScrollSettled();
  }

  /// The topmost scrolled row's first item — the anchor edge-anchor
  /// callbacks and the settle report resolve. Under reverse that's the
  /// scroll-space extent near pixels + viewportHeight, not pixels itself.
  int _anchorIndex() {
    final stop = _currentStop;
    final anchorY = widget.reverse
        ? _scrollController.position.pixels + _viewportHeight
        : _scrollController.position.pixels;
    final row = math.max(0, stop.rowAtY(anchorY, _gridOrigin));
    return math.min(widget.itemCount - 1, math.max(0, row * stop.columns - stop.phase));
  }

  /// Reports the topmost scrolled row's first item — the anchor a
  /// thumbnail prefetcher loads around — whenever it or the scroll
  /// direction changes.
  void _fireAnchor({required int direction}) {
    final callback = widget.onVisibleAnchorChanged;
    if (callback == null || widget.itemCount == 0 || !_scrollController.hasClients) {
      return;
    }
    final anchor = _anchorIndex();
    if (anchor == _lastAnchorIndex && direction == _lastDirection) return;
    _lastAnchorIndex = anchor;
    callback(anchor, direction, _currentStop.tileWidth.ceil());
  }
}
