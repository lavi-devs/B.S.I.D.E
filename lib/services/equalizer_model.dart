import 'dart:math' as math;

/// Modelo de ecualizador independiente de la plataforma (Dart puro).
///
/// Los presets se definen como curvas en frecuencias de referencia (Hz) y se
/// interpolan en escala logarítmica a las bandas reales del backend de audio
/// (Android hoy; un posible backend libmpv en Windows más adelante).

enum EqPreset { flat, bassBoost, vocal, rock, pop, electronic, custom }

/// Punto de una curva: ganancia [db] en la frecuencia [hz].
class EqPoint {
  final double hz;
  final double db;

  const EqPoint({required this.hz, required this.db});

  Map<String, dynamic> toJson() => {'hz': hz, 'db': db};

  /// Devuelve `null` si el valor no es un punto válido (hz > 0, números finitos).
  static EqPoint? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final hz = raw['hz'];
    final db = raw['db'];
    if (hz is! num || db is! num) return null;
    final hzD = hz.toDouble();
    final dbD = db.toDouble();
    if (!hzD.isFinite || !dbD.isFinite || hzD <= 0) return null;
    return EqPoint(hz: hzD, db: dbD);
  }

  @override
  bool operator ==(Object other) => other is EqPoint && other.hz == hz && other.db == db;

  @override
  int get hashCode => Object.hash(hz, db);
}

/// Bandas reales y rango de ganancia (dB) que expone el dispositivo.
class EqDeviceProfile {
  final List<double> centerHz;
  final double minDb;
  final double maxDb;

  EqDeviceProfile({
    required List<double> centerHz,
    required this.minDb,
    required this.maxDb,
  })  : centerHz = List.unmodifiable(centerHz),
        assert(centerHz.isNotEmpty),
        assert(maxDb > minDb);

  /// Crea un perfil validado: al menos una banda, frecuencias finitas > 0 y
  /// `maxDb > minDb`. Devuelve `null` si los datos no son válidos.
  static EqDeviceProfile? tryCreate({
    required List<double> centerHz,
    required double minDb,
    required double maxDb,
  }) {
    if (centerHz.isEmpty) return null;
    if (!minDb.isFinite || !maxDb.isFinite || maxDb <= minDb) return null;
    for (final hz in centerHz) {
      if (!hz.isFinite || hz <= 0) return null;
    }
    return EqDeviceProfile(centerHz: centerHz, minDb: minDb, maxDb: maxDb);
  }

  int get bandCount => centerHz.length;

  Map<String, dynamic> toJson() => {
        'centerHz': centerHz,
        'minDb': minDb,
        'maxDb': maxDb,
      };

