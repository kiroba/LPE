// Layered bake compositor — the fix for the one-change-at-a-time
// stage (Kiro's phone test, Dec 11, 2026: every Halo change reverted
// something else).
//
// Why this works without new bakes: every P3 variant bake is a
// full-frame render of ONE axis changed from the model's default
// look, shot from the same master, pose and camera (512x512, same
// backdrop). So the pixels an axis actually changed are exactly the
// pixels where its bake differs from the default bake. Compositing
// those changed regions over the default bake stacks the full recipe
// — model + skin + hair + top + bottom + colours — in one picture.
//
// How a pixel is resolved:
//  - Normal axes (skin, shirt, pants, shoes, and a lone hair axis)
//    compete winner-take-all: the axis whose bake differs most from
//    default at that pixel (5x5-blurred max-channel diff, so JPEG
//    noise and render grain don't win) paints it, feathered in over
//    the default. Sequential painting was tried first and failed:
//    later layers' render grain repainted default skin over a skin
//    change. Winner-take-all cannot do that — a layer only wins
//    where it changed something more than every other layer did.
//  - Hair style + hair colour together are the one pair that cannot
//    compete: the colour bake carries the DEFAULT silhouette, the
//    style bake carries the DEFAULT colour. So the style bake paints
//    the silhouette (restricted to the neighbourhood of the colour
//    bake's hair region, so its grain can't touch the body), then
//    hair-like pixels in it are tinted to the colour bake's mean
//    hair colour, preserving the style bake's shading. Known limit:
//    a very dark style bake (the female bob) tints patchily toward
//    a light colour — both changes show, imperfectly. The rigged
//    modular-parts pipeline replaces this whole approach later.
//
// Pure Dart on RGBA buffers: no Flutter imports, unit-testable, and
// the render layer owns asset loading / image decoding / caching.
// Constants below were tuned Dec 15, 2026 against the shipped
// assets (male 5-change and female 5-change composites checked
// visually, portrait and full-body).
import 'dart:math' as math;
import 'dart:typed_data';

/// An RGBA pixel buffer, row-major, 4 bytes per pixel.
class RgbaImage {
  RgbaImage(this.width, this.height, this.pixels)
      : assert(pixels.length == width * height * 4);

  final int width;
  final int height;
  final Uint8List pixels;
}

/// Axis ids the compositor treats specially when both are present.
const String kHairStyleAxis = 'hairStyle';
const String kHairColorAxis = 'hairColor';

// Diff feathering for normal layers: a blurred diff at or below
// [_diffFloor] is render grain; at [_diffFloor] + [_diffFeather]
// the layer fully owns the pixel. Subtle colour swaps (blue shirt
// to plum, max-channel diff ~34) must reach full ownership, which
// is why the feather is narrow.
const double _diffFloor = 5;
const double _diffFeather = 10;

// The style bake paints over an already-composited body, so its
// bar is higher: only a real silhouette change clears it.
const double _styleFloor = 14;
const double _styleFeather = 18;

// A pixel counts as hair in the colour bake when it differs from
// default by more than this; that mask defines both the tint target
// colour and the neighbourhood the style bake may paint in.
const double _hairMaskDiff = 40;

/// Composites [axisImages] (axis id -> that axis's variant bake, for
/// the axes that are non-default) over [base] (the model's default
/// bake). All images must share dimensions. Returns a new image;
/// inputs are not mutated. With no axis images, returns a copy of
/// [base].
RgbaImage compositeLayeredBake(
  RgbaImage base,
  Map<String, RgbaImage> axisImages,
) {
  final w = base.width;
  final h = base.height;
  final out = Uint8List.fromList(base.pixels);
  if (axisImages.isEmpty) return RgbaImage(w, h, out);

  final bothHair = axisImages.containsKey(kHairStyleAxis) &&
      axisImages.containsKey(kHairColorAxis);
  final normalAxes = [
    for (final axis in axisImages.keys)
      if (!bothHair || (axis != kHairStyleAxis && axis != kHairColorAxis))
        axis,
  ];

  if (normalAxes.isNotEmpty) {
    _compositeNormalLayers(base, [for (final a in normalAxes) axisImages[a]!],
        out);
  }
  if (bothHair) {
    _compositeHairPair(
      base,
      axisImages[kHairStyleAxis]!,
      axisImages[kHairColorAxis]!,
      out,
    );
  }
  return RgbaImage(w, h, out);
}

