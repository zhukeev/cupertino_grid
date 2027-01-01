part of '../pinch_morph.dart';

/// The vertical half of `frame()`: resolves the ONE scalar both lattices
/// anchor their rows on — the focal cell's emitted top — through four
/// stages: pinch tracking, the in-band clamp while the fingers hold, the
/// coverage push when the content can cover the band, and the release
/// glide to rest. Extracted so `frame()` reads interval → geometry →
/// emit.
extension _FocalTop on PinchMorph {
  /// The focal cell's top at the denser end of the interval, the fingers still
  /// down: where the lattice stands once the pinch has reached that stop. It
  /// stays the same through the interval, so what is decided by it cannot
  /// change under the fingers.
  double _focalTopAtDenserEnd({
    required int lowerStop,
    required double clipTop,
    required double bandBottom,
    required double reflowWindow,
  }) {
    final denser = stops[lowerStop + 1];
    final coverageClipTop = _coverageClipTopAt((lowerStop + 1).toDouble(), clipTop);
    return _focalTopUnderFingers(
      larger: stops[lowerStop],
      denser: denser,
      progress: 1,
      reflow: 1,
      reflowWindow: reflowWindow,
      cellHeight: denser.tileHeight,
      strideY: denser.rowStride,
      clipTop: clipTop,
      coverageClipTop: coverageClipTop,
      bandBottom: bandBottom,
      spacing: denser.spacing,
      overscale: 1,
      pin: 1,
    ).covered;
  }

  /// The focal cell's emitted top this frame.
  double _resolveFocalTop({
    required MorphGridStop larger,
    required MorphGridStop denser,
    required double progress,
    required double reflow,
    required double reflowWindow,
    required double cellHeight,
    required double strideY,
    required double clipTop,
    required double coverageClipTop,
    required double bandBottom,
    required double spacing,
  }) {
    final (
      :uncovered,
      :pushed,
      :covered,
      :coverageBlend,
      :coverTop,
      :coverBottom,
      :rowsAbove,
      :pinchDy,
    ) = _focalTopUnderFingers(
      larger: larger,
      denser: denser,
      progress: progress,
      reflow: reflow,
      reflowWindow: reflowWindow,
      cellHeight: cellHeight,
      strideY: strideY,
      clipTop: clipTop,
      coverageClipTop: coverageClipTop,
      bandBottom: bandBottom,
      spacing: spacing,
      overscale: overscale,
      pin: pin,
    );
    final restTop = _settledFocalTop;
    final focalTop = _settleGlide.resolve(pin: pin, uncoveredTop: uncovered, coverageTop: covered, restTop: restTop);
    if (PinchMorph.debugTraceEnabled && PinchMorph.debugTrace.length < 2000) {
      PinchMorph.debugTrace.add(
        'L=${level.toStringAsFixed(4)} pin=${pin.toStringAsFixed(3)} '
        'unc=${uncovered.toStringAsFixed(1)} push=${pushed.toStringAsFixed(1)} '
        'cov=${coverageBlend.toStringAsFixed(3)} covTop=${covered.toStringAsFixed(1)} '
        'rest=${restTop.toStringAsFixed(1)} out=${focalTop.toStringAsFixed(1)} '
        'covFloor=${coverTop.toStringAsFixed(1)}/${coverBottom.toStringAsFixed(1)} '
        'strideY=${strideY.toStringAsFixed(1)} rowsAbove=${rowsAbove.toStringAsFixed(2)} '
        'anchor=${pinchDy.toStringAsFixed(1)}',
      );
    }
    return focalTop + _catchShift.dy * _catchWeight;
  }

  /// The focal cell's top at rest on the settled stop.
  double get _settledFocalTop => stops[settleStop].tileTop(focalIndex, origin) - restScrolls[settleStop];

