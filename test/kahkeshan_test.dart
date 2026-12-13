import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shavix/core/store.dart';
import 'package:shavix/cosmos/cosmos_data.dart';
import 'package:shavix/cosmos/kahkeshan_home.dart';

void main() {
  testWidgets('Kahkeshan home renders, selects a world and searches', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    Cosmos.load();
    var tab = -1;
    for (final sz in const [Size(390, 844), Size(1280, 800)]) {
      tester.view.physicalSize = sz;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(
        home: Directionality(textDirection: TextDirection.rtl, child: KahkeshanHome(goTab: (i) => tab = i)),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('مأموریت بعدی'), findsOneWidget);
      await tester.tap(find.text('دکتر لهجه').first);
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.textContaining('فرود در دکتر لهجه'), findsOneWidget);
      // drag to orbit + next world
      await tester.drag(find.byType(CustomPaint).first, const Offset(-120, 40));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('جهان بعدی'));
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.textContaining('فرود در'), findsOneWidget);
      // tap empty space far corner -> deselect
      await tester.tapAt(Offset(sz.width - 5, sz.height * 0.55));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      // search sheet
      await tester.tap(find.byTooltip('جستجوی جهان‌ها ( / )'));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.enterText(find.byType(TextField), 'Saturn');
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('سینما').last);
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.textContaining('فرود در سینما'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
    expect(tab, -1);
    tester.view.reset();
  });
}
