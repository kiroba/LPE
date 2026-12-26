// HaloRiggedStage — the Halo as a real rigged character on the
// stage (Kiro ruling, Dec 15, 2026: no baked pictures; clothing as
// parts that stay on, animation instead of a still).
//
// Ship base: George's low-poly masters (lowpoly-male-01 /
// lowpoly-female-01, ~1.0-1.1k triangles, 17-joint rig, rigid
// per-part weights, flat materials, rest pose = relaxed stand).
// The recipe drives the rig per axis — every chip tap lands
// visibly on the character and stacks with the rest:
//  - skin / shirt / pants / shoes / hair colour: material tints on
//    the parts wearing that category.
//  - hair style: part-visibility combos (cap / skirt / panel /
//    locks) per style.
//  - crown cosmetic: a gold ring parented to the head bone.
// Idle is procedural (no clips in the masters yet) but sized to
// read on a phone: breathing chest, head look-around, arm swing,
// pelvis bob — and a real stride while travelling: legs stepping
// in phase with distance travelled, settling to idle at rest
// (glide sent back Dec 20 + Dec 22, 2026). If Flutter GPU cannot
// run, [fallback] takes the panel — the Halo never blanks.
//
// Known limit: the glb ships as gzip+base64 text (assets/halo3d/)
// because the current push path is UTF-8 only. A real asset
// pipeline (.fsceneb / .omnimod packs) replaces that.
import 'dart:convert';
import 'dart:io' show GZipCodec;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'halo_appearance.dart';
import 'halo_autonomy.dart';

/// Axis palettes (sRGB hex). The masters' flat materials are tinted
/// to these; defaults match the shipped look in the notes.
const Map<String, Map<String, int>> _palettes = {
  'skin': {
    '1': 0xF2C9A4,
    '2': 0xE8B898,
    '3': 0xC98E64,
    '4': 0x9C6642,
    '5': 0x6F4527,
  },
  'shirt': {
    'blue': 0x3A5F9E,
    'forest': 0x2E6B4F,
    'rust': 0xB3542E,
    'plum': 0x6E3A6B,
    'charcoal': 0x3A3A40,
    'cream': 0xEFE3C8,
  },
  'pants': {
    'indigo': 0x2E3D66,
    'black': 0x222226,
    'khaki': 0xB8A276,
    'grey': 0x7A7E85,
    'olive': 0x5A6136,
  },
  'shoes': {
    'brown': 0x7A4A28,
    'black': 0x26221F,
    'white': 0xF2F2F2,
    'grey': 0x8A8F96,
    'red': 0xB03030,
  },
  'hairColor': {
    'black': 0x1C1712,
    'darkbrown': 0x3A2618,
    'brown': 0x6B4226,
    'auburn': 0x8A3B1E,
    'blonde': 0xD9B45C,
    'grey': 0xB9BDC2,
  },
};

/// Which parts wear each tintable category.
const Map<String, List<String>> _categoryParts = {
  'skin': [
    'head', 'neck', 'ear.L', 'ear.R', 'nose',
    'upperarm.L', 'upperarm.R', 'forearm.L', 'forearm.R',
    'hand.L', 'hand.R',
  ],
  'shirt': ['torso_upper', 'torso_lower', 'sleeve.L', 'sleeve.R'],
  'pants': ['hips', 'thigh.L', 'thigh.R', 'shin.L', 'shin.R'],
  'shoes': ['shoe.L', 'shoe.R'],
  'hairColor': [
    'hair_cap', 'hair_skirt', 'hair_panel', 'hair_lock.L', 'hair_lock.R',
    'brow.L', 'brow.R',
  ],
};

/// Hair style = which hair parts show.
const Map<String, List<String>> _hairStyles = {
  'short01': ['hair_cap'],
  'short02': ['hair_cap', 'hair_skirt'],
  'short03': ['hair_cap', 'hair_skirt'],
  'bob01': ['hair_cap', 'hair_skirt'],
  'long01': [
    'hair_cap', 'hair_skirt', 'hair_panel', 'hair_lock.L', 'hair_lock.R'
  ],
};

vm.Vector4 _linearColor(int srgb) {
  double channel(int v) => math.pow(v / 255.0, 2.2).toDouble();
  return vm.Vector4(
    channel((srgb >> 16) & 0xFF),
    channel((srgb >> 8) & 0xFF),
    channel(srgb & 0xFF),
    1,
  );
}

