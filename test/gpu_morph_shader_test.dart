import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

void main() {
  // The package's own test bundle holds the shaders at their relative path;
  // example/test covers the `packages/cupertino_grid/…` keys apps load.
  for (final asset in ['shaders/tile_morph.frag', 'shaders/flow_match.frag', 'shaders/tone_swap.frag']) {
    test('$asset compiles and loads', () async {
      final program = await ui.FragmentProgram.fromAsset(asset);
      expect(program.fragmentShader(), isNotNull);
    });
  }
}
