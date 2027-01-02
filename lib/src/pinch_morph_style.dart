import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/physics.dart' show SpringDescription;

/// Which screen point the pinch band scales about while the fingers are down
/// — see [PinchMorphStyle.bandAnchor].
enum PinchBandAnchor {
  /// Bezel pin / centre scale: a photo resting on one bezel hugs it, every
  /// other photo rides a scale about the screen's horizontal centre, so both
  /// bezels clip equally at every level. An off-centre photo slides away from
  /// the fingers mid-gesture and the release glides the grid onto its landing
  /// column.
  centerScale,

  /// The band scales about the one screen point that carries the pinched
  /// photo's column from the stop behind it to its landing column on the stop
  /// ahead: the photo stays under the fingers and a release exactly on a stop
  /// needs no sideways glide. Photos that land on their own bezel or on the
  /// centre column move exactly as under [centerScale]; the others clip the
  /// two bezels unequally mid-gesture.
  ///
  /// Needs the keep-position landing ([CupertinoGrid.centerFocalOnCommit]) —
  /// without it the landing column is unrelated to where the photo started
  /// and the band falls back to [centerScale].
  focalColumn,
}

/// Which stop a release lands on — see [PinchMorphStyle.release].
enum PinchRelease {
  /// The stop nearest to where the fingers were heading: a quick pinch is
  /// carried on past [PinchMorphStyle.commitThreshold], a slow one lands on
  /// the nearer stop.
  nearest,

  /// The next stop in the direction the fingers last moved, however short the
  /// way and however still they are held before they lift. Turning back takes
  /// the grid, and the photos already changed, back to where they came from.
  ///
  /// This is how iOS Photos behaves. [PinchMorphStyle.commitThreshold],
  /// [PinchMorphStyle.flickVelocity] and [PinchMorphStyle.releaseProjection]
  /// do not apply.
  heading,
}

/// Tunable feel of a [CupertinoGrid] pinch — every knob defaults to the
/// value tuned against iOS Photos reference footage.
///
/// Pass a modified copy to [CupertinoGrid.style] to retune the gesture;
/// the engine-side half also flows into [PinchMorph.style] if you drive the
/// morph without the widget. Knobs are grouped:
///
/// - Reflow/crossfade: [reflowWindow], [crossfadeEase], [photoSwapDuration],
///   [photoSwapStart], [photoSwapStartIn], [coversEnds], [coverageBlendSpan],
///   [rubberBand] — how the lattice slides and photos swap mid-gesture.
/// - Band anchor: [bandAnchor] — which screen point the lattice scales about.
/// - Release: [release], [zoomInReach], [settleSpring], [commitThreshold], [flickVelocity],
///   [flickStaleDuration], [releaseProjection] — how the settle lands and how flicks commit.
/// - Edge squeezes: [minEdgeSqueeze], [edgeSqueezeGain], [edgeRefractory] —
///   the rubber-band a pinch at the densest stop gets.
/// - Overlay dressing: [pillExtent], [pillGap], [stickyImageBytes],
///   [imageFade].
@immutable
final class PinchMorphStyle {
  /// Creates the style with iOS-Photos defaults, or overrides per knob.
  ///
  /// Knobs are domain-checked at construction (a const context, so a bad
  /// literal fails to compile): window/span knobs are strictly positive —
  /// they divide — rate and extent knobs non-negative, and the [0, 1]
  /// fractions stay in range.
  const PinchMorphStyle({
    this.reflowWindow = 0.25,
    this.crossfadeEase = 2.0,
    this.photoSwapDuration = Duration.zero,
    this.photoSwapStart,
    this.photoSwapStartIn,
    this.release = PinchRelease.nearest,
    this.zoomInReach,
    this.coversEnds = true,
    this.coverageBlendSpan = 0.45,
    this.levelSmoothing = 0.03,
    this.rubberBand = 1.0,
    this.bandAnchor = PinchBandAnchor.centerScale,
    this.settleSpring = const SpringDescription(mass: 1, stiffness: 400, damping: 40),
    this.commitThreshold = 0.18,
    this.flickVelocity = 2.0,
    this.flickStaleDuration = const Duration(microseconds: 90000),
    this.releaseProjection = const Duration(milliseconds: 150),
    this.minEdgeSqueeze = 0.94,
    this.edgeSqueezeGain = 0.12,
    this.edgeRefractory = const Duration(milliseconds: 600),
    this.overscaleCommitThreshold = 1.5,
    this.pillExtent = 26.0,
    this.pillGap = 4.0,
    this.stickyImageBytes = 48 * 1024 * 1024,
    this.imageFade = const Duration(milliseconds: 160),
  }) : assert(reflowWindow > 0 && reflowWindow <= 1, 'reflowWindow is a share of an interval: 0 < x <= 1'),
       assert(crossfadeEase > 0, 'crossfadeEase is an exponent: x > 0'),
       assert(
         photoSwapStart == null || (photoSwapStart > 0 && photoSwapStart < 1),
         'photoSwapStart is a share of an interval: 0 < x < 1',
       ),
       assert(
         photoSwapStartIn == null || (photoSwapStartIn > 0 && photoSwapStartIn < 1),
         'photoSwapStartIn is a share of an interval: 0 < x < 1',
       ),
       assert(zoomInReach == null || zoomInReach > 0, 'zoomInReach is a number of stops: x > 0'),
       assert(coverageBlendSpan > 0, 'coverageBlendSpan divides into the blend: x > 0'),
       assert(levelSmoothing >= 0, 'levelSmoothing is a filter time constant: x >= 0'),
       assert(rubberBand >= 0, 'rubberBand is a damping factor: x >= 0'),
       assert(commitThreshold >= 0 && commitThreshold <= 1, 'commitThreshold is a fraction: 0 <= x <= 1'),
       assert(flickVelocity >= 0, 'flickVelocity is a speed floor: x >= 0'),
       assert(minEdgeSqueeze > 0 && minEdgeSqueeze <= 1, 'minEdgeSqueeze is the squeeze floor: 0 < x <= 1'),
       assert(edgeSqueezeGain >= 0, 'edgeSqueezeGain is a log-width gain: x >= 0'),
       assert(overscaleCommitThreshold > 1, 'overscaleCommitThreshold is a stretch factor: x > 1'),
       assert(pillExtent >= 0, 'pillExtent is a height: x >= 0'),
       assert(pillGap >= 0, 'pillGap is a gap: x >= 0'),
       assert(stickyImageBytes >= 0, 'stickyImageBytes is a byte cap: x >= 0');

