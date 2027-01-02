# Changelog

## 0.6.0

No call site has to change. Two things differ without a setting: two fingers
on two photos zoom the photo between them, and with `centerFocalOnCommit` the
point under the fingers picks the column a photo lands on. Everything else is
opt-in or a fix. The README has the settings that come closest to the zoom of
iOS Photos, under "Tuning the feel".

### New: the zoom of iOS Photos

- `PinchMorphStyle.release` (opt-in, default `PinchRelease.nearest`):
  `PinchRelease.heading` lands a release on the next stop in the direction the
  fingers last moved, however short the way, as iOS Photos does. Turning back
  before lifting returns the grid and the photos to where they came from.
- `PinchMorphStyle.zoomInReach` (opt-in, default `null`): how many stops one
  pinch may zoom in by. iOS Photos stops after 2. Further on the cells give a
  little and glide back on the release. Pulling the photo open
  (`onOverscaleCommit`) counts as a stop.
- `PinchMorphStyle.photoSwapDuration` (opt-in, default `Duration.zero`): the
  photos of two densities change over on time, starting as the cells slide to
  the other density, instead of following the fingers. A quick pinch still
  shows the whole swap, and fingers held still no longer hold two photos half
  blended. Cell sizes and positions follow the pinch; a small overshoot past
  a density waits there until its photos have changed.
- `PinchMorphStyle.photoSwapStart` and `photoSwapStartIn` (opt-in): how far
  into an interval a timed photo swap begins, zooming out and zooming in. Left
  out, it begins with the slide of the cells as before.
- A timed photo swap longer than 300 ms speeds up once the fingers lift, so
  that the landed grid never cuts it short.
- `PinchMorphStyle.coversEnds` (opt-in, default `true`): with `false` the grid
  no longer moves under the fingers to hide the space past the first or the
  last row. A quick pinch near an end made it jump by about a row. The release
  glides the empty space away, as in iOS Photos.

### New: effects

- `package:cupertino_grid/gpu_morph.dart`: `GpuToneSwapEffect`, a calmer
  effect for photos that swap places. The content of one photo glides toward
  what looks alike in the other while their colours meet. The movement is
  averaged over about the size of a face, so a face or a horizon travels in
  one piece and does not tear. Three texture reads per pixel, against about a
  dozen in `GpuTileMorphEffect`, which stays as it was.
- `GpuToneSwapEffect`: photos flow into each other from 16 columns to 5 as
  well. The movement fields of a zoom in are computed before the photos begin
  to change, nearest to the fingers first, so small tiles have theirs in time.
- `TonedTileMorphEffect` and `TileTone`: a custom effect can ask for the
  average colour and contrast of both photos of a swap. The grid measures all
  photos of a swap together, in one small offscreen pass.

### Changed

- Two fingers on two photos zoom the photo under the middle of them, as in iOS
  Photos. Before, the photo of the finger that touched first was kept, so two
  pinches at the same place could keep different photos.
- With `centerFocalOnCommit` the pinched photo lands on the column that moves
  the point under the fingers the least, as in iOS Photos. Before, the centre of
  the photo decided, wherever in it the fingers were, and a photo pinched near
  its edge could land on the farther of two columns.

### Fixed

- A pinch that lands while the release glide is still running catches the grid
  in the pose it is in and carries on from there. Before, the grid jumped to the
  end of the glide first. Released without moving, it lands where it was already
  heading. New engine call: `PinchMorph.catchSettle()`.
- A pinch that went on past the largest tile showed the stretch late and then
  all of it in one frame. It now grows with the fingers.
- A list that changes during a pinch or on its release, such as piles of
  look-alikes that open at some densities, no longer moves all photos to other
  cells in one frame. What is on screen keeps the list it was drawn from, and
  only the density the grid lands on shows the new one. New engine calls:
  `PinchMorph.keepShownList()` and `PinchMorph.showCurrentList()`.
- Dropped frames on a release and on its landing. The grid under the
  overlay is laid out once, in the last tenth of the glide, and its tiles are
  built a few a frame. Before, it was laid out on the release and again on the
  landing, a screen of tiles in one frame each time. The scroll offset of the
  landing is now set shortly before the glide ends.
- Zooming out of a list that is shorter than the screen at the next stop
  left extra rows above and below it until the pinch ended, and then they
  vanished in one frame. The same happened in the inset after the last row of
  any list, and the other way round on a zoom in.
- A row that reaches the next screen only with the gap after it no longer
  changes its photos.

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
