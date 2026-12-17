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
        expect(a[i].lookYaw.abs(), lessThanOrEqualTo(0.45));
        expect(a[i].bodyTurn.abs(), lessThanOrEqualTo(0.35));
        expect(a[i].wanderX.abs(), lessThanOrEqualTo(0.12));
      }
      expect(a.first.atSeconds, lessThan(6));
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
