import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shavix/core/store.dart';
import 'package:shavix/cosmos/cosmos_data.dart';
import 'package:shavix/cosmos/kahkeshan_home.dart';
import 'package:shavix/cosmos/memory_sky.dart';
import 'package:shavix/cosmos/night_voyage.dart';
import 'package:shavix/cosmos/sky_engine.dart';
import 'package:shavix/data/vocab.dart';
import 'package:shavix/groups/dm.dart';

Widget _app(Widget w) => MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: w));

Future<void> _frames(WidgetTester t, [int n = 30]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.init();
    Cosmos.load();
  });

  testWidgets('sky data: stars, constellations, mood and voyage plan', (tester) async {
    await tester.runAsync(() => Vocab.load());
    final d = SkyData.build();
    expect(d.consts, isNotEmpty);
    expect(d.all.length, greaterThan(3));
    final plan = planVoyage();
    expect(plan.length, 3);
    expect(plan.map((e) => e.kind).toSet().length, 3);
    expect(SkyData.dayLabel(Store.today(), Store.today()), isNotEmpty);
    expect(Dm.pair('b', 'a'), 'a__b');
    expect(Dm.preview({'kind': 'word', 'data': {'en': 'apple', 'fa': 'سیب'}}), isNotEmpty);
    final v = SkySound.voices();
    expect(v, isNotEmpty);
    expect(Vocab.books, isNotEmpty);
  });

  testWidgets('home shows the glass rail, buddy and opens the new pages', (tester) async {
    for (final sz in const [Size(390, 844), Size(1280, 800)]) {
      tester.view.physicalSize = sz;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(_app(KahkeshanHome(goTab: (_) {})));
      await _frames(tester, 10);
      expect(find.byType(GlassButton), findsNWidgets(3));
      expect(find.byType(SkyBuddy), findsOneWidget);
      await tester.tap(find.byTooltip('آسمان حافظه'));
      await _frames(tester, 40);
      expect(find.byType(MemorySkyPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 8));
    }
    tester.view.reset();
  });

  testWidgets('memory sky renders, time-box slider works', (tester) async {
    for (final sz in const [Size(390, 844), Size(1280, 800)]) {
      tester.view.physicalSize = sz;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(_app(const MemorySkyPage()));
      await _frames(tester, 40);
      expect(find.byType(Slider), findsWidgets);
      await tester.drag(find.byType(Slider).first, const Offset(-200, 0));
      await _frames(tester, 10);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 8));
    }
    tester.view.reset();
  });

  testWidgets('night voyage renders its three stations', (tester) async {
    for (final sz in const [Size(390, 844), Size(1280, 800)]) {
      tester.view.physicalSize = sz;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(_app(NightVoyagePage(goTab: (_) {})));
      await _frames(tester, 60);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 8));
    }
    tester.view.reset();
  });
}