  /// Share of an interval, centred on its midpoint, over which the lattice
  /// slides between stops and slots crossfade — `0.25` keeps the grid rigid
  /// through most of the gesture like iOS (a brief shuffle, not a
  /// morph-long dissolve). This calibrates the ladder's *average* density
  /// step: the effective window scales with the interval's log-width
  /// distance (bigger jumps reflow over more of the gesture), floored at
  /// half this value and capped at 0.9 of the interval.
  final double reflowWindow;

  /// Crossfade completion curve exponent — above 1 the photo swap resolves
  /// early in the reflow window so blends don't linger near a stop.
  final double crossfadeEase;

  /// How long the photo swap takes when it runs on time instead of on the
  /// fingers. [Duration.zero] (the default) ties it to the pinch: fingers
  /// held still inside the reflow window hold both photos half blended.
  /// Above zero the swap starts as the cells begin to slide to the other stop,
  /// just before the middle, or at [photoSwapStart], and always runs to its
  /// end, also through the release glide, which it outruns: a longer swap
  /// speeds up once the fingers lift. Going back to where it started reverses
  /// it. The sizes and
  /// positions of the cells still follow the fingers, and [crossfadeEase] does
  /// not apply.
  final Duration photoSwapDuration;

  /// How far into an interval a zoom out begins to change the photos, as a
  /// share of it. Null (the default) begins as the cells start to slide, just
  /// before the middle. Only with a [photoSwapDuration] above zero.
  ///
  /// iOS Photos begins early: at 0.07 from 3 columns to 5, 0.1 from 5 to 15
  /// and 0.15 from 1 to 3.
  final double? photoSwapStart;

  /// [photoSwapStart] of a zoom in, counted from the denser stop.
  ///
  /// Small tiles have to grow before a change of photos can be read on them,
  /// so iOS Photos waits longer here: 0.18 from 5 columns to 3 and 0.38 from
  /// 15 to 5.
  final double? photoSwapStartIn;

  /// Which stop a release lands on. The default is [PinchRelease.nearest].
  final PinchRelease release;

  /// How many stops one pinch may zoom in by, counted from the density it
  /// began at. Null (the default) sets no limit.
  ///
  /// Further on the grid resists the fingers: its cells grow a little more,
  /// and the release glides them back. Pulling the photo open past the last
  /// stop ([CupertinoGrid.onOverscaleCommit]) counts as a stop, so with 2 a
  /// pinch from two stops away ends at the largest tile and opens nothing.
  ///
  /// iOS Photos stops after 2: from 15 columns the widest spread ends at 3.
  /// A zoom out has no limit there, nor here.
  final int? zoomInReach;

