import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:private_doc_assistant/src/ui/app.dart';
import 'package:private_doc_assistant/src/ui/format.dart';

void main() {
  testWidgets('startup error screen shows the error', (tester) async {
    await tester.pumpWidget(const StartupErrorApp(error: 'disk full'));
    expect(find.textContaining('disk full'), findsOneWidget);
    expect(find.byType(MaterialApp), findsOneWidget);
  });

  test('formatters', () {
    expect(formatBytes(1536), '1.5 KB');
    expect(formatBytes(806058240), '769 MB');
    expect(formatBytes(null), '-');
    expect(formatMs(1500), '1.50 s');
    expect(formatMs(12.34), '12.3 ms');
    expect(formatRate(14.26, 'tok/s'), '14.3 tok/s');
    expect(formatPercent(0.876), '88%');
  });
}
