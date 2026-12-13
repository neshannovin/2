import 'package:flutter/material.dart';
import 'uni_packs_a.dart';
import 'uni_packs_b.dart';
import 'uni_packs_c.dart';

// =====================================================================
//  Shavix 5.0 – «جهان‌های زنده» content
//   Every world (section) of the learning helix has:
//     • a WorldTheme   – sky, ground, terrain, what hangs in the sky
//     • 12 English words of that world (quizzes, duels, word rain)
//     • 15 Beauty      – living visual wonders drawn by world_scene.dart
//                        (each one is a real procedural effect «fx»)
//     • 10 WorldIdea   – unique activities of that world; every idea runs
//                        on one of the engines in world_play.dart
//   Plus 20 global features and 10 ways to meet / travel (kGlobalFeatures,
//   kSocialIdeas) shown in «راهنمای کهکشان».
//   The packs live in uni_packs_a.dart / uni_packs_b.dart.
// =====================================================================

class Beauty {
  final String emoji, fa, en, desc, fx;
  const Beauty(this.emoji, this.fa, this.en, this.desc, this.fx);
}

/// action = engine in world_play.dart:
///  open · quiz · listen · spell · say · write · capsule · pod · duel ·
///  focus · flag · fact · mission · beacon · travel · postcard · rain · ghost
class WorldIdea {
  final String emoji, fa, desc, action, arg;
  const WorldIdea(this.emoji, this.fa, this.desc, this.action, [this.arg = '']);
}

class WorldTheme {
  /// top → horizon
  final List<Color> sky;

  /// far → near ground layers
  final List<Color> ground;

  /// dunes · craters · ocean · clouds · lava · ice · lakes · station · nebula
  final String terrain;

  /// body ids drawn in the sky (first = big one)
  final List<String> skyBodies;
  final Color glow;
  final String ambientFa;
  const WorldTheme({required this.sky, required this.ground, required this.terrain, this.skyBodies = const [], required this.glow, required this.ambientFa});
}

class WWord {
  final String en, fa;
  const WWord(this.en, this.fa);
}

class WorldPack {
  final String id;
  final String greetingEn, greetingFa;
  final WorldTheme theme;
  final List<WWord> words;
  final List<Beauty> beauties;
  final List<WorldIdea> ideas;
  const WorldPack({required this.id, required this.greetingEn, required this.greetingFa, required this.theme, required this.words, required this.beauties, required this.ideas});
}

const Map<String, WorldPack> kPacks = {...kPacksA, ...kPacksB, ...kPacksC};

WorldPack packOf(String id) => kPacks[id] ?? kPacks['vocab']!;

// =====================================================================
//  20 global features & 10 ways to meet / travel (shown in the guide)
// =====================================================================
class FeatureInfo {
  final String emoji, fa, desc;
  const FeatureInfo(this.emoji, this.fa, this.desc);
}

