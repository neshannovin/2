// =====================================================================
//  Shavix v3 – «نقش‌آفرینی حرفه‌ای»: 40 real-life conversations.
//  Every scene: a briefing (setting, your role, mission), key phrases and
//  6 turns. In each turn the partner speaks; the learner answers (voice or
//  typing). [RpLine.alts] are other natural answers that are also accepted.
//  Partners throw curveballs (overweight bag, wrong order, a tricky
//  interview question …) exactly like real conversations do.
// =====================================================================
import 'roleplay_p1.dart';
import 'roleplay_p2.dart';
import 'roleplay_p3.dart';
import 'roleplay_p4.dart';

class RpLine {
  final String them, themFa; // what the partner says
  final String you, youFa; // a natural model answer
  final List<String> alts; // other accepted answers
  final String tipFa; // coaching tip shown after the turn
  const RpLine(this.them, this.themFa, this.you, this.youFa, {this.alts = const [], this.tipFa = ''});
}

class RpScene {
  final String id, cat, emoji, title, titleFa, level;
  final String settingFa, roleFa, partnerFa, goalFa;
  final List<List<String>> phrases; // [english, persian]
  final List<RpLine> lines;
  const RpScene(this.id, this.cat, this.emoji, this.title, this.titleFa, this.level, this.settingFa, this.roleFa, this.partnerFa, this.goalFa, this.phrases, this.lines);
}

/// [id, persian title, emoji, english title]
const kRpCats = <List<String>>[
  ['travel', 'سفر و فرودگاه', '✈️', 'Travel'],
  ['work', 'کار و حرفه', '💼', 'Work'],
  ['daily', 'زندگی روزمره', '☕', 'Daily life'],
  ['home', 'خانه و خدمات', '🏠', 'Home & services'],
  ['health', 'سلامت و اورژانس', '🩺', 'Health'],
  ['study', 'دانشگاه و مهاجرت تحصیلی', '🎓', 'Study abroad'],
  ['social', 'روابط و دوستی', '💬', 'Social life'],
  ['digital', 'دنیای دیجیتال امروز', '📱', 'Digital life'],
];

const kRoleplays = <RpScene>[...kRpTravelWork, ...kRpDailyHome, ...kRpHealthStudy, ...kRpSocialDigital];
