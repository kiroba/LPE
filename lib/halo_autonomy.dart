// Living Halo v0 (Dec 16 assignment, Kiro-approved 3B shape):
// persona read-only + ruled autonomy, honest and small. Pure Dart,
// no Flutter imports, so every rule is unit-testable.
//
// Persona: read from the existing LPE profile (handle, ambient
// activity) plus the phone-local sign. No new seed questions.
// Missing fields fall back plainly — the Halo is itself whether or
// not the profile has loaded.
//
// Autonomy v0: within ruled bounds the Halo makes visible choices
// of its own — look targets, stage-crossing wander legs it turns
// to face, idle
// variant selection weighted by sign. Deterministic: the same Halo
// identity seed always produces the same 60-second choice schedule,
// so behavior is reproducible in tests and on Kiro's phone. This is
// stage ambience, labeled as ambience — not roam, not severance,
// not disagreement. Those need OmniMind + the node (spec sketch in
// the slice report).
import 'dart:math';

/// Ring anchor: metres above the head JOINT. Head joint world Y is
/// 1.53 (male) / 1.461 (female) in the masters, so the ring floats
/// at ~1.99 / ~1.92 — above the head, never at the shins (the
/// Dec 16 phone-proof bug parented it to the head mesh node).
const double kHaloRingAboveHeadJoint = 0.46;
const Map<String, double> kHeadJointWorldY = {
  'male': 1.53,
  'female': 1.461,
};

/// Who this Halo is, read-only from existing profile data.
class HaloPersona {
  const HaloPersona({
    required this.handle,
    required this.signName,
    required this.ambientActivity,
  });

  final String handle;
  final String signName;
  final String ambientActivity;

  /// [profile] is the node profile map (may be null / partial).
  factory HaloPersona.fromProfile(
    Map<String, dynamic>? profile, {
    required String signName,
    String typedHandle = '',
  }) {
    String pick(String key) {
      final v = profile?[key];
      return v is String ? v.trim() : '';
    }

    var handle = pick('handle_display');
    if (handle.isEmpty) {
      final raw = pick('handle');
      if (raw.isNotEmpty) handle = raw.startsWith('@') ? raw : '@$raw';
    }
    if (handle.isEmpty && typedHandle.trim().isNotEmpty) {
      handle = '@${typedHandle.trim()}';
    }
    if (handle.isEmpty) handle = 'Your Halo';
    return HaloPersona(
      handle: handle,
      signName: signName,
      ambientActivity: pick('ambient_activity'),
    );
  }

  /// One greeting line in this Halo's voice shape.
  String get greeting {
    if (ambientActivity.isNotEmpty) {
      return '$signName sign, $ambientActivity. Standing by.';
    }
    return '$signName sign, standing by.';
  }

  /// Stable identity seed for autonomy determinism.
  int get seed {
    var h = 0x811c9dc5;
    for (final c in '$handle|$signName'.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0x7fffffff;
    }
    return h;
  }
}

/// Stage wander bounds, metres from stage centre. Sized so a leg
/// visibly crosses the framed stage (the v0 ±0.12 m X-only shuffle
/// was invisible on Kiro's phone, Dec 17 proof) without leaving
/// the camera frame: X ±0.55, Z ±0.30 (camera sits at -Z).
const double kWanderBoundX = 0.55;
const double kWanderBoundZ = 0.30;

/// Minimum travel per wander leg, metres. Every choice is a real
/// trip across the stage, never a shuffle in place.
const double kWanderMinLeg = 0.45;

/// One autonomous choice at [atSeconds] into the stage session.
class HaloChoice {
  const HaloChoice({
    required this.atSeconds,
    required this.lookYaw,
    required this.bodyTurn,
    required this.wanderX,
    required this.wanderZ,
    required this.idleVariant,
  });

  final double atSeconds;

  /// Head look target, radians, ruled bound ±0.45.
  final double lookYaw;

  /// Body heading while travelling to this choice's wander target,
  /// radians about Y. Model faces +Z at 0, so heading to a target
  /// offset (dx, dz) is atan2(dx, dz) — the Halo turns to face
  /// where it walks.
  final double bodyTurn;

  /// Wander target, metres from stage centre,
  /// |x| <= [kWanderBoundX], |z| <= [kWanderBoundZ], at least
  /// [kWanderMinLeg] from the previous target (or from centre
  /// for the first leg).
  final double wanderX;
  final double wanderZ;

  /// 0 breathe, 1 stretch, 2 sway — sign-weighted.
  final int idleVariant;
}

/// Deterministic ruled-autonomy schedule. Same seed, same choices.
class HaloAutonomy {
  HaloAutonomy(this.persona);

  final HaloPersona persona;

  /// Choices covering [seconds] of untapped stage time. First
  /// choice lands within 4s so the first wander leg is under way
  /// almost at once; a 60s watch shows several stage crossings.
  List<HaloChoice> schedule({double seconds = 60}) {
    final rng = Random(persona.seed);
    // Sign flavour: fire signs stretch more, water sway more —
    // weights only, bounds never change.
    final stretchW = switch (persona.signName.toLowerCase()) {
      'aries' || 'leo' || 'sagittarius' => 0.45,
      'cancer' || 'scorpio' || 'pisces' => 0.15,
      _ => 0.3,
    };
    final choices = <HaloChoice>[];
    var t = 2.0 + rng.nextDouble() * 2.0;
    // Previous wander target; the Halo starts at stage centre.
    var prevX = 0.0, prevZ = 0.0;
    while (t < seconds) {
      final roll = rng.nextDouble();
      // Pick a target a real leg away from the last one. Bounded
      // resampling keeps determinism; the stage is wide enough
      // that a far-enough point turns up within a few draws, and
      // the fallback keeps the farthest draw seen either way.
      var bestX = 0.0, bestZ = 0.0, bestDist = -1.0;
      for (var i = 0; i < 24 && bestDist < kWanderMinLeg; i++) {
        final x = (rng.nextDouble() * 2 - 1) * kWanderBoundX;
        final z = (rng.nextDouble() * 2 - 1) * kWanderBoundZ;
        final d = sqrt((x - prevX) * (x - prevX) + (z - prevZ) * (z - prevZ));
        if (d > bestDist) {
          bestDist = d;
          bestX = x;
          bestZ = z;
        }
      }
      choices.add(HaloChoice(
        atSeconds: t,
        lookYaw: (rng.nextDouble() * 2 - 1) * 0.45,
        bodyTurn: atan2(bestX - prevX, bestZ - prevZ),
        wanderX: bestX,
        wanderZ: bestZ,
        idleVariant: roll < stretchW ? 1 : (roll < stretchW + 0.3 ? 2 : 0),
      ));
      prevX = bestX;
      prevZ = bestZ;
      t += 6.0 + rng.nextDouble() * 5.0;
    }
    return choices;
  }

  /// The choice in force at [tSeconds] (latest at or before it).
  HaloChoice? choiceAt(double tSeconds, {double seconds = 600}) {
    HaloChoice? current;
    for (final c in schedule(seconds: seconds)) {
      if (c.atSeconds > tSeconds) break;
      current = c;
    }
    return current;
  }
}
