import 'package:flutter_test/flutter_test.dart';
import 'package:mi_musica_app/services/app_localizations.dart';
import 'package:mi_musica_app/services/app_settings_service.dart';

void main() {
  final tables = AppStrings.translationsForTest;
  final es = tables[AppLanguage.esEs]!;

  for (final lang in [AppLanguage.en, AppLanguage.de]) {
    test('${lang.name} tiene las mismas claves que es-ES', () {
      final other = tables[lang]!;
      final missing = es.keys.where((k) => !other.containsKey(k)).toList()..sort();
      final extra = other.keys.where((k) => !es.containsKey(k)).toList()..sort();
      expect(missing, isEmpty, reason: 'Faltan en ${lang.name}: $missing');
      expect(extra, isEmpty, reason: 'Sobran en ${lang.name} (no existen en es-ES): $extra');
    });
  }

  for (final lang in AppLanguage.values) {
    test('${lang.name} no tiene textos vacíos', () {
      final empty = tables[lang]!
          .entries
          .where((e) => e.value.trim().isEmpty)
          .map((e) => e.key)
          .toList();
      expect(empty, isEmpty);
    });
  }
}
