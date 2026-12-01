import 'package:finanztool/core/money/money.dart';
import 'package:finanztool/shared/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Kennzahl zeigt Betrag im deutschen Format', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: KeyFigure(label: 'Frei verfügbar', value: Money(123456))),
    ));
    expect(find.text('Frei verfügbar'), findsOneWidget);
    expect(find.text('1.234,56 €'), findsOneWidget);
  });

  testWidgets('Betragsfeld validiert Eingaben', (tester) async {
    final controller = TextEditingController(text: 'abc');
    final formKey = GlobalKey<FormState>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Form(key: formKey, child: MoneyField(controller: controller, label: 'Betrag')),
      ),
    ));
    expect(formKey.currentState!.validate(), isFalse);
    controller.text = '12,50';
    expect(formKey.currentState!.validate(), isTrue);
  });
}