const kGlobalFeatures = <FeatureInfo>[
  FeatureInfo('🧬', 'مارپیچ کهکشانی', 'همه‌ی بخش‌ها روی یک مارپیچ سه‌بعدی؛ با کشیدن انگشت می‌چرخد.'),
  FeatureInfo('🛬', 'فرود سینمایی', 'با انتخاب هر سیاره وارد جو آن می‌شوی و روی سطحش فرود می‌آیی.'),
  FeatureInfo('🏕️', 'کمپ‌های درس', 'هر سیاره ۶ کمپ دارد که با ردپای نورانی به هم وصل‌اند.'),
  FeatureInfo('✨', '۱۵ شگفتی در هر جهان', 'افکت‌های زنده: شفق، شهاب، طوفان، حلقه، فواره و…'),
  FeatureInfo('🧪', '۱۰ ایده‌ی ویژه در هر جهان', 'فعالیت‌های اختصاصی هر بخش که همه قابل اجرا هستند.'),
  FeatureInfo('🎯', 'مأموریت‌های روزانه', 'سه مأموریت تازه هر روز با پاداش XP.'),
  FeatureInfo('🏅', 'چالش‌های هفتگی', 'چالش‌های هفته با شمارش پیشرفت.'),
  FeatureInfo('🌠', 'رویدادهای کهکشان', 'هر شب ساعت ۲۱ یک رویداد در یکی از جهان‌ها: بارش شهابی و آزمون.'),
  FeatureInfo('☄️', 'دنباله‌دار واژه‌ی روز', 'دنباله‌داری که هر روز یک واژه می‌آورد؛ بزن تا بشنوی.'),
  FeatureInfo('⛽', 'سوخت روزانه', 'XP امروزت سوخت سفینه است و هدف روزانه را نشان می‌دهد.'),
  FeatureInfo('🌪️', 'آب‌وهوای یادگیری', 'جهانی که عقب مانده طوفانی می‌شود تا یادت بیفتد سراغش بروی.'),
  FeatureInfo('🌀', 'کرم‌چاله‌ها', 'میانبر بین جهان‌های مرتبط.'),
  FeatureInfo('🛂', 'گذرنامه‌ی کیهانی', 'مهر هر جهانی که به آن سفر کنی.'),
  FeatureInfo('🏳️', 'پرچم‌ها', 'با رسیدن به هر سطح در یک جهان پرچم بکار.'),
  FeatureInfo('💌', 'کپسول‌های زمان', 'نکته‌هایی که برای مسافران بعدی همان جهان می‌گذاری.'),
  FeatureInfo('🤖', 'همراه کوچک', 'یک ربات همراه که روی هر سیاره با تو می‌آید و نکته می‌دهد.'),
  FeatureInfo('🧘', 'حالت تمرکز', 'تایمر تمرکز با آسمان آرام.'),
  FeatureInfo('👻', 'مسابقه با شبح', 'با رکورد قبلی خودت مسابقه بده.'),
  FeatureInfo('🌧️', 'باران واژه', 'بازی واژه‌هایی که از آسمان می‌بارند.'),
  FeatureInfo('🖼️', 'کارت‌پستال', 'کارت پیشرفت هر جهان برای فرستادن به دوستان.'),
];

const kSocialIdeas = <FeatureInfo>[
  FeatureInfo('🟢', 'حضور زنده', 'روی هر سیاره می‌بینی چند نفر همین الان آن‌جا هستند و کنار کدام کمپ‌اند.'),
  FeatureInfo('🪪', 'کارت هم‌سفر', 'روی هر فضانورد بزن: نام، سطح، جهان و دکمه‌های ارتباط.'),
  FeatureInfo('📚', 'درخواست مطالعه با هم', 'دعوت به اتاق مطالعه‌ی مشترک با تایمر.'),
  FeatureInfo('💬', 'درخواست گفتگو', 'گفتگو فقط بعد از پذیرش طرف مقابل باز می‌شود؛ قابل گزارش و مسدودسازی.'),
  FeatureInfo('⚔️', 'دوئل', 'هر دو نفر همان ۷ سؤال را جواب می‌دهند و نتیجه مقایسه می‌شود.'),
  FeatureInfo('🏠', 'اتاق‌های مطالعه و تماشای گروهی', 'اتاق تا ۸ نفر با چت (اختیاری: فقط انگلیسی) و صندوق واژه‌ی مشترک.'),
  FeatureInfo('✋', 'فانوس سؤال', 'سؤالت را در فانوس جهان بنویس تا هم‌سفرها جواب بدهند.'),
  FeatureInfo('👋', 'دست تکان دادن', 'یک سلام سریع برای هم‌سفر؛ بدون نیاز به گفتگو.'),
  FeatureInfo('🚀', 'پرش به جهان دوست', 'دوستان پذیرفته‌شده در «صورت فلکی دوستان»؛ با یک ضربه به جهانی که هستند بپر.'),
  FeatureInfo('👑', 'فرماندار سیاره', 'بیشترین XP هفته در هر جهان (بین حاضران)؛ تاجش روی سیاره دیده می‌شود.'),
];
