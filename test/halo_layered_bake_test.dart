// Layered bake compositor tests on synthetic buffers: the proof
// that changes stack. Each fake bake is the default frame with one
// region repainted, mirroring how the P3 variant bakes differ from
// the default bake.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lpe/halo_layered_bake.dart';

const int _w = 64;
const int _h = 64;

/// A solid frame of one colour.
RgbaImage frame(int r, int g, int b) {
  final pixels = Uint8List(_w * _h * 4);
  for (var i = 0; i < _w * _h; i++) {
    pixels[i * 4] = r;
    pixels[i * 4 + 1] = g;
    pixels[i * 4 + 2] = b;
    pixels[i * 4 + 3] = 255;
  }
  return RgbaImage(_w, _h, pixels);
}

/// [base] with a rectangle repainted — one axis's variant bake.
RgbaImage variant(
  RgbaImage base,
  int x0,
  int y0,
  int x1,
  int y1,
  int r,
  int g,
  int b,
) {
  final pixels = Uint8List.fromList(base.pixels);
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final i = y * _w + x;
      pixels[i * 4] = r;
      pixels[i * 4 + 1] = g;
      pixels[i * 4 + 2] = b;
    }
  }
  return RgbaImage(_w, _h, pixels);
}

(int, int, int) pixelAt(RgbaImage img, int x, int y) {
  final i = (y * _w + x) * 4;
  return (img.pixels[i], img.pixels[i + 1], img.pixels[i + 2]);
}

void main() {
  final base = frame(170, 170, 170);

  test('no axis images returns the default bake', () {
    final out = compositeLayeredBake(base, const {});
    expect(pixelAt(out, 32, 32), (170, 170, 170));
  });

  test('three changes stack in one composite', () {
    final out = compositeLayeredBake(base, {
      'skin': variant(base, 8, 8, 24, 24, 90, 60, 40),
      'shirt': variant(base, 8, 32, 56, 48, 30, 120, 60),
      'pants': variant(base, 8, 48, 56, 62, 20, 20, 30),
    });
    expect(pixelAt(out, 16, 16), (90, 60, 40), reason: 'skin shows');
    expect(pixelAt(out, 32, 40), (30, 120, 60), reason: 'shirt shows');
    expect(pixelAt(out, 32, 55), (20, 20, 30), reason: 'pants show');
    expect(pixelAt(out, 60, 4), (170, 170, 170),
        reason: 'untouched backdrop stays default');
  });

  test('render grain in a later layer cannot revert an earlier change',
      () {
    // The shirt bake carries faint grain over the skin region, as
    // the real re-rendered variants do. Sequential painting let
    // that grain repaint default skin; winner-take-all must not.
    final grainy = variant(base, 8, 32, 56, 48, 30, 120, 60);
    for (var y = 8; y < 24; y++) {
      for (var x = 8; x < 24; x++) {
        final i = (y * _w + x) * 4;
        grainy.pixels[i] = 178;
        grainy.pixels[i + 1] = 176;
        grainy.pixels[i + 2] = 174;
      }
    }
    final out = compositeLayeredBake(base, {
      'skin': variant(base, 8, 8, 24, 24, 90, 60, 40),
      'shirt': grainy,
    });
    expect(pixelAt(out, 16, 16), (90, 60, 40));
    expect(pixelAt(out, 32, 40), (30, 120, 60));
  });

  test('a subtle colour swap still reaches full ownership', () {
    // Blue shirt to plum is a max-channel diff of ~34 in the real
    // bakes; a wide feather left it half-blended.
    final blueBase = frame(73, 115, 163);
    final out = compositeLayeredBake(blueBase, {
      'shirt': variant(blueBase, 8, 8, 56, 56, 107, 89, 127),
      'pants': variant(blueBase, 8, 48, 56, 62, 20, 20, 30),
    });
    expect(pixelAt(out, 32, 24), (107, 89, 127));
  });

  test('hair style and colour together: silhouette plus tint', () {
    // Default: long dark hair block. Style bake: shorter dark hair,
    // backdrop where the length was. Colour bake: long blonde hair.
    final withHair = variant(base, 20, 4, 44, 40, 80, 60, 50);
    final style = variant(withHair, 20, 24, 44, 40, 170, 170, 170);
    final styleDark = variant(style, 20, 4, 44, 24, 45, 35, 33);
    final color = variant(withHair, 20, 4, 44, 40, 210, 185, 160);
    final out = compositeLayeredBake(withHair, {
      'hairStyle': styleDark,
      'hairColor': color,
      'shirt': variant(withHair, 8, 48, 56, 62, 30, 120, 60),
    });
    // Silhouette: below the shorter style is backdrop, not the
    // colour bake's long blonde hair.
    expect(pixelAt(out, 32, 32), (170, 170, 170));
    // Tint: the remaining hair moved toward blonde, not left at
    // the style bake's near-black.
    final hair = pixelAt(out, 32, 12);
    expect(hair.$1, greaterThan(120),
        reason: 'hair tinted toward the colour bake');
    // The third change still stacks.
    expect(pixelAt(out, 32, 55), (30, 120, 60));
  });

  test('inputs are not mutated', () {
    final skin = variant(base, 8, 8, 24, 24, 90, 60, 40);
    final before = Uint8List.fromList(skin.pixels);
    compositeLayeredBake(base, {'skin': skin});
    expect(skin.pixels, before);
    expect(pixelAt(base, 16, 16), (170, 170, 170));
  });
}
