import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mi_musica_app/services/equalizer_model.dart';

EqDeviceProfile _profile(List<double> hz, {double min = -15, double max = 15}) =>
    EqDeviceProfile(centerHz: hz, minDb: min, maxDb: max);

const _refHz = [60.0, 230.0, 910.0, 3600.0, 14000.0];

void main() {
  group('EqDeviceProfile', () {
    test('valida maxDb > minDb y bandas no vacías', () {
      expect(EqDeviceProfile.tryCreate(centerHz: _refHz, minDb: 5, maxDb: 5), isNull);
      expect(EqDeviceProfile.tryCreate(centerHz: _refHz, minDb: 6, maxDb: 2), isNull);
      expect(EqDeviceProfile.tryCreate(centerHz: const [], minDb: -10, maxDb: 10), isNull);
      expect(EqDeviceProfile.tryCreate(centerHz: const [0, 100], minDb: -10, maxDb: 10), isNull);
      expect(
        EqDeviceProfile.tryCreate(centerHz: _refHz, minDb: -15, maxDb: 15),
        isNotNull,
      );
    });

    test('fromJson inválido devuelve null', () {
      expect(EqDeviceProfile.fromJson(null), isNull);
      expect(EqDeviceProfile.fromJson({'centerHz': [60], 'minDb': 3, 'maxDb': 1}), isNull);
      expect(EqDeviceProfile.fromJson('x'), isNull);
    });

    test('ida y vuelta JSON y igualdad', () {
      final p = _profile(_refHz);
      final back = EqDeviceProfile.fromJson(p.toJson());
      expect(back, equals(p));
      expect(back.hashCode, p.hashCode);
    });
  });

  group('gainsFor', () {
    test('Plano devuelve todo 0', () {
      final gains = EqualizerSettings.defaults.gainsFor(_profile(_refHz));
      expect(gains, everyElement(0.0));
      expect(gains.length, 5);
    });

    test('con bandas en los Hz de referencia coincide con la curva', () {
      final s = EqualizerSettings.defaults.copyWith(preset: EqPreset.rock);
      final gains = s.gainsFor(_profile(_refHz));
      expect(gains, [5.0, 3.0, -1.0, 3.0, 5.0]);
    });

    test('funciona con 10 bandas y mantiene extremos fuera de rango', () {
      final hz = [31.0, 62.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0];
      final s = EqualizerSettings.defaults.copyWith(preset: EqPreset.bassBoost);
      final gains = s.gainsFor(_profile(hz));
      expect(gains.length, 10);
      // 31 Hz está por debajo de 60 Hz: mantiene el valor del extremo (+6).
      expect(gains.first, 6.0);
      // 16 kHz está por encima de 14 kHz: mantiene el valor del extremo (0).
      expect(gains.last, 0.0);
    });

    test('limita al rango del dispositivo', () {
      final s = EqualizerSettings.defaults.copyWith(preset: EqPreset.bassBoost);
      final gains = s.gainsFor(_profile(_refHz, min: -3, max: 3));
      expect(gains.first, 3.0);
      expect(gains.every((g) => g >= -3 && g <= 3), isTrue);
    });

    test('interpola en escala logarítmica', () {
      final s = EqualizerSettings.defaults.copyWith(preset: EqPreset.bassBoost);
      // Punto medio geométrico entre 60 Hz (+6) y 230 Hz (+4).
      final mid = math.sqrt(60.0 * 230.0);
      final gains = s.gainsFor(_profile([mid]));
      expect(gains.single, closeTo(5.0, 1e-9));
    });

    test('Personalizado reproduce sus puntos', () {
      final s = EqualizerSettings.defaults.copyWith(
        preset: EqPreset.custom,
        customPoints: const [
          EqPoint(hz: 100, db: 2),
          EqPoint(hz: 1000, db: -4),
        ],
      );
      final gains = s.gainsFor(_profile([100, 1000]));
      expect(gains, [2.0, -4.0]);
    });

    test('Personalizado con puntos vacíos es curva plana', () {
      final s = EqualizerSettings.defaults.copyWith(preset: EqPreset.custom);
      expect(s.customPoints, isEmpty);
      expect(s.gainsFor(_profile(_refHz)), everyElement(0.0));
    });
  });

  group('edición de bandas', () {
    test('editar una banda partiendo de Rock conserva las demás', () {
      final profile = _profile(_refHz);
      final rock = EqualizerSettings.defaults.copyWith(preset: EqPreset.rock);
      final edited = rock.withBandEdited(profile, 2, 4.5);
      expect(edited.preset, EqPreset.custom);
      expect(edited.gainsFor(profile), [5.0, 3.0, 4.5, 3.0, 5.0]);
    });

    test('editar sobre Personalizado actualiza solo esa banda', () {
      final profile = _profile(_refHz);
      var s = EqualizerSettings.defaults.withBandEdited(profile, 0, 2);
      s = s.withBandEdited(profile, 4, -3);
      expect(s.gainsFor(profile), [2.0, 0.0, 0.0, 0.0, -3.0]);
    });

    test('índice fuera de rango no cambia nada', () {
      final profile = _profile(_refHz);
      final s = EqualizerSettings.defaults;
      expect(s.withBandEdited(profile, 9, 3), same(s));
    });
  });

  group('6 bandas visuales', () {
    double logInterp(double hz1, double db1, double hz2, double db2, double hz) {
      final t = (math.log(hz) - math.log(hz1)) / (math.log(hz2) - math.log(hz1));
      return db1 + (db2 - db1) * t;
    }

    test('las bandas estándar son 60, 150, 400, 1k, 2.4k y 15k Hz', () {
      expect(kEqVisualHz, [60.0, 150.0, 400.0, 1000.0, 2400.0, 15000.0]);
      for (var i = 1; i < kEqVisualHz.length; i++) {
        expect(kEqVisualHz[i], greaterThan(kEqVisualHz[i - 1]));
      }
    });

    test('Plano es 0 dB en las 6 bandas y Rock evalúa su curva', () {
      expect(EqualizerSettings.defaults.visualGains(), everyElement(0.0));
      final rock = EqualizerSettings.defaults.copyWith(preset: EqPreset.rock);
      final g = rock.visualGains();
      expect(g.length, 6);
      expect(g[0], 5.0); // 60 Hz: punto exacto de la curva
      expect(g[1], closeTo(3.64, 0.02)); // 150 Hz: entre 60 (+5) y 230 (+3)
      expect(g[2], closeTo(1.39, 0.02)); // 400 Hz: entre 230 (+3) y 910 (-1)
      expect(g[3], closeTo(-0.73, 0.02)); // 1 kHz: entre 910 (-1) y 3600 (+3)
      expect(g[4], closeTo(1.82, 0.02)); // 2.4 kHz
      expect(g[5], 5.0); // 15 kHz: por encima del último punto
    });

    test('snapEqDb usa pasos de 0.5 dB y respeta el rango', () {
      expect(snapEqDb(4.3, -12, 12), 4.5);
      expect(snapEqDb(4.2, -12, 12), 4.0);
      expect(snapEqDb(-0.2, -12, 12), -0.0);
      expect(snapEqDb(40, -12, 12), 12.0);
      expect(snapEqDb(-40, -12, 12), -12.0);
      expect(snapEqDb(double.nan, -12, 12), 0.0);
    });

    test('editar una banda sin perfil, partiendo de Rock, conserva las otras 5', () {
      final rock = EqualizerSettings.defaults.copyWith(preset: EqPreset.rock);
      final before = rock.visualGains();
      final edited = rock.withVisualBandEdited(3, 4.3);

      expect(edited.preset, EqPreset.custom);
      expect(edited.customPoints.map((p) => p.hz), kEqVisualHz);
      final after = edited.visualGains();
      expect(after[3], 4.5);
      for (final i in [0, 1, 2, 4, 5]) {
        expect(after[i], before[i], reason: 'banda $i debe conservarse');
      }
    });

    test('editar respeta el rango indicado', () {
      final s = EqualizerSettings.defaults.withVisualBandEdited(0, 99, minDb: -6, maxDb: 6);
      expect(s.visualGains(minDb: -6, maxDb: 6)[0], 6.0);
      // Rango inválido: no cambia nada.
      final same = EqualizerSettings.defaults;
      expect(same.withVisualBandEdited(0, 3, minDb: 2, maxDb: 2), same);
      expect(same.withVisualBandEdited(6, 3), same);
    });

    test('los 6 puntos se interpolan a las 5 bandas reales de Android', () {
      final rock = EqualizerSettings.defaults.copyWith(preset: EqPreset.rock);
      final edited = rock.withVisualBandEdited(3, 4.5);
      final g = edited.visualGains();
      final profile = _profile(_refHz); // 60, 230, 910, 3600, 14000 Hz; ±15 dB

      final real = edited.gainsFor(profile);
      expect(real.length, 5);
      expect(real[0], g[0]); // 60 Hz coincide con el primer nodo
      expect(real[1], closeTo(logInterp(150, g[1], 400, g[2], 230), 0.011));
      expect(real[2], closeTo(logInterp(400, g[2], 1000, g[3], 910), 0.011));
      expect(real[3], closeTo(logInterp(2400, g[4], 15000, g[5], 3600), 0.011));
      expect(real[4], closeTo(logInterp(2400, g[4], 15000, g[5], 14000), 0.011));
      expect(real.every((v) => v >= profile.minDb && v <= profile.maxDb), isTrue);
    });

    test('con un rango de dispositivo menor la ganancia se recorta', () {
      final s = EqualizerSettings.defaults.withVisualBandEdited(0, 12);
      final real = s.gainsFor(_profile(_refHz, min: -6, max: 6));
      expect(real.first, 6.0);
    });
  });

  group('serialización de EqualizerSettings', () {
    test('ida y vuelta conserva los datos', () {
      final s = EqualizerSettings(
        enabled: true,
        preset: EqPreset.custom,
        customPoints: const [EqPoint(hz: 60, db: 1.5)],
      );
      final back = EqualizerSettings.fromJson(s.toJson());
      expect(back.enabled, isTrue);
      expect(back.preset, EqPreset.custom);
      expect(back.customPoints, const [EqPoint(hz: 60, db: 1.5)]);
    });

    test('fromJson tolera null, claves ausentes y preset desconocido', () {
      for (final raw in <Object?>[null, 'x', <String, dynamic>{}]) {
        final s = EqualizerSettings.fromJson(raw);
        expect(s.enabled, isFalse);
        expect(s.preset, EqPreset.flat);
      }
      final unknown = EqualizerSettings.fromJson({'enabled': true, 'preset': 'nope'});
      expect(unknown.enabled, isTrue);
      expect(unknown.preset, EqPreset.flat);
    });

    test('fromJson descarta puntos inválidos', () {
      final s = EqualizerSettings.fromJson({
        'preset': 'custom',
        'customPoints': [
          {'hz': 100, 'db': 1},
          {'hz': -5, 'db': 1},
          {'hz': 'x', 'db': 1},
          'basura',
        ],
      });
      expect(s.customPoints, const [EqPoint(hz: 100, db: 1)]);
    });
  });
}