/// Winner-take-all over [layers]: each pixel goes to the layer with
/// the largest blurred diff from [base], feathered over [out].
void _compositeNormalLayers(
  RgbaImage base,
  List<RgbaImage> layers,
  Uint8List out,
) {
  final w = base.width;
  final h = base.height;
  final diffs = [for (final layer in layers) _blurredDiff(base, layer, 5)];
  for (var i = 0; i < w * h; i++) {
    var best = 0;
    var bestDiff = diffs[0][i];
    for (var l = 1; l < layers.length; l++) {
      if (diffs[l][i] > bestDiff) {
        bestDiff = diffs[l][i];
        best = l;
      }
    }
    final alpha = _feather(bestDiff, _diffFloor, _diffFeather);
    if (alpha <= 0) continue;
    _blendPixel(out, layers[best].pixels, i, alpha);
  }
}

/// Hair style + colour: style silhouette, then tint, then any
/// unchanged-hair region straight from the colour bake.
void _compositeHairPair(
  RgbaImage base,
  RgbaImage style,
  RgbaImage color,
  Uint8List out,
) {
  final w = base.width;
  final h = base.height;
  final n = w * h;

  // Colour bake's hair mask and mean hair colour (the tint target).
  final colorMask = Float32List(n);
  var maskCount = 0;
  final colorMean = [0.0, 0.0, 0.0];
  for (var i = 0; i < n; i++) {
    if (_pixelDiff(base.pixels, color.pixels, i) > _hairMaskDiff) {
      colorMask[i] = 1;
      maskCount++;
      for (var c = 0; c < 3; c++) {
        colorMean[c] += color.pixels[i * 4 + c];
      }
    }
  }
  if (maskCount == 0) return;
  for (var c = 0; c < 3; c++) {
    colorMean[c] /= maskCount;
  }

  // The style bake may only paint near the hair region.
  final nearHair = _boxBlur(colorMask, w, h, 31);
  final styleDiff = _blurredDiff(base, style, 5);
  final styleAlpha = Float32List(n);
  for (var i = 0; i < n; i++) {
    final near = math.min(1.0, nearHair[i] * 5);
    styleAlpha[i] =
        _feather(styleDiff[i], _styleFloor, _styleFeather) * near;
    if (styleAlpha[i] > 0) {
      _blendPixel(out, style.pixels, i, styleAlpha[i]);
    }
  }

  // Tint hair-like style pixels to the colour bake's mean, keeping
  // the style bake's shading: scale each channel so the tinted
  // region's mean lands on the target mean.
  final tintAlpha = Float32List(n);
  final styleMean = [0.0, 0.0, 0.0];
  var tintCount = 0;
  for (var i = 0; i < n; i++) {
    if (styleAlpha[i] <= 0.5) continue;
    final r = style.pixels[i * 4];
    final g = style.pixels[i * 4 + 1];
    final b = style.pixels[i * 4 + 2];
    final lum = (r + g + b) / 3;
    final spread = math.max(r, math.max(g, b)) - math.min(r, math.min(g, b));
    // Hair in a style bake is dark and not backdrop-grey. Skin and
    // backdrop revealed by a shorter style stay untinted.
    if (lum < 140 && spread > 6) {
      tintAlpha[i] = styleAlpha[i];
      tintCount++;
      styleMean[0] += r;
      styleMean[1] += g;
      styleMean[2] += b;
    }
  }
  if (tintCount > 0) {
    final scale = [
      for (var c = 0; c < 3; c++)
        (colorMean[c] / math.max(styleMean[c] / tintCount, 1))
            .clamp(0.2, 4.0)
            .toDouble(),
    ];
    final smoothTint = _boxBlur(tintAlpha, w, h, 5);
    for (var i = 0; i < n; i++) {
      final a = math.min(tintAlpha[i], smoothTint[i] * 1.5);
      if (a <= 0) continue;
      for (var c = 0; c < 3; c++) {
        final tinted = (style.pixels[i * 4 + c] * scale[c]).clamp(0, 255);
        out[i * 4 + c] =
            (tinted * a + out[i * 4 + c] * (1 - a)).round();
      }
    }
  }

  // Hair the style change didn't touch takes the colour bake
  // directly.
  final colorDiff = _blurredDiff(base, color, 5);
  for (var i = 0; i < n; i++) {
    final a = _feather(colorDiff[i], _diffFloor, _diffFeather) *
        (1 - styleAlpha[i]);
    if (a > 0) _blendPixel(out, color.pixels, i, a);
  }
}

