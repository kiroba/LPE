// HaloRiggedStage — the Halo as a real rigged character on the
// stage (Kiro ruling, Dec 15, 2026: no more baked pictures; clothing
// as parts that stay on, animation instead of a still, rigging set
// properly).
//
// Ship base (George's low-poly masters, Dec 15): lowpoly-male-01 /
// lowpoly-female-01, ~1.0-1.1k triangles, 17-joint rig
// (pelvis/spine/chest/neck/head, upperarm/forearm/hand .L/.R,
// thigh/shin/foot .L/.R), rigid per-part weights, flat materials,
// rest pose = relaxed stand. Rendered live with flutter_scene, a
// procedural idle sway on chest/head/arms (no animation clips yet),
// and part visibility so clothing and hair are geometry that sticks
// through the motion, not pixels. The CC0 MakeHuman master was the
// pipeline proof/fallback body and is no longer bundled.
//
// Known limits of this slice, plainly:
//  - The glb ships as gzip+base64 text (assets/halo3d/) because the
//    current push path is UTF-8 only. A real asset pipeline
//    (.fsceneb / .omnimod packs) replaces that.
//  - Idle is procedural bone sway until authored clips land.
// If Flutter GPU is unavailable, [fallback] (the baked stage) takes
// the panel — the Halo never blanks.
import 'dart:convert';
import 'dart:io' show GZipCodec;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

class HaloRiggedStage extends StatefulWidget {
  const HaloRiggedStage({
    super.key,
    required this.fallback,
    this.model = 'male',
    this.showHair = true,
    this.showSuit = true,
  });

  /// Base figure: 'male' or 'female' (the appearance model axis).
  final String model;

  /// Shown while loading and if the 3D stage cannot run.
  final Widget fallback;

  /// Part visibility: hair and suit are skinned meshes on the rig.
  final bool showHair;
  final bool showSuit;

  @override
  State<HaloRiggedStage> createState() => _HaloRiggedStageState();
}

class _HaloRiggedStageState extends State<HaloRiggedStage>
    with SingleTickerProviderStateMixin {
  Scene? _scene;
  PerspectiveCamera? _camera;
  Object? _error;
  Ticker? _ticker;
  Duration _elapsed = Duration.zero;

  /// Bones driven by the procedural idle, with their rest rotations.
  final Map<String, (Node, vm.Quaternion)> _idleBones = {};
  final List<Node> _hairNodes = [];
  final List<Node> _suitNodes = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final b64 =
          await rootBundle.loadString(
          'assets/halo3d/lowpoly-${widget.model}-01.glb.gz.b64');
      final bytes = GZipCodec().decode(base64Decode(b64.replaceAll('\n', '')));
      final model =
          await Node.fromGlbBytes(Uint8List.fromList(bytes));
      final scene = Scene()
        ..directionalLight = DirectionalLight(intensity: 3.0)
        ..add(model);
      for (final bone in ['chest', 'head', 'upperarm.L', 'upperarm.R']) {
        final node = model.getChildByName(bone);
        if (node != null) _idleBones[bone] = (node, node.rotation.clone());
      }
      for (final part in [
        'hair_cap', 'hair_skirt', 'hair_panel', 'hair_lock.L', 'hair_lock.R'
      ]) {
        final node = model.getChildByName(part);
        if (node != null) _hairNodes.add(node);
      }
      for (final part in [
        'torso_upper', 'torso_lower', 'sleeve.L', 'sleeve.R'
      ]) {
        final node = model.getChildByName(part);
        if (node != null) _suitNodes.add(node);
      }
      _applyParts();
      final bounds = model.combinedWorldBounds;
      if (!mounted) return;
      setState(() {
        _scene = scene;
        _camera = bounds == null
            ? PerspectiveCamera(
                position: vm.Vector3(0, 1.0, -3.2),
                target: vm.Vector3(0, 0.9, 0),
              )
            : PerspectiveCamera.framing(bounds, margin: 1.15);
      });
      _ticker = createTicker((elapsed) {
        _elapsed = elapsed;
        _poseIdle();
      })
        ..start();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _applyParts() {
    for (final node in _hairNodes) {
      node.visible = widget.showHair;
    }
    for (final node in _suitNodes) {
      node.visible = widget.showSuit;
    }
  }

  @override
  void didUpdateWidget(HaloRiggedStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model != widget.model) {
      _ticker?.dispose();
      _ticker = null;
      _idleBones.clear();
      _hairNodes.clear();
      _suitNodes.clear();
      setState(() {
        _scene = null;
        _error = null;
      });
      _load();
    } else {
      _applyParts();
    }
  }

  /// Procedural idle: gentle breathing sway so the character is
  /// never a still. Replaced by authored clips when they land.
  void _poseIdle() {
    final t = _elapsed.inMilliseconds / 1000.0;
    void sway(String bone, vm.Vector3 axis, double radians) {
      final entry = _idleBones[bone];
      if (entry == null) return;
      final (node, rest) = entry;
      node.rotation =
          rest * vm.Quaternion.axisAngle(axis, radians);
    }

    sway('chest', vm.Vector3(1, 0, 0), math.sin(t * 1.6) * 0.03);
    sway('head', vm.Vector3(0, 1, 0), math.sin(t * 0.7) * 0.12);
    sway('upperarm.L', vm.Vector3(1, 0, 0), math.sin(t * 1.6) * 0.05);
    sway('upperarm.R', vm.Vector3(1, 0, 0), math.sin(t * 1.6 + 0.4) * 0.05);
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scene = _scene;
    if (_error != null || scene == null) {
      return AspectRatio(aspectRatio: 1, child: widget.fallback);
    }
    return AspectRatio(
      aspectRatio: 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SceneView(
          scene,
          camera: _camera,
          errorBuilder: (context, error, retry) => widget.fallback,
        ),
      ),
    );
  }
}