  static EqDeviceProfile? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final rawHz = raw['centerHz'];
    final minDb = raw['minDb'];
    final maxDb = raw['maxDb'];
    if (rawHz is! List || minDb is! num || maxDb is! num) return null;
    final hz = <double>[];
    for (final v in rawHz) {
      if (v is! num) return null;
      hz.add(v.toDouble());
    }
    return tryCreate(centerHz: hz, minDb: minDb.toDouble(), maxDb: maxDb.toDouble());
  }

  @override
  bool operator ==(Object other) {
    if (other is! EqDeviceProfile) return false;
    if (other.minDb != minDb || other.maxDb != maxDb) return false;
    if (other.centerHz.length != centerHz.length) return false;
    for (var i = 0; i < centerHz.length; i++) {
      if (other.centerHz[i] != centerHz[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(minDb, maxDb, Object.hashAll(centerHz));
}

/// Las 6 bandas visuales estándar de la interfaz (Hz). Son independientes del
/// hardware: la curva se interpola después a las bandas reales del dispositivo.
const List<double> kEqVisualHz = [60, 150, 400, 1000, 2400, 15000];

/// Rango (± dB) que se usa mientras no se conoce el perfil real del dispositivo.
const double kEqDefaultRangeDb = 12.0;

/// Redondea [db] a pasos de 0,5 dB y lo limita a `[minDb, maxDb]`.
double snapEqDb(double db, double minDb, double maxDb) {
  final value = db.isFinite ? db : 0.0;
  final snapped = (value * 2).round() / 2.0;
  return snapped.clamp(minDb, maxDb).toDouble();
}

/// Curvas de referencia de los presets (Hz de referencia → dB).
const List<double> kEqReferenceHz = [60, 230, 910, 3600, 14000];

const Map<EqPreset, List<double>> _presetCurveDb = {
  EqPreset.flat: [0, 0, 0, 0, 0],
  EqPreset.bassBoost: [6, 4, 0, 0, 0],
  EqPreset.vocal: [-2, -1, 3, 4, 1],
  EqPreset.rock: [5, 3, -1, 3, 5],
  EqPreset.pop: [-1, 2, 4, 2, -1],
  EqPreset.electronic: [5, 2, 0, 2, 4],
};

List<EqPoint> _presetPoints(EqPreset preset) {
  final db = _presetCurveDb[preset];
  if (db == null) return const [];
  return [
    for (var i = 0; i < kEqReferenceHz.length; i++) EqPoint(hz: kEqReferenceHz[i], db: db[i]),
  ];
}

/// Interpola linealmente sobre log10(Hz). Fuera de los extremos mantiene el
/// valor del extremo. Sin puntos devuelve 0 (curva plana).
double interpolateDb(List<EqPoint> points, double hz) {
  if (points.isEmpty) return 0.0;
  final sorted = List<EqPoint>.of(points)..sort((a, b) => a.hz.compareTo(b.hz));
  if (hz <= sorted.first.hz) return sorted.first.db;
  if (hz >= sorted.last.hz) return sorted.last.db;
  for (var i = 1; i < sorted.length; i++) {
    final a = sorted[i - 1];
    final b = sorted[i];
    if (hz <= b.hz) {
      final span = math.log(b.hz) - math.log(a.hz);
      if (span <= 0) return b.db;
      final t = (math.log(hz) - math.log(a.hz)) / span;
      return a.db + (b.db - a.db) * t;
    }
  }
  return sorted.last.db;
}

/// Ajustes del ecualizador (activado, preset y curva personalizada).
class EqualizerSettings {
  final bool enabled;
  final EqPreset preset;
  final List<EqPoint> customPoints;

  EqualizerSettings({
    required this.enabled,
    required this.preset,
    List<EqPoint> customPoints = const [],
  }) : customPoints = List.unmodifiable(customPoints);

  static final EqualizerSettings defaults =
      EqualizerSettings(enabled: false, preset: EqPreset.flat);

  EqualizerSettings copyWith({
    bool? enabled,
    EqPreset? preset,
    List<EqPoint>? customPoints,
  }) {
    return EqualizerSettings(
      enabled: enabled ?? this.enabled,
      preset: preset ?? this.preset,
      customPoints: customPoints ?? this.customPoints,
    );
  }

  /// Puntos de la curva activa. Personalizado sin puntos equivale a plano.
  List<EqPoint> get activePoints =>
      preset == EqPreset.custom ? customPoints : _presetPoints(preset);

  /// Ganancia (dB) para cada banda del [profile], interpolada y limitada a su
  /// rango. Los valores se redondean a 0,01 dB para que el diff sea estable.
  List<double> gainsFor(EqDeviceProfile profile) {
    final points = activePoints;
    return [
      for (final hz in profile.centerHz)
        _clean(interpolateDb(points, hz), profile.minDb, profile.maxDb),
    ];
  }

  /// Ganancia (dB) de la curva activa en las 6 bandas visuales ([kEqVisualHz]),
  /// limitada a `[minDb, maxDb]`. No necesita el perfil del dispositivo.
  List<double> visualGains({
    double minDb = -kEqDefaultRangeDb,
    double maxDb = kEqDefaultRangeDb,
  }) {
    final points = activePoints;
    return [
      for (final hz in kEqVisualHz) _clean(interpolateDb(points, hz), minDb, maxDb),
    ];
  }

  /// Devuelve ajustes en modo Personalizado con la banda visual [index] a [db]
  /// (paso de 0,5 dB), conservando las otras 5 bandas de la curva actual.
  /// Funciona sin perfil de dispositivo: parte de la curva evaluada en los 6 Hz visuales.
  EqualizerSettings withVisualBandEdited(
    int index,
    double db, {
    double minDb = -kEqDefaultRangeDb,
    double maxDb = kEqDefaultRangeDb,
  }) {
    if (index < 0 || index >= kEqVisualHz.length || maxDb <= minDb) return this;
    final gains = visualGains(minDb: minDb, maxDb: maxDb);
    gains[index] = snapEqDb(db, minDb, maxDb);
    return copyWith(
      preset: EqPreset.custom,
      customPoints: [
        for (var i = 0; i < gains.length; i++) EqPoint(hz: kEqVisualHz[i], db: gains[i]),
      ],
    );
  }

  /// Devuelve ajustes en modo Personalizado con la banda [index] a [db],
  /// conservando el resto de bandas de la curva actual.
  EqualizerSettings withBandEdited(EqDeviceProfile profile, int index, double db) {
    if (index < 0 || index >= profile.bandCount) return this;
    final gains = gainsFor(profile);
    gains[index] = _clean(db, profile.minDb, profile.maxDb);
    return copyWith(
      preset: EqPreset.custom,
      customPoints: [
        for (var i = 0; i < gains.length; i++) EqPoint(hz: profile.centerHz[i], db: gains[i]),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'preset': preset.name,
        'customPoints': customPoints.map((p) => p.toJson()).toList(),
      };

  /// Tolerante: cualquier dato ausente o inválido cae en los valores por defecto.
  static EqualizerSettings fromJson(Object? raw) {
    if (raw is! Map) return defaults;
    final presetName = raw['preset']?.toString();
    var preset = EqPreset.flat;
    for (final p in EqPreset.values) {
      if (p.name == presetName) preset = p;
    }
    final points = <EqPoint>[];
    final rawPoints = raw['customPoints'];
    if (rawPoints is List) {
      for (final item in rawPoints) {
        final point = EqPoint.fromJson(item);
        if (point != null) points.add(point);
      }
    }
    return EqualizerSettings(
      enabled: raw['enabled'] == true,
      preset: preset,
      customPoints: points,
    );
  }

  static double _clean(double value, double minDb, double maxDb) {
    final clamped = value.clamp(minDb, maxDb).toDouble();
    return (clamped * 100).round() / 100.0;
  }
}
