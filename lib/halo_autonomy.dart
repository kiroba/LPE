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
// of its own — look targets, small turns/wander in the stage, idle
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

/// One autonomous choice at [atSeconds] into the stage session.
class HaloChoice {
  const HaloChoice({
    required this.atSeconds,
    required this.lookYaw,
    required this.bodyTurn,
    required this.wanderX,
    required this.idleVariant,
  });

  final double atSeconds;

  /// Head look target, radians, ruled bound ±0.45.
  final double lookYaw;

  /// Small body turn, radians, ruled bound ±0.35.
  final double bodyTurn;

  /// Small stage wander offset, metres, ruled bound ±0.12.
  final double wanderX;

  /// 0 breathe, 1 stretch, 2 sway — sign-weighted.
  final int idleVariant;
}

/// Deterministic ruled-autonomy schedule. Same seed, same choices.
class HaloAutonomy {
  HaloAutonomy(this.persona);

  final HaloPersona persona;

  /// Choices covering [seconds] of untapped stage time. First
  /// choice lands within 6s so a 60s watch always shows several.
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
    var t = 3.0 + rng.nextDouble() * 3.0;
    while (t < seconds) {
      final roll = rng.nextDouble();
      choices.add(HaloChoice(
        atSeconds: t,
        lookYaw: (rng.nextDouble() * 2 - 1) * 0.45,
        bodyTurn: (rng.nextDouble() * 2 - 1) * 0.35,
        wanderX: (rng.nextDouble() * 2 - 1) * 0.12,
        idleVariant: roll < stretchW ? 1 : (roll < stretchW + 0.3 ? 2 : 0),
      ));
      t += 5.0 + rng.nextDouble() * 6.0;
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
