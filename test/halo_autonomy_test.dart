import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lpe/halo_autonomy.dart';

void main() {
  group('halo anchor', () {
    test('ring floats above the head on both bases, not at shins', () {
      for (final base in ['male', 'female']) {
        final ringY = kHeadJointWorldY[base]! + kHaloRingAboveHeadJoint;
        expect(ringY, greaterThan(1.8), reason: '$base ring above head');
        expect(kHaloRingAboveHeadJoint, greaterThan(0.3));
      }
    });
  });

  group('persona fallback', () {
    test('missing profile falls back plainly', () {
      final p = HaloPersona.fromProfile(null, signName: 'Aries');
      expect(p.handle, 'Your Halo');
      expect(p.greeting, contains('Aries'));
    });
    test('profile handle and ambient activity are read', () {
      final p = HaloPersona.fromProfile(
        {'handle': 'kiro.3531', 'ambient_activity': 'keeping watch'},
        signName: 'Leo',
      );
      expect(p.handle, '@kiro.3531');
      expect(p.greeting, contains('keeping watch'));
    });
    test('typed handle used when profile has none', () {
      final p = HaloPersona.fromProfile({}, signName: 'Leo', typedHandle: 'kiro');
      expect(p.handle, '@kiro');
    });
  });

  group('autonomy determinism', () {
    test('same identity, same 60s schedule, inside ruled bounds', () {
      final persona = HaloPersona.fromProfile(
          {'handle': 'kiro.3531'}, signName: 'Aries');
      final a = HaloAutonomy(persona).schedule();
      final b = HaloAutonomy(persona).schedule();
      expect(a.length, greaterThanOrEqualTo(5));
      expect(a.length, b.length);
      for (var i = 0; i < a.length; i++) {
        expect(a[i].atSeconds, b[i].atSeconds);
        expect(a[i].lookYaw, b[i].lookYaw);
        expect(a[i].wanderX, b[i].wanderX);
        expect(a[i].wanderZ, b[i].wanderZ);
        expect(a[i].lookYaw.abs(), lessThanOrEqualTo(0.45));
        expect(a[i].wanderX.abs(), lessThanOrEqualTo(kWanderBoundX));
        expect(a[i].wanderZ.abs(), lessThanOrEqualTo(kWanderBoundZ));
      }
      expect(a.first.atSeconds, lessThan(4));
    });
    test('every wander leg visibly crosses the stage, facing travel', () {
      // Regression pin for the Dec 17 phone proof: v0 wander was a
      // ±0.12 m shuffle and the Halo never visibly left centre.
      for (final sign in ['Aries', 'Sagittarius', 'Pisces', 'Gemini']) {
        final persona = HaloPersona.fromProfile(
            {'handle': 'kiro.3531'}, signName: sign);
        final choices = HaloAutonomy(persona).schedule();
        var prevX = 0.0, prevZ = 0.0;
        var totalTravel = 0.0;
        for (final c in choices) {
          final dx = c.wanderX - prevX, dz = c.wanderZ - prevZ;
          final leg = sqrt(dx * dx + dz * dz);
          expect(leg, greaterThanOrEqualTo(kWanderMinLeg),
              reason: '$sign leg at ${c.atSeconds}s travels $leg m');
          // Heading faces the leg: atan2(dx, dz), model faces +Z at 0.
          expect(c.bodyTurn, closeTo(atan2(dx, dz), 1e-9));
          totalTravel += leg;
          prevX = c.wanderX;
          prevZ = c.wanderZ;
        }
        // A 60s untapped watch sees metres of travel, not centimetres.
        expect(totalTravel, greaterThan(2.5), reason: sign);
        expect(choices.first.atSeconds, lessThan(4), reason: sign);
      }
    });
    test('different Halo, different schedule', () {
      final a = HaloAutonomy(HaloPersona.fromProfile(
              {'handle': 'kiro.3531'}, signName: 'Aries'))
          .schedule();
      final b = HaloAutonomy(HaloPersona.fromProfile(
              {'handle': 'other'}, signName: 'Pisces'))
          .schedule();
      expect(a.first.lookYaw, isNot(b.first.lookYaw));
    });
  });

  group('real stride (glide sent back Dec 20 + Dec 22)', () {
    test('legs step opposite each other, visibly separated', () {
      // Quarter cycle: left leg fully back, right fully forward.
      final pose = stridePose(phase: pi / 2, amount: 1);
      expect(pose.thighL, greaterThan(0.4));
      expect(pose.thighR, lessThan(-0.4));
      expect(pose.legSeparation, greaterThan(0.8),
          reason: 'separation must read on a phone, not shuffle');
      // Half a cycle later the legs have swapped.
      final swapped = stridePose(phase: pi / 2 + pi, amount: 1);
      expect(swapped.thighL, closeTo(pose.thighR, 1e-9));
      expect(swapped.thighR, closeTo(pose.thighL, 1e-9));
    });

    test('knee bends through swing, straightens in stance, never back', () {
      for (var i = 0; i < 64; i++) {
        final pose = stridePose(phase: i / 64 * 2 * pi, amount: 1);
        expect(pose.shinL, greaterThanOrEqualTo(0));
        expect(pose.shinR, greaterThanOrEqualTo(0));
      }
      // Left swing-through (phase pi): knee well bent.
      expect(stridePose(phase: pi, amount: 1).shinL, greaterThan(0.5));
      // Left mid-stance (phase 0): knee straight, foot planted.
      expect(stridePose(phase: 0, amount: 1).shinL, closeTo(0, 1e-9));
    });

    test('phase is driven by distance travelled, not time', () {
      expect(stridePhaseAdvance(0), 0,
          reason: 'no travel, no stepping in place');
      expect(stridePhaseAdvance(kStrideCycleLength), closeTo(2 * pi, 1e-9));
      // A typical wander leg is at least half a stride cycle:
      // the Halo visibly steps on every trip across the stage.
      expect(stridePhaseAdvance(kWanderMinLeg), greaterThan(pi / 2));
    });

    test('amount 0 is the proved idle rest pose exactly', () {
      for (final phase in [0.0, 1.3, pi, 4.2]) {
        final pose = stridePose(phase: phase, amount: 0);
        expect(pose.thighL, 0);
        expect(pose.shinL, 0);
        expect(pose.footL, 0);
        expect(pose.thighR, 0);
        expect(pose.shinR, 0);
        expect(pose.footR, 0);
      }
    });

    test('stride joints are the masters skin joints', () {
      expect(kStrideJoints,
          ['thigh.L', 'shin.L', 'foot.L', 'thigh.R', 'shin.R', 'foot.R']);
    });
  });
}
