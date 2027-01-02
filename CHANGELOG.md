# Changelog

## Unreleased

No call site has to change. Insertions and removals look different.

- **Changed:** when an item leaves the list, the tiles after it glide to close
  the gap, and when one arrives they glide to make room. They used to jump.
- **Changed:** a removed item shrinks and fades with the picture it showed. It
  used to be a blank tile. `removedItemBuilder` still replaces it.
- **Changed:** `changeAnimationDuration` is 300 ms by default, not 180.
- **Changed:** a change that cannot be seen on the screen has no animation.
- A tile on its way out takes no touch, is not read out, and no `Hero` flies to
  it or from it.

## 0.6.0

No call site has to change.

- The zoom of iOS Photos, opt-in through `PinchMorphStyle`. The README has the
  values under "Tuning the feel".
  - `release: PinchRelease.heading`: a release goes on the way the fingers moved.
  - `zoomInReach`: how many stops one pinch may zoom in by.
  - `photoSwapDuration`, `photoSwapStart`, `photoSwapStartIn`: photos change on
    time, not with the fingers.
  - `coversEnds: false`: the grid does not jump near the ends of the list.
- `GpuToneSwapEffect`: photos glide into each other without tearing faces, for
  fewer texture reads than `GpuTileMorphEffect`.
- `TonedTileMorphEffect`: the average colour and contrast of both photos for
  your own effect.
- **Changed:** two fingers on two photos zoom the one between them, not the one
  touched first.
- **Changed:** with `centerFocalOnCommit` a photo lands on the column nearest to
  the point under the fingers, not to its own centre.
- Fix: dropped frames on a release and on its landing.
- Fix: a pinch during the release glide carries on from there without a jump.
- Fix: a list that changes during a pinch no longer moves photos to other cells.
- Fix: pulling a photo open stretches it with the fingers, not all at once.
- Fix: no extra rows past the ends of a list that is shorter than the screen.

## 0.5.0

No call site has to change. Three defaults feel different: a slow release
lands where the fingers were heading (`PinchMorphStyle.releaseProjection`),
the pinch overlay fades between pictures (`PinchMorphStyle.imageFade`), and
the grid lands about 0.2 s sooner after a release. Set the first two to
`Duration.zero` for the behaviour of 0.4.0.

- `package:cupertino_grid/gpu_morph.dart`: `GpuTileMorphEffect`, the
  runtime-shader `TileMorphEffect` that used to live in the unpublished
  `image_morph` package. `await GpuTileMorphEffect.load()` plugs straight
  into `overlayTileEffect`, no `TileMorphEffect.callbacks` wiring. Opt-in:
  the default stays the plain cover-fit draw.
- `CupertinoGrid.scrollCacheExtentFor`: how far past the viewport the
  resting grid keeps rows built, for a given column count. The default
  stays one viewport on each side at every stop. Rows built ahead are
  ready when a scroll reaches them, and every one of their tiles is built
  and asks for its image at once, so a dense stop can return a smaller
  extent, e.g. `ScrollCacheExtent.viewport(0.25)`. The extent of the
  committed stop applies; a morph paints its own tiles and is not
  affected.
- `CupertinoGrid.tileRepaintBoundariesFor`: whether each tile of the
  resting grid paints into a layer of its own, for a given column count.
  The default stays one layer per tile at every stop. With its own layer
  a tile that changes repaints alone and a scroll repaints none; the price
  is a layer per tile on every frame, several hundred of them at a dense
  stop. Return false there and the visible tiles share the layer of the
  scroll view.
- A tile at rest no longer sits in an opacity layer. The insert animation
  used a `FadeTransition`, which keeps its child in a layer at full
  opacity too, so every built tile carried a second layer for as long as
  it lived. The animation paints the same; the layer is there only while
  a tile is partly transparent.
- The pinch overlay changes pictures smoothly, and only for the better.
  When `overlayImageFor` returns a sharper picture for a tile that showed
  the placeholder tint or a small preview, the new one fades in over
  `PinchMorphStyle.imageFade` (160 ms; `Duration.zero` swaps at once). The
  fade runs on time, so it also finishes while the fingers hold still. A
  picture with too few pixels for the tile no longer replaces a sharper
  one the tile already shows.
- `PinchMorphStyle.releaseProjection` (150 ms): a slow release picks its
  stop from where the fingers were heading, not from the level at lift-off.
  The release velocity reaches the settle spring with its sign.
- `PinchMorphStyle.bandAnchor`: `PinchBandAnchor.focalColumn` keeps the
  pinched photo under the fingers during the gesture. It needs the
  keep-position landing (`CupertinoGrid.centerFocalOnCommit`). The default
  stays `PinchBandAnchor.centerScale`.
- A pinch on a trackpad changes the density, on macOS and on an iPad with a
  trackpad. A two-finger trackpad scroll still scrolls.
- The settle ends about 420 ms after a release instead of 620 ms. The grid
  takes taps and scrolls as soon as it has landed, while the overlay still
  fades, and none while it is still gliding.
- `onVisibleItemsChanged` is reported after the frame that painted the set,
  so the callback may call `setState`.
