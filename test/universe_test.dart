import 'package:flutter_test/flutter_test.dart';
import 'package:shavix/cosmos/galaxy_map.dart';
import 'package:shavix/universe/uni_ideas.dart';
import 'package:shavix/universe/uni_state.dart';

// Shavix 5.0 – the living worlds must stay complete:
// every world has 15 wonders, 10 ideas, ≥ 12 words, valid engines and
// wormholes that lead to real worlds.
void main() {
  const engines = {'open', 'quiz', 'listen', 'spell', 'say', 'write', 'capsule', 'pod', 'duel', 'focus', 'flag', 'fact', 'mission', 'beacon', 'travel', 'postcard', 'rain', 'ghost'};

  test('every world of the galaxy has a pack', () {
    for (final w in kWorlds) {
      expect(kPacks.containsKey(w.id), isTrue, reason: 'missing pack for ${w.id}');
    }
    for (final id in kHelixOrder) {
      expect(worldById(id), isNotNull, reason: 'helix world $id');
    }
  });

  test('15 wonders, 10 ideas and 12 words per world', () {
    for (final p in kPacks.values) {
      expect(p.beauties.length, 15, reason: p.id);
      expect(p.ideas.length, 10, reason: p.id);
      expect(p.words.length, greaterThanOrEqualTo(12), reason: p.id);
      expect(p.theme.sky.length, 3, reason: p.id);
      expect(p.ideas.first.action, 'open', reason: '${p.id}: the first camp opens the section');
      for (final i in p.ideas) {
        expect(engines.contains(i.action), isTrue, reason: '${p.id}: ${i.action}');
        if (i.action == 'travel') expect(kPacks.containsKey(i.arg), isTrue, reason: '${p.id} → ${i.arg}');
        if (i.action == 'say') expect(i.arg.split('|').length, greaterThanOrEqualTo(3), reason: '${p.id}: say lines');
      }
    }
  });

  test('20 features and 10 social ideas', () {
    expect(kGlobalFeatures.length, 20);
    expect(kSocialIdeas.length, 10);
  });
}