  /// The first three stages: where the fingers put the focal cell, and where
  /// the coverage push moves it from there.
  ({
    double uncovered,
    double pushed,
    double covered,
    double coverageBlend,
    double coverTop,
    double coverBottom,
    double rowsAbove,
    double pinchDy,
  })
  _focalTopUnderFingers({
    required MorphGridStop larger,
    required MorphGridStop denser,
    required double progress,
    required double reflow,
    required double reflowWindow,
    required double cellHeight,
    required double strideY,
    required double clipTop,
    required double coverageClipTop,
    required double bandBottom,
    required double spacing,
    required double overscale,
    required double pin,
  }) {
    // anchor.dy — the pinch point under the fingers while they hold,
    // gliding to the settled stop's rest position on release — derived
    // here so the horizontal half's interval re-derivation stays off the
    // emitted frame's path.
    final pinchDy = pin >= 1
        ? focalPoint.dy
        : lerpDouble(_settledFocalTop + focalFraction.dy * stops[settleStop].tileHeight, focalPoint.dy, pin)!;
    var focalTop = pinchDy - focalFraction.dy * cellHeight;
    // While the fingers are down the focal cell keeps whatever band
    // clipping it had at pinch start — but the gesture may never push it
    // FURTHER off-screen: a pinch rooted near a bezel lets the cell drift
    // toward the visible grid instead of tracking the finger behind it —
    // iOS's "come close to the focal image". When the cell is bigger than
    // the band the bounds invert so it still covers. Scaled by [pin] so
    // the release glides back to the true rest layout.
    if (pin > 0) {
      final minTop = math.min(clipTop, _pinchStartFocalRect.top);
      final maxTop = math.max(bandBottom, _pinchStartFocalRect.bottom) - cellHeight;
      focalTop += (focalTop.clamp(math.min(minTop, maxTop), math.max(minTop, maxTop)) - focalTop) * pin;
    }

    // Coverage beats visibility: if keeping the focal cell on screen
    // would open a content hole, the lattice still shifts to cover.
    // Content shorter than the band can't cover either way — every
    // placement leaves a hole somewhere, so it just holds the pinch
    // position (iOS Photos shows the margin too). When a pinch grows the
    // content past the screen-height boundary the position must glide to
    // the coverage-clamped one — blended over a fixed slice of the
    // gesture past the solved crossing so the lattice slides instead of
    // pivoting the instant the blended extent crosses.
    final bandTop = coverageClipTop + spacing;
    final bandHeight = bandBottom - bandTop;
    // The floors never pull an edge past the margin it PARKED at: at a
    // list boundary the parked grid already shows the same sliver, so
    // dragging the edge deeper mid-gesture manufactures a position the
    // settle must glide back out of — the vertical wobble. Mid-list
    // pinches park their edges off the band, so the floors stay at the
    // band edges and the push still covers gaps the morph itself opens.
    final coverTop = math.max(bandTop, clipTop);
    final coverBottom = math.min(
      bandBottom,
      stops[startStop].rowTop(stops[startStop].rowCount(_listOf(stops[startStop]).itemCount), origin) - startScroll,
    );

    final rowsLarger = larger.rowCount(_listOf(larger).itemCount).toDouble();
    final rowsDenser = denser.rowCount(_listOf(denser).itemCount).toDouble();

    // Content-extent surplus (`rows·stride − bandHeight`) at blend
    // position [s]: negative while the content can't cover the band.
    // Only the crossing bisection samples interior points — the endpoints
    // read straight off the stops (the start carries the rubber-band
    // overscale).
    double overhangAt(double s) {
      final reflowAt = PinchMorph._midpointRamp(s, reflowWindow);
      final strideAt =
          math.exp(lerpDouble(math.log(larger.tileWidth), math.log(denser.tileWidth), s)!) *
              lerpDouble(larger.aspect, denser.aspect, reflowAt)! +
          spacing;
      final rowsAt = lerpDouble(rowsLarger, rowsDenser, reflowAt)!;
      return rowsAt * strideAt - bandHeight;
    }

    final startOverhang = rowsLarger * (larger.tileWidth * overscale * larger.aspect + spacing) - bandHeight;
    final endOverhang = rowsDenser * (denser.tileWidth * denser.aspect + spacing) - bandHeight;
    final double coverageBlend;
    if (!style.coversEnds || (startOverhang < 0 && endOverhang < 0)) {
      coverageBlend = 0;
    } else if (startOverhang >= 0 && endOverhang >= 0) {
      coverageBlend = 1;
    } else {
      // Bisect the blended extent for the interval point where the
      // content first covers the band — the handoff the push eases over.
      var lo = 0.0;
      var hi = 1.0;
      for (var i = 0; i < _coverageBisectionSteps; i++) {
        final mid = (lo + hi) / 2;
        if ((overhangAt(mid) < 0) == (startOverhang < 0)) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      final crossing = (lo + hi) / 2;
      // The handoff starts AT the crossing — on the underfilled side the
      // pinch position is already continuous, and the coverage push the
      // covering side demands eases in over the window instead of
      // injecting the parked hole the moment the extent crosses.
      final direction = endOverhang > startOverhang ? 1.0 : -1.0;
      coverageBlend = PinchMorph._smoothstep((progress - crossing) * direction / style.coverageBlendSpan);
    }

    // This level's covering position: the pinch position pushed back
    // inside whichever content edge it leaves bare — computed only while
    // the blend engages (underfilled content or a disengaged handoff
    // keeps the pinch position; every placement would leave a hole
    // somewhere anyway).
    final rowsAbove = lerpDouble(
      larger.rowOf(_listOf(larger).focalIndex).toDouble(),
      denser.rowOf(_listOf(denser).focalIndex).toDouble(),
      reflow,
    )!;
    final rowsTotal = lerpDouble(rowsLarger, rowsDenser, reflow)!;
    var pushedTop = focalTop;
    if (coverageBlend > 0 && rowsTotal * strideY - bandHeight >= 0) {
      final contentTop = pushedTop - rowsAbove * strideY;
      if (contentTop > coverTop) pushedTop -= contentTop - coverTop;
      final contentBottom = pushedTop + (rowsTotal - rowsAbove) * strideY;
      if (contentBottom < coverBottom) pushedTop += coverBottom - contentBottom;
    }
    final coverageTop = coverageBlend == 0 ? focalTop : lerpDouble(focalTop, pushedTop, coverageBlend)!;
    return (
      uncovered: focalTop,
      pushed: pushedTop,
      covered: coverageTop,
      coverageBlend: coverageBlend,
      coverTop: coverTop,
      coverBottom: coverBottom,
      rowsAbove: rowsAbove,
      pinchDy: pinchDy,
    );
  }
}
