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
}
