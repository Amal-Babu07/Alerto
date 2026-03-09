import 'package:flutter_test/flutter_test.dart';

import 'package:alerto/main.dart';

void main() {
  testWidgets('Alerto app boots', (WidgetTester tester) async {
    await tester.pumpWidget(const AlertoApp());
    expect(find.text('Alerto'), findsWidgets);
  });
}
