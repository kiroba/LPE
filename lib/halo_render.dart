// HaloRenderView — shows the baked render of a HaloAppearance (spec §3
// P4). One master, baked renders, no real-time 3D (Render Rule, Nov 14).
//
// Framing: portrait shows the bust bake (Home tab — top half only,
// Slice 1); fullBody shows the three-quarter bake (Creator tab). The
// default look plays the baked idle loop (40 frames at 8 fps, a 5 s
// breathe/settle cycle, P2); on the Home tab the full-body idle frame
// is cropped to its top half so tab 1 still never shows a full body.
// Any non-default look is a still. One changed axis shows its bake
// untouched; two or more stack via the layered compositor
// (halo_layered_bake.dart), cached per recipe, so changes compose
// instead of reverting each other. Reduced motion
// (MediaQuery.disableAnimations) stills the loop on frame 1.
//
// If an asset fails to load, [fallback] (the code-drawn stage hero)
// takes the panel — a missing bake must never blank the Halo.
// widgets.dart, not material.dart: this file needs no Material
// widgets, and under the local 3.50 SDK every material.dart import
// adds a split-package deprecation info (the repo pins 3.47.9, where
// it does not exist — but new files keep the local analyze clean).
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';

import 'halo_appearance.dart';
import 'halo_layered_bake.dart';

enum HaloFraming { portrait, fullBody }

class HaloRenderView extends StatefulWidget {
  const HaloRenderView({
    super.key,
    required this.appearance,
    required this.framing,
    required this.crownEquipped,
    required this.fallback,
  });

  final HaloAppearance appearance;
  final HaloFraming framing;

  /// True when the profile's cosmetics carry head_socket_crown: the
  /// crown pack's sprite is overlaid at the head (see _crownPlacement).
  final bool crownEquipped;

  /// Shown in place of any render that fails to load.
  final Widget fallback;

  @override
  State<HaloRenderView> createState() => _HaloRenderViewState();
}

