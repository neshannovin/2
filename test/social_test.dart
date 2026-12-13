import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shavix/core/store.dart';
import 'package:shavix/groups/social_hub.dart';

void main() {
  testWidgets('social hub (پاتوق) renders its three tabs offline', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    SocialHub.autoSync = false;
    for (final sz in const [Size(390, 844), Size(1280, 800)]) {
      tester.view.physicalSize = sz;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(const MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: SocialHub())));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.byType(Tab), findsNWidgets(3));
      await tester.tap(find.byType(Tab).last);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    }
    tester.view.reset();
  });
}