- A page appended to a keyed grid looks up section labels for the new items
  only, not for the whole library again.
- Fix: flow images that finished after the overlay was gone are freed.
- `doc/zoom_theory.md` derives where every cell goes in a transition.

## 0.4.0

- `CupertinoGridController` (`CupertinoGrid.controller`): the host-facing
  control surface a gallery rebuilds by hand today —
  `scrollToIndex(index, targetItemCount:, leadingInset:)` lands a row
  under floating chrome in one commit: it projects the post-merge
  `maxScrollExtent` from the grid's own extent delta (the live max still
  describes the pre-merge list mid-build), suppresses the leading-row
  anchor hold for that pass, and re-verifies the landing once extents
  settle. `scrollOffsetForIndex` exposes the same math for overlays;
  `indexAtGlobalPoint` resolves an item under a global point, axis-aware.
- Drag-range selection: `beginSelectionDrag` / `updateSelectionDrag` /
  `endSelectionDrag` sweep a contiguous SLOT range emitted as item
  indices on `selectedIndices` (mapped back through `itemAt` under
  `mirrorRows`), with select-and-drift edge auto-scroll
  (`edgeScrollBand`/`edgeScrollMaxSpeed`).
- `GridScrollDriver` (`CupertinoGridController.scrollDriver`) and
  `CupertinoGrid.onScrollSettled`: the grid classifies each scroll
  session (drag / ballistic / programmatic / idle) and reports the
  anchor + direction it settled on, so hosts no longer wrap the grid in
  a `NotificationListener` to tell drive-by anchors from real landings.
- `CupertinoGrid.onStopChanged`: a pinch commit reports the column
  count's index inside the caller's own ladder list
  (`columnCounts`/`columnCountsForWidth`) — needed when the ladder order
  isn't the sorted order the engine uses internally.

## 0.3.0

- `CupertinoGrid.onOverscaleCommit`: a release stretched past
  `PinchMorphStyle.overscaleCommitThreshold` (default 1.5×) at the
  largest-tile stop now hands the host an `OverscaleCommit` — the pinched
  item's resolved index, the stretched cell's painted GLOBAL screen rect
  (a shared-element flight launches straight from it), the raw stretch,
  and `targetSize`, the decode key the overlay actually used. Below the
  threshold the overshoot stays a rubber-band peek. Honours Reduce
  Motion: nothing stretches, `rect` is the resting cell's frame.
- `PinchMorphStyle.rubberBand` (default 1.0): overscale stretch response
  — `exp(excess · rubberBand)`; 1 tracks the pinch exactly for the
  "pull the photo open" hand-off, below 1 damps it into a peek.
- `MorphTile.arriving` marks destination-lattice content: the overlay now
  paints every in-rect arriving tile through the `TileMorphEffect` (or
  the plain cover-fit draw), not just pair members, and mounts
  `itemBuilder` children only for slots that stay unresolved past a few
  layouts. Fewer mounts → far less mid-gesture thumbnail churn.
- `CupertinoGrid.debugMorphPaint`: debug-only heatmap of the morph
  overlay — focal cell hottest, rings cooler, off-destination slots
  veiled.
- `CupertinoReverseRefresh`: pull-to-refresh overlay for reversed-axis
  scroll views — `CupertinoSliverRefreshControl` asserts
  `AxisDirection.down`, so this watches leading-edge overscroll and fires
  `onRefresh` past a configurable `trigger`. `indicatorInset` clears
  floating chrome; `indicatorBuilder` swaps the default
  `CupertinoActivityIndicator`.
- `FarEdgeClampScrollPhysics`: clamps drags and flings at
  `maxScrollExtent` (the exhausted far edge) while the near edge keeps
  its platform bounce — pairs with `CupertinoReverseRefresh` on
  bottom-anchored grids.
- `CupertinoGrid.morphCoverageLeading`: eased coverage floor under
  leading chrome (e.g. a floating bottom bar on a reversed grid) — tiles
  slide in to cover the strip during a morph and glide back on settle.
- Fix: eliminate a transient `AnimatedGrid` `_incomingItems` crash on
  rapid commit/rephase pairs (the insert cleanup microtask could race a
  remove in the same task).

## 0.2.0

- `TileMorphEffect`: pluggable pixel-level transform for image-painted
  morph tiles — `overlayTileEffect` for a fixed effect,
  `overlayTileEffectBuilder` for per-frame resolution (return `null` to
  keep the plain cover-fit draw). `TileMorphEffect.callbacks` adapts plain
  functions, so effect packages (e.g. `image_morph`) need not depend on
  this package.

## 0.1.0

- Initial release as `cupertino_grid`.
- `CupertinoGrid`: iOS-Photos-style pinch-to-zoom grid — focal-point
  preservation, localized reflow, deterministic settle, reversed-axis and edge
  handling, stable tile identity across density crossings.
- `PinchMorph`: pure-Dart morph engine behind the widget (frame emission for
  custom renderers).
- `PinchMorphStyle`: tunable feel — reflow window, crossfade, coverage blend,
  rubber band, settle spring, flick commit, edge squeeze, overlay dressing.