class HaloRiggedStage extends StatefulWidget {
  const HaloRiggedStage({
    super.key,
    required this.fallback,
    required this.appearance,
    this.crownEquipped = false,
    this.persona,
  });

  /// Shown while loading and if the 3D stage cannot run.
  final Widget fallback;

  /// The recipe driving the rig.
  final HaloAppearance appearance;

  /// Crown cosmetic equipped (head_socket_crown).
  final bool crownEquipped;

  /// Who this Halo is (read-only). Drives ruled autonomy v0;
  /// null = plain idle only.
  final HaloPersona? persona;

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

  Node? _model;
  final Map<String, (Node, vm.Quaternion)> _idleBones = {};
  Node? _pelvis;
  vm.Vector3? _pelvisRest;
  vm.Quaternion? _pelvisRestRotation;

  /// Real-stride state: phase advances by distance travelled
  /// (see stridePhaseAdvance), amount eases 0 at rest to 1 while
  /// travelling so the gait settles into the proved idle.
  double _stridePhase = 0;
  double _strideAmount = 0;
  Node? _crown;
  Node? _haloRing;
  HaloAutonomy? _autonomy;
  double _lookYaw = 0, _bodyTurn = 0, _wanderX = 0, _wanderZ = 0;
  double _lastT = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final b64 = await rootBundle.loadString(
          'assets/halo3d/lowpoly-${widget.appearance.baseModel}-01.glb.gz.b64');
      final bytes = GZipCodec().decode(base64Decode(b64.replaceAll('\n', '')));
      final model = await Node.fromGlbBytes(Uint8List.fromList(bytes));
      final scene = Scene()
        ..directionalLight = DirectionalLight(intensity: 3.0)
        ..add(model);
      _model = model;
      for (final bone in [
        'chest',
        'head',
        'upperarm.L',
        'upperarm.R',
        ...kStrideJoints,
      ]) {
        final node = _findJoint(model, bone);
        if (node != null) _idleBones[bone] = (node, node.rotation.clone());
      }
      _pelvis = _findJoint(model, 'pelvis');
      _pelvisRest = _pelvis?.position.clone();
      _pelvisRestRotation = _pelvis?.rotation.clone();
      _crown = _buildCrown(model);
      _haloRing = _buildHaloRing(model);
      _autonomy =
          widget.persona == null ? null : HaloAutonomy(widget.persona!);
      _applyRecipe();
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
      if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
        _poseIdle(); // reduced motion: one still, honest pose
      } else {
        _ticker = createTicker((elapsed) {
          _elapsed = elapsed;
          _poseIdle();
        })
          ..start();
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }


  /// Finds a rig joint by name. The masters name parts after their
  /// bones, so 'head' and 'upperarm.L' exist twice: as joints and
  /// as skinned mesh nodes hanging off the rig root at identity.
  /// getChildByName can return the mesh node — slice 3A parented
  /// the halo ring to it and the ring rendered at shin height on
  /// Kiro's phone (y=0.46 from the origin). Joints are the matches
  /// with no mesh; every same-named part node carries one.
  Node? _findJoint(Node model, String name) {
    Node? found;
    void walk(Node node) {
      if (found != null) return;
      if (node.name == name && node.mesh == null) {
        found = node;
        return;
      }
      for (final child in node.children) {
        walk(child);
      }
    }

    walk(model);
    return found;
  }

  /// Gold crown parented to the head bone so it rides the idle.
  /// Separate optional cosmetic — never confused with the halo ring:
  /// it sits ON the head, spiked; the ring floats above it.
  Node? _buildCrown(Node model) {
    final head = _findJoint(model, 'head');
    if (head == null) return null;
    final gold = PhysicallyBasedMaterial()
      ..baseColorFactor = _linearColor(0xE8B93C)
      ..emissiveFactor = _linearColor(0x8A6414)
      ..metallicFactor = 0.1
      ..roughnessFactor = 0.4;
    final crown = Node(
      name: 'crown',
      mesh: Mesh(
        CylinderGeometry(
          bottomRadius: 0.13,
          topRadius: 0.14,
          height: 0.11,
          radialSegments: 12,
          bottomCap: false,
          topCap: false,
        ),
        gold,
      ),
    );
    crown.position = vm.Vector3(0, 0.27, 0);
    crown.rotation = vm.Quaternion.axisAngle(vm.Vector3(1, 0, 0), 0.10);
    for (var i = 0; i < 6; i++) {
      final angle = i * math.pi / 3;
      final spike = Node(
        name: 'crown_spike_$i',
        mesh: Mesh(
          CylinderGeometry(
            bottomRadius: 0.028,
            topRadius: 0.0,
            height: 0.09,
            radialSegments: 6,
          ),
          gold,
        ),
      );
      spike.position =
          vm.Vector3(math.cos(angle) * 0.135, 0.09, math.sin(angle) * 0.135);
      crown.add(spike);
    }
    head.add(crown);
    return crown;
  }

  /// The halo ring: part of being a Halo, always present, never a
  /// cosmetic toggle. Canon: Halos only — sprites and enemies never
  /// have halos. Floats above the head (and above the crown when
  /// worn), parented to the head bone so it follows the idle
  /// look-around and bob without clipping hair.
  Node? _buildHaloRing(Node model) {
    final head = _findJoint(model, 'head');
    if (head == null) return null;
    final glow = UnlitMaterial()
      ..baseColorFactor = vm.Vector4(1.5, 1.15, 0.45, 1);
    final ring = Node(
      name: 'halo_ring',
      mesh: Mesh(
        TorusGeometry(
          radius: 0.16,
          tubeRadius: 0.014,
          radialSegments: 40,
          tubularSegments: 12,
        ),
        glow,
      ),
    );
    ring.position = vm.Vector3(0, kHaloRingAboveHeadJoint, 0);
    ring.rotation = vm.Quaternion.axisAngle(vm.Vector3(1, 0, 0), 0.18);
    head.add(ring);
    return ring;
  }

  /// Every axis lands on the rig, stacked.
  void _applyRecipe() {
    final model = _model;
    if (model == null) return;
    final a = widget.appearance;
    final values = {
      'skin': '${a.skinTone}',
      'shirt': a.shirt,
      'pants': a.pants,
      'shoes': a.shoes,
      'hairColor': a.hairColor,
    };
    values.forEach((axis, value) {
      final hex = _palettes[axis]?[value];
      if (hex == null) return;
      final color = _linearColor(hex);
      for (final part in _categoryParts[axis]!) {
        final node = model.getChildByName(part);
        final mesh = node?.mesh;
        if (mesh == null) continue;
        for (final primitive in mesh.primitives) {
          final material = primitive.material;
          if (material is PhysicallyBasedMaterial) {
            material.baseColorFactor = color.clone();
          }
        }
      }
    });
    final showing = _hairStyles[a.hairStyle] ?? _hairStyles['short01']!;
    for (final part in [
      'hair_cap', 'hair_skirt', 'hair_panel', 'hair_lock.L', 'hair_lock.R'
    ]) {
      model.getChildByName(part)?.visible = showing.contains(part);
    }
    _crown?.visible = widget.crownEquipped;
  }

  @override
  void didUpdateWidget(HaloRiggedStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appearance.baseModel != widget.appearance.baseModel) {
      _ticker?.dispose();
      _ticker = null;
      _idleBones.clear();
      setState(() {
        _scene = null;
        _error = null;
      });
      _load();
    } else {
      // Only reseed autonomy when the persona actually changed —
      // a rebuild (e.g. the customize sheet toggling the stage
      // layout) must not reset wander/speech mid-life.
      final old = oldWidget.persona;
      final now = widget.persona;
      if (old?.handle != now?.handle ||
          old?.signName != now?.signName ||
          old?.ambientActivity != now?.ambientActivity) {
        _autonomy = now == null ? null : HaloAutonomy(now);
      }
      _applyRecipe();
    }
  }

  /// Procedural idle sized to read on a phone: breathing chest,
  /// head look-around, arm swing, pelvis bob. Authored clips
  /// replace this when they land.
  void _poseIdle() {
    final t = _elapsed.inMilliseconds / 1000.0;
    void sway(String bone, vm.Vector3 axis, double radians) {
      final entry = _idleBones[bone];
      if (entry == null) return;
      final (node, rest) = entry;
      node.rotation = rest * vm.Quaternion.axisAngle(axis, radians);
    }

    final breath = math.sin(t * 1.9);
    // Slight forward lean while striding, breathing always.
    sway('chest', vm.Vector3(1, 0, 0), breath * 0.07 + _strideAmount * 0.07);
    // Ruled autonomy v0: travel to the current choice's wander
    // target at a walking pace, turned to face the leg; ease the
    // head look target. Bounds live in halo_autonomy. (v0 eased
    // toward a ±0.12 m offset — invisible on Kiro's phone.)
    final choice = _autonomy?.choiceAt(t);
    double ease(double cur, double target) => cur + (target - cur) * 0.03;
    _lookYaw = ease(_lookYaw, choice?.lookYaw ?? math.sin(t * 0.8) * 0.28);
    // Shortest-arc ease so a heading change never spins the long way.
    final heading = choice?.bodyTurn ?? 0;
    var arc = (heading - _bodyTurn) % (2 * math.pi);
    if (arc > math.pi) arc -= 2 * math.pi;
    _bodyTurn += arc * 0.05;
    final dt = math.min(math.max(t - _lastT, 0.0), 0.1);
    _lastT = t;
    final dx = (choice?.wanderX ?? 0) - _wanderX;
    final dz = (choice?.wanderZ ?? 0) - _wanderZ;
    final dist = math.sqrt(dx * dx + dz * dz);
    const walkSpeed = 0.4; // metres/second across the stage
    final step = math.min(dist, walkSpeed * dt);
    if (dist > 0.001) {
      _wanderX += dx / dist * step;
      _wanderZ += dz / dist * step;
    }
    final walking = step > 0 && dist > 0.02;
    // Real stride: phase is driven by distance actually travelled
    // this frame, so stepping is synced to travel speed/direction
    // and stops when travel stops. Amount eases in/out so the
    // legs settle to the proved idle instead of snapping.
    _stridePhase += stridePhaseAdvance(step);
    final strideTarget = walking ? 1.0 : 0.0;
    _strideAmount +=
        (strideTarget - _strideAmount) * math.min(1.0, dt * 5);
    if (!walking && _strideAmount < 0.01) _strideAmount = 0;
    final stride = stridePose(phase: _stridePhase, amount: _strideAmount);
    sway('thigh.L', vm.Vector3(1, 0, 0), stride.thighL);
    sway('shin.L', vm.Vector3(1, 0, 0), stride.shinL);
    sway('foot.L', vm.Vector3(1, 0, 0), stride.footL);
    sway('thigh.R', vm.Vector3(1, 0, 0), stride.thighR);
    sway('shin.R', vm.Vector3(1, 0, 0), stride.shinR);
    sway('foot.R', vm.Vector3(1, 0, 0), stride.footR);
    sway('head', vm.Vector3(0, 1, 0), _lookYaw);
    final model = _model;
    if (model != null) {
      model.rotation =
          vm.Quaternion.axisAngle(vm.Vector3(0, 1, 0), _bodyTurn);
      model.position = vm.Vector3(_wanderX, 0, _wanderZ);
    }
    // Arms counter-swing against the same-side leg, in stride
    // phase; at rest they settle to the proved idle swing.
    final idleArmL = math.sin(t * 1.9) * 0.16;
    final idleArmR = math.sin(t * 1.9 + 0.5) * 0.16;
    final strideArm = math.sin(_stridePhase) * 0.40;
    sway(
        'upperarm.L',
        vm.Vector3(1, 0, 0),
        idleArmL * (1 - _strideAmount) - strideArm * _strideAmount);
    sway(
        'upperarm.R',
        vm.Vector3(1, 0, 0),
        idleArmR * (1 - _strideAmount) + strideArm * _strideAmount);
    final ring = _haloRing;
    if (ring != null) {
      ring.position =
          vm.Vector3(0, kHaloRingAboveHeadJoint + math.sin(t * 1.9 + 0.6) * 0.015, 0);
      ring.rotation = vm.Quaternion.axisAngle(
          vm.Vector3(1, 0, 0), 0.18 + math.sin(t * 0.8) * 0.05);
    }
    final pelvis = _pelvis;
    final rest = _pelvisRest;
    if (pelvis != null && rest != null) {
      // Two bobs per stride cycle, phase-locked to the legs;
      // breathing bob at rest.
      final strideBob =
          0.028 * (0.5 - 0.5 * math.cos(2 * _stridePhase));
      final bob = breath * 0.018 * (1 - _strideAmount) +
          strideBob * _strideAmount;
      pelvis.position = rest + vm.Vector3(0, bob, 0);
      final restRotation = _pelvisRestRotation;
      if (restRotation != null) {
        // Gentle side-to-side roll with each step.
        pelvis.rotation = restRotation *
            vm.Quaternion.axisAngle(
                vm.Vector3(0, 0, 1), math.sin(_stridePhase) * 0.05 * _strideAmount);
      }
    }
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