class _HaloRenderViewState extends State<HaloRenderView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5), // 40 frames at 8 fps
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(HaloRenderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appearance != widget.appearance) _syncAnimation();
  }

  void _syncAnimation() {
    final idle = resolveHaloDisplay(widget.appearance).isIdle;
    if (idle && !MediaQuery.of(context).disableAnimations) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else {
      _ctrl.stop();
      _ctrl.value = 0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Widget _imgError(BuildContext context, Object error, StackTrace? stack) =>
      Center(child: widget.fallback);

  @override
  Widget build(BuildContext context) {
    final display = resolveHaloDisplay(widget.appearance);
    // Portrait framing only applies to stills: the idle frames are
    // three-quarter full-body bakes, shown top-cropped instead.
    final portraitStill =
        widget.framing == HaloFraming.portrait && !display.isIdle;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final cropped =
            widget.framing == HaloFraming.portrait && display.isIdle;
        final h = cropped ? w * 0.66 : w;
        return ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(
            width: w,
            height: h,
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  width: w,
                  height: w,
                  child: _canvas(display, w, portraitStill),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _canvas(HaloDisplay display, double w, bool portraitStill) {
    final Widget img;
    if (display.isIdle) {
      img = AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final frame =
              (_ctrl.value * kHaloIdleFrames).floor().clamp(0, kHaloIdleFrames - 1) + 1;
          return Image.asset(
            haloIdleAsset(widget.appearance.baseModel, frame),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: _imgError,
          );
        },
      );
    } else if (display.isLayered) {
      img = _layeredImage(display, portraitStill);
    } else {
      img = Image.asset(
        haloStillAsset(display.stem!, portrait: portraitStill),
        fit: BoxFit.cover,
        errorBuilder: _imgError,
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        img,
        if (widget.crownEquipped) _crown(w, portraitStill),
      ],
    );
  }

  /// The layered still: the full recipe composited over the default
  /// bake. While it loads, the most recent single change's bake
  /// holds the panel (it is already in the asset cache from the
  /// chooser), then the composite swaps in. A load failure takes
  /// the same fallback as a missing bake.
  Widget _layeredImage(HaloDisplay display, bool portraitStill) {
    final appearance = widget.appearance;
    final placeholderAxis = appearance.changedOrder.firstWhere(
      display.layerAxes.contains,
      orElse: () => display.layerAxes.first,
    );
    return FutureBuilder<ui.Image>(
      future: _layeredBakeImage(appearance, display, portraitStill),
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: widget.fallback);
        final image = snapshot.data;
        if (image == null) {
          return Image.asset(
            haloStillAsset(haloVariantStem(appearance, placeholderAxis),
                portrait: portraitStill),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: _imgError,
          );
        }
        return RawImage(
          image: image,
          fit: BoxFit.cover,
          key: const Key('halo_render_layered'),
        );
      },
    );
  }

  /// The crown overlay. Placement was tuned by compositing the pack
  /// sprite over the bakes and reading the composites back (pipeline
  /// workspace, Nov 16): fractions of the square bake canvas —
  /// (centre x, band bottom y, width). The portrait bakes are FRONT
  /// views, so they take the pack's front sprite; the three-quarter
  /// bakes (and idle frames) take the three-quarter sprite. Both
  /// shipped sprites are pre-trimmed to their alpha bounding box, so
  /// the fractions describe the crown itself, not its canvas.
  Widget _crown(double w, bool portraitStill) {
    final (cx, band, widthFrac) =
        _crownPlacement(widget.appearance.baseModel, portraitStill);
    final cw = widthFrac * w;
    final ch = cw * 0.852; // trimmed sprite aspect (h/w), both views
    return Positioned(
      left: cx * w - cw / 2,
      top: band * w - ch,
      width: cw,
      height: ch,
      child: Image.asset(
        portraitStill
            ? 'assets/halo/crown_front.png'
            : 'assets/halo/crown_tq.png',
        key: const Key('halo_render_crown'),
        fit: BoxFit.fill,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }

  /// CROWN SANITY PASS (QoL item 5, Nov 22, 2026): placement varies
  /// only by model + framing — NOT per hairstyle — so the non-default
  /// hairstyle bakes were measured against the default-hair bakes to
  /// check that is safe. Method: silhouette head-top / head-centre
  /// extraction over the 512×512 bake JPEGs (background-differenced,
  /// centre band). Findings:
  ///   portrait head-top: default-hair 0.176 (male) / 0.174 (female);
  ///     short02 0.168, short03 0.168 (male); bob01 0.180, short01
  ///     0.180 (female) — worst delta 0.008 ≈ 4 px.
  ///   three-quarter head-top: default-hair 0.062 / 0.061; variants
  ///     0.059–0.062 — worst delta 0.003 ≈ 1.5 px.
  ///   head centre-x: portrait 0.476–0.498 vs placed 0.500; tq
  ///     0.515–0.521 (hair-top sliver) vs placed 0.504 / 0.475.
  ///   sprite aspect: code uses 0.852; crown_front.png measures
  ///     0.853, crown_tq.png 0.851.
  /// All deltas are inside the crown's own width (0.30–0.37 of canvas
  /// in portrait), so the per-model placement below already sits
  /// correctly on every non-default hairstyle. NO offset change was
  /// made — inventing one would move a tuned placement off measured
  /// evidence. Re-check if new hairstyle bakes land.
  (double, double, double) _crownPlacement(String model, bool portrait) {
    if (portrait) {
      return model == 'female' ? (0.500, 0.355, 0.303) : (0.500, 0.328, 0.371);
    }
    return model == 'female' ? (0.475, 0.105, 0.121) : (0.504, 0.113, 0.125);
  }
}

/// Composited layered bakes, cached per recipe + framing so tab
/// switches and rebuilds never recomposite. Bounded in practice by
/// the looks a person actually tries in a session; each entry is
/// one 512x512 image.
final Map<String, Future<ui.Image>> _layeredCache = {};

Future<ui.Image> _layeredBakeImage(
  HaloAppearance appearance,
  HaloDisplay display,
  bool portrait,
) {
  final key = '${appearance.encode()}|${portrait ? 'portrait' : 'full'}';
  return _layeredCache.putIfAbsent(key, () async {
    final base = await _loadBakePixels(
        haloStillAsset(haloDefaultStem(appearance.baseModel),
            portrait: portrait));
    final axisImages = <String, RgbaImage>{};
    for (final axis in display.layerAxes) {
      axisImages[axis] = await _loadBakePixels(haloStillAsset(
          haloVariantStem(appearance, axis),
          portrait: portrait));
    }
    final composited = compositeLayeredBake(base, axisImages);
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      composited.pixels,
      composited.width,
      composited.height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  });
}

/// Loads one bake asset as raw RGBA pixels for the compositor.
Future<RgbaImage> _loadBakePixels(String asset) async {
  final data = await rootBundle.load(asset);
  final codec =
      await ui.instantiateImageCodec(data.buffer.asUint8List());
  final frame = await codec.getNextFrame();
  final bytes =
      await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (bytes == null) {
    throw StateError('Could not decode bake asset $asset');
  }
  return RgbaImage(
    frame.image.width,
    frame.image.height,
    Uint8List.fromList(bytes.buffer.asUint8List()),
  );
}
