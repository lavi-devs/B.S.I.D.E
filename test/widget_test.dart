import 'package:flutter_test/flutter_test.dart';
import 'package:mi_musica_app/main.dart';

void main() {
  testWidgets('App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const MiMusicaApp());
    expect(find.text('Reproductor Local - Base Lista'), findsOneWidget);
  });
}