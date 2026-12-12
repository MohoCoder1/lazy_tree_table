import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lazy_tree_table_example/main.dart';

void main() {
  testWidgets('demo loads, expands and reveals', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final api = FakeCategoryApi(latency: const Duration(milliseconds: 10));
    await tester.pumpWidget(DemoApp(api: api));
    await tester.pumpAndSettle();
    expect(find.text('Category 1'), findsOneWidget);
    expect(find.text('نام'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '3.1');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('3.1'), findsWidgets);
  });
}