double _feather(double diff, double floor, double feather) =>
    ((diff - floor) / feather).clamp(0.0, 1.0).toDouble();

/// Max-channel absolute difference at pixel [i].
int _pixelDiff(Uint8List a, Uint8List b, int i) {
  var d = 0;
  for (var c = 0; c < 3; c++) {
    final delta = (a[i * 4 + c] - b[i * 4 + c]).abs();
    if (delta > d) d = delta;
  }
  return d;
}

void _blendPixel(Uint8List out, Uint8List src, int i, double alpha) {
  for (var c = 0; c < 3; c++) {
    out[i * 4 + c] =
        (src[i * 4 + c] * alpha + out[i * 4 + c] * (1 - alpha)).round();
  }
  out[i * 4 + 3] = 255;
}

/// Per-pixel diff of [layer] from [base], box-blurred with a
/// [kernel]x[kernel] window so coherent regions beat grain.
Float32List _blurredDiff(RgbaImage base, RgbaImage layer, int kernel) {
  final n = base.width * base.height;
  final diff = Float32List(n);
  for (var i = 0; i < n; i++) {
    diff[i] = _pixelDiff(base.pixels, layer.pixels, i).toDouble();
  }
  return _boxBlur(diff, base.width, base.height, kernel);
}

/// Box blur via integral image, edge-clamped.
Float32List _boxBlur(Float32List src, int w, int h, int kernel) {
  final r = kernel ~/ 2;
  // Integral image with a zero border.
  final integral = Float64List((w + 1) * (h + 1));
  for (var y = 0; y < h; y++) {
    var rowSum = 0.0;
    for (var x = 0; x < w; x++) {
      rowSum += src[y * w + x];
      integral[(y + 1) * (w + 1) + x + 1] =
          integral[y * (w + 1) + x + 1] + rowSum;
    }
  }
  double rectSum(int x0, int y0, int x1, int y1) {
    // Inclusive bounds, clamped to the image.
    final cx0 = x0.clamp(0, w - 1);
    final cy0 = y0.clamp(0, h - 1);
    final cx1 = x1.clamp(0, w - 1);
    final cy1 = y1.clamp(0, h - 1);
    return integral[(cy1 + 1) * (w + 1) + cx1 + 1] -
        integral[cy0 * (w + 1) + cx1 + 1] -
        integral[(cy1 + 1) * (w + 1) + cx0] +
        integral[cy0 * (w + 1) + cx0];
  }

  final out = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      // Edge-clamped window: replicate border pixels by counting
      // the clamped rect and dividing by the full kernel area after
      // adding the replicated strips' contribution approximately
      // via the clamped average. For mask/diff purposes the small
      // border bias is immaterial.
      final x0 = math.max(0, x - r);
      final x1 = math.min(w - 1, x + r);
      final y0 = math.max(0, y - r);
      final y1 = math.min(h - 1, y + r);
      out[y * w + x] =
          (rectSum(x0, y0, x1, y1) / ((x1 - x0 + 1) * (y1 - y0 + 1)))
              .toDouble();
    }
  }
  return out;
}
