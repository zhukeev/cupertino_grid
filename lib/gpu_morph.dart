/// Optional runtime-shader pixel effect for `CupertinoGrid`'s pinch morph.
///
/// Lone tiles get a focal-relative warp plus a pixel-granular dissolve; swap
/// pairs morph along a block-matched flow field instead of crossfading.
/// `GpuToneSwapEffect` is the calmer choice for swap pairs: the colours of the
/// two photos meet first, then one dissolves into the other.
///
/// ```dart
/// final effect = await GpuTileMorphEffect.load();
/// CupertinoGrid(
///   itemCount: photos.length,
///   itemBuilder: myTileBuilder,
///   overlayImageFor: myImageProvider,
///   overlayTileEffect: effect,
/// );
/// // …effect.dispose() when the grid is gone.
/// ```
library;

export 'src/gpu_morph/gpu_tile_morph_effect.dart' show GpuTileMorphEffect;
export 'src/gpu_morph/gpu_tone_swap_effect.dart' show GpuToneSwapEffect;
