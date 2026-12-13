import 'grammar_data.dart';

// v3: nine more grammar lessons (B1 → C1), each compared with Persian.
const kGrammarMore = <GLesson>[
  GLesson('g12', 'حال کامل در برابر گذشته ساده', 'Present Perfect vs Past Simple', '⏳', 2, [
    'گذشته ساده برای زمان مشخص و تمام‌شده: I saw him yesterday.',
    'حال کامل برای تجربه یا نتیجه‌ای که به «الان» وصل است، بدون زمان مشخص: I have seen that movie.',
    'کلمه‌های نشانه: yesterday, last year, ago ← گذشته ساده | ever, never, yet, already, just ← حال کامل',
    'فارسی «دیده‌ام» و «دیدم» را داریم، اما انگلیسی با کلمه زمان سخت‌گیرتر است.',
  ], [
    GExample('I have lived here for five years.', 'پنج سال است این‌جا زندگی می‌کنم.'),
    GExample('I lived in Shiraz in 2019.', 'در سال ۲۰۱۹ در شیراز زندگی می‌کردم.'),
    GExample('Have you ever been to Japan?', 'تا حالا ژاپن رفته‌ای؟'),
  ], 'خطای رایج: «I have seen him yesterday.» ← درست: I saw him yesterday.', [
    ['I ___ my keys. I can\'t find them anywhere.', 'have lost', 'lost', 'am losing'],
    ['She ___ to Paris last summer.', 'went', 'has gone', 'goes'],
    ['___ you ever tried sushi?', 'Have', 'Did', 'Are'],
    ['We ___ each other since 2015.', 'have known', 'knew', 'know'],
    ['They ___ the project two days ago.', 'finished', 'have finished', 'finish'],
  ]),
  GLesson('g13', 'شرطی نوع دوم (فرضی)', 'Second Conditional', '💭', 2, [
    'برای موقعیت غیرواقعی یا بعید در حال و آینده: If I had more time, I would travel.',
    'ساختار: If + گذشته ساده ، would + فعل ساده',
    'با I/he/she در شرطی معمولاً were می‌آید: If I were you, I would apologize.',
    'در فارسی می‌گوییم «اگر داشتم، می‌رفتم»؛ انگلیسی هم از گذشته برای «فرض» استفاده می‌کند.',
  ], [
    GExample('If I won the lottery, I would buy a house.', 'اگر لاتاری می‌بردم، خانه می‌خریدم.'),
    GExample('If I were you, I would take the job.', 'اگر جای تو بودم، آن کار را قبول می‌کردم.'),
    GExample('What would you do if you lost your phone?', 'اگر گوشی‌ات را گم می‌کردی چه می‌کردی؟'),
  ], 'خطای رایج: «If I would have money, I would…» ← در بخش if از would استفاده نکن.', [
    ['If I ___ rich, I would help everyone.', 'were', 'am', 'will be'],
    ['If she studied more, she ___ pass.', 'would', 'will', 'does'],
    ['What ___ you do if you saw a ghost?', 'would', 'will', 'did'],
    ['If we ___ a car, we would drive to the beach.', 'had', 'have', 'would have'],
    ['I would call him if I ___ his number.', 'knew', 'know', 'would know'],
  ]),
  GLesson('g14', 'مجهول (Passive Voice)', 'The Passive', '🔄', 2, [
    'وقتی انجام‌دهنده مهم نیست یا معلوم نیست: My phone was stolen.',
    'ساختار: be (در زمان مناسب) + قسمت سوم فعل',
    'اگر خواستی انجام‌دهنده را بگویی، از by استفاده کن: The book was written by Hafez.',
    'فارسی «شد/می‌شود» دارد؛ انگلیسی با be ساخته می‌شود: is made, was built, will be sent.',
  ], [
    GExample('English is spoken all over the world.', 'انگلیسی در سراسر دنیا صحبت می‌شود.'),
    GExample('The bridge was built in 1602.', 'این پل در سال ۱۶۰۲ ساخته شد.'),
    GExample('Your package will be delivered tomorrow.', 'بسته‌تان فردا تحویل داده می‌شود.'),
  ], 'خطای رایج: «The house built in 1990.» ← درست: The house was built in 1990.', [
    ['This car ___ in Germany.', 'was made', 'made', 'is making'],
    ['The results ___ next week.', 'will be announced', 'will announce', 'announced'],
    ['Coffee ___ in Brazil.', 'is grown', 'grows', 'is growing'],
    ['The window ___ by the kids yesterday.', 'was broken', 'broke', 'has broken'],
    ['Our flight ___ because of the storm.', 'was cancelled', 'cancelled', 'is cancel'],
  ]),
  GLesson('g15', 'نقل قول غیرمستقیم', 'Reported Speech', '🗨', 3, [
    'وقتی حرف کسی را نقل می‌کنی، معمولاً زمان یک قدم به عقب می‌رود: "I am tired." ← She said she was tired.',
    'will ← would | can ← could | have done ← had done',
    'سؤال در نقل قول، ترتیب خبری دارد: "Where do you live?" ← He asked where I lived.',
    'در فارسی زمان را عوض نمی‌کنیم («گفت خسته است»)؛ برای همین این مبحث برای ما ناآشناست.',
  ], [
    GExample('He said he would call me later.', 'گفت بعداً به من زنگ می‌زند.'),
    GExample('She told me she had finished the report.', 'به من گفت گزارش را تمام کرده.'),
    GExample('They asked if I could help them.', 'پرسیدند آیا می‌توانم کمکشان کنم.'),
  ], 'خطای رایج: «He asked me where do I live.» ← درست: He asked me where I lived.', [
    ['"I can swim." ← She said she ___ swim.', 'could', 'can', 'will'],
    ['"I will come." ← He said he ___ come.', 'would', 'will', 'comes'],
    ['He asked me where I ___.', 'worked', 'do work', 'did I work'],
    ['She ___ me that she was busy.', 'told', 'said', 'spoke'],
    ['"I have seen it." ← He said he ___ it.', 'had seen', 'has seen', 'saw it'],
  ]),
  GLesson('g16', 'فعل‌های دوکلمه‌ای پرکاربرد', 'Phrasal Verbs', '🧩', 2, [
    'فعل + حرف اضافه، معنی تازه می‌سازد: give up = دست کشیدن، look after = مراقبت کردن.',
    'در مکالمه آمریکایی، phrasal verbها از معادل رسمی‌شان رایج‌ترند: find out به‌جای discover.',
    'بعضی جداشدنی‌اند: turn the music down = turn down the music. اگر مفعول ضمیر باشد، حتماً وسط می‌آید: turn it down.',
    'روش یادگیری: هر phrasal verb را در یک جمله از سریال یا زندگی خودت حفظ کن.',
  ], [
    GExample('Don\'t give up! You can do it.', 'دست نکش! از پسش برمی‌آیی.'),
    GExample('I found out the truth yesterday.', 'دیروز حقیقت را فهمیدم.'),
    GExample('Can you pick me up at eight?', 'می‌توانی ساعت هشت دنبالم بیایی؟'),
  ], 'خطای رایج: «Turn down it.» ← درست: Turn it down.', [
    ['I need to ___ smoking.', 'give up', 'give in', 'give out'],
    ['Can you ___ my cat while I\'m away?', 'look after', 'look for', 'look up'],
    ['We ran ___ milk, so I went to the shop.', 'out of', 'into', 'over'],
    ['Please turn ___ the TV. It\'s too loud.', 'down', 'up', 'on'],
    ['I\'ll ___ you up at the airport.', 'pick', 'take', 'get'],
  ]),
  GLesson('g17', 'Used to و Would برای عادت گذشته', 'Used to / Would', '📼', 2, [
    'used to + فعل ساده برای عادت یا حالتی در گذشته که دیگر نیست: I used to live in Tehran.',
    'would برای کار تکراری گذشته (نه حالت): Every summer we would visit my grandma.',
    'be used to + ing یعنی «عادت داشتن» (کاملاً متفاوت!): I\'m used to waking up early.',
    'معادل فارسی: «قبلاً … می‌کردم».',
  ], [
    GExample('I used to hate vegetables, but now I love them.', 'قبلاً از سبزیجات بدم می‌آمد، اما حالا عاشقشانم.'),
    GExample('When I was a kid, my dad would read me stories.', 'بچه که بودم، پدرم برایم قصه می‌خواند.'),
    GExample('She is used to working at night.', 'او به کار در شب عادت دارد.'),
  ], 'خطای رایج: «I use to play football.» ← درست: I used to play football.', [
    ['I ___ smoke, but I quit.', 'used to', 'use to', 'am used to'],
    ['Did you ___ have long hair?', 'use to', 'used to', 'using to'],
    ['I\'m used to ___ in traffic.', 'driving', 'drive', 'drove'],
    ['We ___ play in the street every evening.', 'would', 'will', 'are'],
    ['There ___ be a cinema here.', 'used to', 'is used to', 'would to'],
  ]),
  GLesson('g18', 'جمله‌واره موصولی (who / which / that / whose)', 'Relative Clauses', '🔗', 2, [
    'برای توضیح اسم: The man who lives next door is a doctor.',
    'who ← انسان | which ← اشیا و حیوان | that ← هر دو (در جمله‌های بدون ویرگول) | whose ← مالکیت',
    'اگر who/which مفعول باشد، می‌شود حذفش کرد: The book (that) I bought is great.',
    'در فارسی همیشه «که» داریم؛ در انگلیسی ضمیر موصولی جای ضمیر اصلی را می‌گیرد (I bought it ✗).',
  ], [
    GExample('She is the teacher who helped me.', 'او معلمی است که به من کمک کرد.'),
    GExample('This is the phone which I told you about.', 'این همان گوشی است که درباره‌اش گفتم.'),
    GExample('I met a girl whose father is a pilot.', 'دختری را دیدم که پدرش خلبان است.'),
  ], 'خطای رایج: «The book that I bought it is good.» ← it اضافه است.', [
    ['The woman ___ called you is my aunt.', 'who', 'which', 'whose'],
    ['This is the laptop ___ I want.', 'that', 'who', 'whose'],
    ['He\'s the boy ___ dog bit me.', 'whose', 'who', 'which'],
    ['The city ___ I was born is small.', 'where', 'which', 'who'],
    ['Is this the bus ___ goes downtown?', 'that', 'who', 'whose'],
  ]),
  GLesson('g19', 'آرزو و پشیمانی: wish و If only', 'Wishes & Regrets', '🌠', 3, [
    'آرزو درباره حال: wish + گذشته ساده: I wish I had more free time.',
    'پشیمانی درباره گذشته: wish + had + قسمت سوم: I wish I had studied harder.',
    'ناراحتی از رفتار دیگران: wish + would: I wish you would stop texting while driving.',
    'فارسی «کاش» را دارد؛ فقط زمان فعل در انگلیسی یک قدم عقب‌تر می‌رود.',
  ], [
    GExample('I wish I could speak French.', 'کاش می‌توانستم فرانسوی حرف بزنم.'),
    GExample('If only I had listened to you!', 'کاش به حرفت گوش داده بودم!'),
    GExample('I wish it would stop raining.', 'کاش باران بند بیاید.'),
  ], 'خطای رایج: «I wish I have a car.» ← درست: I wish I had a car.', [
    ['I wish I ___ taller.', 'were', 'am', 'will be'],
    ['I wish I ___ that email. It was a mistake.', 'hadn\'t sent', 'didn\'t send', 'don\'t send'],
    ['I wish you ___ stop interrupting me.', 'would', 'will', 'do'],
    ['If only I ___ more money now!', 'had', 'have', 'would have'],
    ['She wishes she ___ drive.', 'could', 'can', 'will'],
  ]),
  GLesson('g20', 'وارونگی برای تأکید (سطح پیشرفته)', 'Inversion for Emphasis', '🎯', 4, [
    'در انگلیسی رسمی و سخنرانی، بعد از عبارت‌های منفی فعل کمکی قبل از فاعل می‌آید: Never have I seen such a view.',
    'عبارت‌های رایج: Never, Rarely, Not only… but also, No sooner… than, Hardly… when, Only then',
    'Not only is she smart, but she is also kind.',
    'در فارسی ترتیب واژه آزادتر است؛ در انگلیسی این ساختار نشانه سطح C1 است و در رایتینگ آیلتس امتیاز می‌گیرد.',
  ], [
    GExample('Rarely do we see such talent.', 'به‌ندرت چنین استعدادی می‌بینیم.'),
    GExample('No sooner had I arrived than it started to rain.', 'تازه رسیده بودم که باران گرفت.'),
    GExample('Only then did I understand the problem.', 'فقط آن موقع بود که مشکل را فهمیدم.'),
  ], 'خطای رایج: «Never I have seen…» ← درست: Never have I seen…', [
    ['Never ___ such a beautiful sunset.', 'have I seen', 'I have seen', 'I saw'],
    ['Not only ___ late, but he also forgot the tickets.', 'was he', 'he was', 'he is'],
    ['Rarely ___ she complain.', 'does', 'she does', 'is'],
    ['No sooner had we left ___ the phone rang.', 'than', 'when', 'then'],
    ['Only after the meeting ___ the truth.', 'did I learn', 'I learned', 'I did learn'],
  ]),
];