  /// Whether the grid moves under the fingers to keep the space past the
  /// first and the last row off the screen. The default is true.
  ///
  /// Near an end of the list the two densities have a different number of
  /// rows between the pinched photo and that end, so covering it means a
  /// shift by a row or so halfway through the pinch. A quick pinch runs
  /// through that in two or three frames, and the grid jolts. With false it
  /// does what iOS Photos does: the pinched photo stays under the fingers,
  /// some empty space may show past the end, and the release glides it away.
  final bool coversEnds;

  /// Share of the interval past the coverage crossing over which the
  /// coverage push eases in (one-sided: 0 at the crossing, 1 this far into
  /// the covering side). Widening spreads the push thinner.
  final double coverageBlendSpan;

  /// Time constant (seconds) of the pinch-level low-pass — interleaved
  /// per-finger move events jitter the raw span by sub-pixel amounts,
  /// invisible on the cell-size curve but amplified ~15× inside the reflow
  /// window where the lattice visibly lurches a few pixels at random.
  /// `0.03` strips that shimmer while deliberate travel still converges in
  /// ~80 ms; `0` disables the filter (raw level).
  final double levelSmoothing;

  /// Stretch response when the pinch overshoots past the largest-tile
  /// stop — `exp(excess · rubberBand)`. `1.0` tracks the pinch spread
  /// exactly (the "pull the photo open" gesture needs the stretch to sit
  /// under the fingers for its launch hand-off); below 1 damps it into a
  /// rubber-band peek.
  final double rubberBand;

  /// Which screen point the band scales about while the fingers are down.
  /// The default, [PinchBandAnchor.centerScale], is the motion confirmed
  /// against iOS Photos recordings; [PinchBandAnchor.focalColumn] keeps the
  /// pinched photo under the fingers instead (keep-position landing only).
  final PinchBandAnchor bandAnchor;

  /// Release spring — critically damped at the default (ratio 1, i.e.
  /// `damping = 2·√(mass·stiffness)`), settling in ~300 ms without bounce.
  final SpringDescription settleSpring;

  /// Fraction of an interval the pinch must travel for release to carry on
  /// to the next stop instead of springing back.
  final double commitThreshold;

  /// Stops/sec the morph level must be moving at release for momentum to
  /// carry the commit past [commitThreshold]; slower releases land on the
  /// nearer stop (iOS Photos' flick-vs-drag rule).
  final double flickVelocity;

  /// A level sample older than this reads as fingers-held-still — the
  /// release commit then ignores the stale flick estimate.
  final Duration flickStaleDuration;

  /// How far ahead a slow release looks: the level at lift-off carried on
  /// by its velocity for this long picks the stop to land on (fingers
  /// still moving on land where they were heading). [Duration.zero]
  /// lands every slow release on the nearer stop.
  final Duration releaseProjection;

  /// Minimum scale an edge pinch can squeeze to at the densest stop —
  /// `0.94` is a gentle 6% rubber-band.
  final double minEdgeSqueeze;

  /// Log-width gain of the edge squeeze curve — how fast the squeeze
  /// approaches [minEdgeSqueeze] as the pinch pushes past the end.
  final double edgeSqueezeGain;

  /// Cooldown after an edge squeeze ends before another may start — keeps
  /// repeated bezel pinches from machine-gunning scale pulses.
  final Duration edgeRefractory;

  /// Stretch past the largest-tile stop at which a release "commits" the
  /// overscale — fires [CupertinoGrid.onOverscaleCommit] instead of being
  /// just a rubber-band peek. With the default full [rubberBand] tracking,
  /// `1.5` means the pinch must spread ~1.5× past the hero tile before the
  /// fingers lift — the photo reads "pulled open", still comfortably
  /// reachable in one gesture.
  final double overscaleCommitThreshold;

  /// Height of a section pill band in the morph overlay — the dedup/clip
  /// geometry AND the enforced layout height of pill children, so a
  /// [CupertinoGrid.sectionLabelBuilder] taller than this is clipped to
  /// the band rather than overlapping its neighbour.
  final double pillExtent;

  /// Vertical gap between a section pill and its tile band.
  final double pillGap;

  /// Byte cap on the overlay's retained decoded images — oldest entries
  /// evict once past this. ~48 MB keeps every warmed thumbnail of a
  /// mid-size library.
  final int stickyImageBytes;

  /// How long an overlay tile takes to change from the placeholder tint, or
  /// from a picture too small for it, to a better one that
  /// [CupertinoGrid.overlayImageFor] returned. It runs on time, so it also
  /// finishes while the fingers hold still. A tile never changes to a
  /// picture with too few pixels when it already shows a sharper one.
  /// [Duration.zero] swaps the pictures at once.
  final Duration imageFade;
}
