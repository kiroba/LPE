// HaloRiggedStage — the Halo as a real rigged character on the
// stage (Kiro ruling, Dec 15, 2026: no more baked pictures; clothing
// as parts that stay on, animation instead of a still, rigging set
// properly).
//
// Slice 1 proof: the CC0 MakeHuman master (game_engine rig, 53
// joints, skinned modular meshes — body / hair / suit / shoes /
// brows / eyes) rendered live with flutter_scene, a procedural idle
// sway on spine/head/arms (the master ships no animation clips yet),
// and part visibility so clothing and hair are geometry that sticks
// through the motion, not pixels.
//
// Known limits of this slice, plainly:
//  - The MakeHuman master is realistic-proportioned and ~39.5k
//    triangles. The Dec 6 ruling says Halos are low-poly anime,
//    never realistically human — so this master is the pipeline
//    proof and fallback, not the ship base. The low-poly anime base
//    replaces the asset, not this stage.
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
    this.showHair = true,
    this.showSuit = true,
  });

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
  Node? _hairNode;
  Node? _suitNode;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final b64 =
          await rootBundle.loadString('assets/halo3d/master.glb.gz.b64');
      final bytes = GZipCodec().decode(base64Decode(b64.replaceAll('\n', '')));
      final model =
          await Node.fromGlbBytes(Uint8List.fromList(bytes));
      final scene = Scene()
        ..directionalLight = DirectionalLight(intensity: 3.0)
        ..add(model);
      for (final bone in ['spine_02', 'head', 'upperarm_l', 'upperarm_r']) {
        final node = model.getChildByName(bone);
        if (node != null) _idleBones[bone] = (node, node.rotation.clone());
      }
      _hairNode = model.getChildByName('Human.short01');
      _suitNode = model.getChildByName('Human.male_casualsuit01');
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
    _hairNode?.visible = widget.showHair;
    _suitNode?.visible = widget.showSuit;
  }

  @override
  void didUpdateWidget(HaloRiggedStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _applyParts();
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

    sway('spine_02', vm.Vector3(1, 0, 0), math.sin(t * 1.6) * 0.03);
    sway('head', vm.Vector3(0, 1, 0), math.sin(t * 0.7) * 0.12);
    sway('upperarm_l', vm.Vector3(1, 0, 0), math.sin(t * 1.6) * 0.05);
    sway('upperarm_r', vm.Vector3(1, 0, 0), math.sin(t * 1.6 + 0.4) * 0.05);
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
