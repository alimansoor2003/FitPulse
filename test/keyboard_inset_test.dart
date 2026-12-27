import 'package:fitpulse/core/widgets/keyboard_inset.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('clears the system bar, and only the keyboard once it is open',
      (WidgetTester tester) async {
    Future<double> gap({double bar = 0, double keyboard = 0}) async {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            viewPadding: EdgeInsets.only(bottom: bar),
            viewInsets: EdgeInsets.only(bottom: keyboard),
          ),
          child: const Align(
            alignment: Alignment.bottomCenter,
            child: KeyboardInset(child: SizedBox(key: Key('sheet'), height: 50)),
          ),
        ),
      );
      return 600 - tester.getBottomLeft(find.byKey(const Key('sheet'))).dy;
    }

    expect(await gap(), 16);
    expect(await gap(bar: 48), 64);
    // The keyboard height already includes the bar beneath it.
    expect(await gap(bar: 48, keyboard: 300), 316);
  });
}
