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
      expect(a.length, greaterThanOrEqualTo(6));
      expect(a.length, b.length);
      for (var i = 0; i < a.length; i++) {
        expect(a[i].atSeconds, b[i].atSeconds);
        expect(a[i].lookYaw, b[i].lookYaw);
        expect(a[i].lookYaw.abs(), lessThanOrEqualTo(0.45));
        expect(a[i].bodyTurn.abs(), lessThanOrEqualTo(0.65));
        expect(a[i].wanderX.abs(), inInclusiveRange(0.45, 0.65));
      }
      expect(a.first.atSeconds, lessThan(4.5));
    });

    test('Kiro exact seed: readable edge wander, turn leads, holds', () {
      // @kiro.3531 / Sagittarius — the Dec 17 phone-proof identity.
      // Old schedule wandered max 0.076m: invisible. New must travel.
      final a = HaloAutonomy(HaloPersona.fromProfile(
              {'handle': 'kiro.3531'}, signName: 'Sagittarius'))
          .schedule();
      expect(a.first.atSeconds, inInclusiveRange(3.5, 4.5));
      for (var i = 0; i < a.length; i++) {
        expect(a[i].wanderX.abs(), greaterThanOrEqualTo(0.45));
        expect(a[i].bodyTurn.sign, a[i].wanderX.sign,
            reason: 'turn faces travel direction');
        if (i > 0) {
          expect(a[i].wanderX.sign, -a[i - 1].wanderX.sign,
              reason: 'alternates stage edges');
          expect(a[i].atSeconds - a[i - 1].atSeconds,
              greaterThanOrEqualTo(7.5),
              reason: 'travel plus hold before next choice');
        }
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
