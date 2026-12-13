# راهنمای افزودن سریال و کلیپ‌های جدید به «آموزش با سریال» در Shavix

این راهنما همه چیزهایی را دارد که برای اضافه کردن **قسمت، فصل یا سریال بعدی** لازم است. نتیجه کار دقیقاً با بخش «آموزش با سریال» در برنامه هماهنگ است.
برای این کار **نسخه جدید برنامه لازم نیست.** کافی است فایل‌ها را روی هاست بگذارید و یک سطر به `catalog.json` اضافه کنید.

---

## ۱) نقشه فایل‌ها روی هاست

```
https://media.shavix.xyz/series/
├── catalog.json                       ← فهرست همه سریال‌ها (برنامه اول این را می‌خواند)
└── <نام-سریال>/season-<N>/            ← مثال: big-bang-theory/season-5
    ├── index.json                     ← نشانی همه فایل‌های این مجموعه
    ├── data/all_clips.json            ← محتوای آموزشی همه کلیپ‌ها در یک فایل (پیشنهادی)
    ├── clip_01/
    │   ├── clip_01.mp4                ← H.264 + AAC، ابعاد 854×480، حدوداً ۶۰ ثانیه
    │   ├── clip_01_thumbnail.jpg
    │   ├── clip_01.json               ← محتوای آموزشی همین کلیپ (ساختار بخش ۳)
    │   ├── clip_01_en.srt / clip_01_en.vtt
    │   ├── clip_01_fa.srt / clip_01_fa.vtt
    │   ├── clip_01_fa_original.srt
    │   └── clip_01_bilingual_en_fa.srt
    ├── clip_02/ …
```

**ترتیب خواندن در برنامه:**
1. `catalog.json` ← سطر هر سریال
2. `index` (آدرس `index.json`) ← نشانی ویدیو، تصویر بندانگشتی و زیرنویس هر کلیپ
3. `data` (آدرس `all_clips.json`) ← متن، ترجمه، واژگان، گرامر و آزمون‌ها
   - اگر `all_clips.json` نباشد، برنامه فایل `clip_XX.json` هر کلیپ را جداگانه می‌خواند.

همه فایل‌ها روی دستگاه کاربر ذخیره می‌شوند و نسخه جدیدشان در پس‌زمینه گرفته می‌شود. فصل ۵ تئوری بیگ بنگ داخل خود برنامه هم هست (`assets/series/`)، پس حتی اگر سرور در دسترس نباشد متن‌ها و آزمون‌ها نمایش داده می‌شوند. فقط ویدیو اینترنت لازم دارد.

## ۲) ساختار `catalog.json`

```json
{
  "schema": "shavix-series-catalog-1",
  "updated": "2026-12-05",
  "series": [
    {
      "id": "big-bang-theory-s05",
      "title_en": "The Big Bang Theory",
      "title_fa": "تئوری بیگ بنگ",
      "season": 5,
      "episode_label": "فصل ۵ • قسمت ۱ — The Skank Reflex Analysis",
      "description_fa": "توضیح کوتاه برای کارت سریال",
      "level": "B1–B2",
      "accent": "American",
      "genre_fa": "کمدی موقعیت",
      "color": "#B8283B",
      "color2": "#1B2A4A",
      "index": "https://media.shavix.xyz/series/big-bang-theory/season-5/index.json",
      "data": "https://media.shavix.xyz/series/big-bang-theory/season-5/data/all_clips.json",
      "poster": "https://media.shavix.xyz/series/big-bang-theory/season-5/clip_03/clip_03_thumbnail.jpg"
    }
  ]
}
```

- `id` باید یکتا باشد. پیشرفت کاربر با همین شناسه ذخیره می‌شود، پس **بعداً عوضش نکنید.**
- `color` رنگ برچسب ژانر است و `color2` رنگ پس‌زمینه کارت و سربرگ.
- در نسخه فعلی سرور، `data` به `…/Data_and_Guide/data/all_clips.json` اشاره می‌کند. هر کدام از دو آدرس که روی هاست باشد کار می‌کند.

## ۳) ساختار `clip_XX.json` (هر کلیپ)

| فیلد | نوع | توضیح |
|---|---|---|
| `clip_id`، `number` | متن، عدد | `clip_07` و 7 |
| `title_en`، `title_fa` | متن | عنوان کوتاه و جذاب |
| `cefr_level` | متن | `A2`، `B1`، `B2`، … |
| `topics` | فهرست متن | موضوعات زبانی کلیپ |
| `content_warning_fa` | متن | با یکی از این کلمه‌ها **شروع شود:** «ندارد»، «کم»، «متوسط» یا «بالا» |
| `sensitivity` | 0 تا 3 | ۰ ندارد، ۱ کم، ۲ متوسط (هشدار قبل از پخش)، ۳ بزرگسالان (در «حالت خانواده» پنهان می‌شود) |
| `characters` | فهرست متن | نام شخصیت‌ها |
| `episode_start`، `episode_end`، `start_sec`، `end_sec`، `duration_sec` | | جایگاه کلیپ در قسمت اصلی |
| `speech_lines`، `word_count`، `words_per_minute` | عدد | آمار |
| `files` | شیء | نام فایل‌ها (`video`، `thumbnail`، `sub_en_srt` و …) |
| `scene_fa`، `summary_fa` | متن | صحنه و خلاصه |
| `transcript[]` | | `{line_id, start, end, en, en_display, fa, type}` که `type` یکی از `speech`، `sound` یا `song` است. زمان‌ها **نسبت به شروع همین کلیپ** هستند. |
| `vocabulary[]` | ۸ تا ۱۰ مورد | `{w, pos, ipa, fa, en, ex, line_id, start, end}`. `ex` باید جمله‌ای از خود کلیپ باشد و `line_id` همان جمله. |
| `expressions[]` | ۳ یا ۴ مورد | `{phrase, fa, note_fa, ex}` |
| `grammar[]` | ۱ تا ۳ مورد | `{title_fa, point_fa, examples[]}` |
| `culture_notes_fa[]` | ۱ تا ۴ مورد | |
| `exam.comprehension_mcq[]` | ۵ مورد | `{q_en, q_fa, options[4], answer(0..3), answer_letter, explain_fa}` |
| `exam.vocabulary_mcq[]` | ۳ مورد | `{q, options[4], answer, answer_letter}` |
| `exam.listening_cloze[]` | ۴ مورد | `{line_id, start, end, sentence, answer, full, fa}`. در `sentence` جای کلمه `_____` است. `answer` باید عیناً در `full` باشد و `start` و `end` همان زمان‌های آن جمله. |
| `exam.true_false[]` | ۳ مورد | `{s, answer(true/false), answer_text, fa}` |
| `exam.ordering` | ۱ مورد | `{instruction_en, instruction_fa, items[{label A..E, en}], answer "CABED"}`. هر `en` باید **عیناً** یک جمله از `transcript` باشد. |
| `exam.dictation[]` | ۲ مورد | `{line_id, start, end, answer, fa}`. `answer` باید **عیناً** همان جمله `transcript` باشد. |
| `exam.speaking`، `exam.writing` | | `{fa, en}` |

در برنامه هر کلیپ **۵ نشان** دارد:
- **تماشا:** دیدن ۹۰٪ کلیپ
- **واژگان:** تمام کردن کارت‌ها، جورچین یا بازی «بشنو و بنویس»
- **گفتار:** میانگین ۶۰٪ در سایه‌خوانی یا یک صحبت آزاد ۱۵ کلمه‌ای
- **نوشتن:** ثبت حداقل ۲ جمله و ۲۵ کلمه
- **آزمون:** نمره ۷۰٪

## ۴) ساخت قسمت بعدی، قدم به قدم

پیش‌نیاز: Python 3.9 یا بالاتر، `pip install numpy imageio-ffmpeg`، یا ffmpeg نصب‌شده روی سیستم.

**قدم ۱: برش و زیرنویس (خودکار)**
```
python tools/series/shavix_series.py cut --video S05E02.mkv --en S05E02_en.srt --fa-from-video --sync-en-to-fa ^
       --out out/bbt-s05e02 --clips 20 --end 1260 --show "The Big Bang Theory" --season 5 --episode 2
```
- اگر زیرنویس فارسی فایل جدا دارد، به‌جای `--fa-from-video` از `--fa S05E02_fa.srt` استفاده کنید.
- `--sync-en-to-fa` زیرنویس انگلیسی را با زمان‌بندی فارسی هماهنگ می‌کند. وقتی دو زیرنویس از دو نسخه متفاوت هستند (مثلاً HDTV و BluRay) لازم است.
- برای آزمایش اول، `--limit 2` بگذارید تا فقط دو کلیپ ساخته شود.
- خروجی برای هر کلیپ: ویدیو، تصویر، زیرنویس‌ها و یک `clip_XX.json` که `transcript` آن با انگلیسی و فارسی هم‌زمان پر شده است.

**قدم ۲: نوشتن محتوای آموزشی**
پوشه را همراه با «دستور» بخش ۵ به هوش مصنوعی بدهید (یا خودتان بنویسید) تا فیلدهای خالی پر شوند: عنوان، سطح، هشدار، صحنه، واژگان، گرامر و آزمون‌ها.

**قدم ۳: بررسی**
```
python tools/series/shavix_series.py check out/bbt-s05e02
```
تا وقتی «all clips valid ✅» نیامده، خطاها را برطرف کنید.

**قدم ۴: بسته‌بندی برای هاست**
```
python tools/series/shavix_series.py pack out/bbt-s05e02 --id big-bang-theory-s05e02 ^
       --title-en "The Big Bang Theory" --title-fa "تئوری بیگ بنگ" --season 5 ^
       --episode-label "فصل ۵ • قسمت ۲" --level "B1–B2" --genre-fa "کمدی موقعیت" ^
       --base-url https://media.shavix.xyz/series/big-bang-theory/season-5-e02 ^
       --catalog catalog.json
```
این دستور فایل‌های `index.json` و `data/all_clips.json` را می‌سازد و سطر سریال را به `catalog.json` اضافه یا به‌روز می‌کند. سطرهای قبلی حفظ می‌شوند.

**قدم ۵: آپلود**
- محتوای پوشه را در `base-url` بگذارید.
- `catalog.json` را در `https://media.shavix.xyz/series/catalog.json` قرار دهید.
- در برنامه، صفحه «سریال» را پایین بکشید یا از ⚙ گزینه «به‌روزرسانی از سرور» را بزنید.

> **نکته:** اگر می‌خواهید سریال جدید داخل خود برنامه هم بیاید (آفلاین)، `index.json` و `all_clips.json` را در `assets/series/<id>/` کپی کنید. مسیرشان را در `asset_index` و `asset_data` همان سطر `assets/series/catalog.json` بنویسید و پوشه را به بخش `assets` در `pubspec.yaml` اضافه کنید.

---

## ۵) «دستور» آماده برای تولید محتوای کلیپ‌های بعدی

متن زیر را **کامل** کپی کنید و همراه با فایل‌ها بفرستید. فایل‌ها می‌تواند فقط ویدیو و زیرنویس‌ها باشد، یا خروجی قدم ۱ (پوشه `out/...`).

```
دوست عزیزم، این قسمت از سریال «<نام سریال> — فصل <S> قسمت <E>» را همراه زیرنویس انگلیسی و فارسی (یا خروجی ابزار shavix_series.py cut)
برایت فرستادم. برای بخش «آموزش با سریال» اپلیکیشن Shavix (آموزش انگلیسی به فارسی‌زبانان) دقیقاً همان کاری را بکن که برای
تئوری بیگ بنگ فصل ۵ قسمت ۱ کردی:

۱) اگر کلیپ‌ها بریده نشده‌اند: قسمت را به <N> کلیپ حدوداً یک‌دقیقه‌ای (۵۰ تا ۸۰ ثانیه) در سکوت بین جمله‌ها ببُر تا هیچ جمله‌ای
   نصفه نماند؛ تیتراژ پایانی حذف شود؛ H.264/AAC، 854×480، faststart. زیرنویس انگلیسی را با زیرنویس فارسی/صدای فیلم هم‌زمان کن.
   برای هر کلیپ: clip_XX.mp4، clip_XX_thumbnail.jpg، clip_XX_en.srt/.vtt، clip_XX_fa.srt/.vtt (ترجمه آموزشی خط‌به‌خط)،
   clip_XX_fa_original.srt (زیرنویس فارسی اصلی بدون تبلیغ و نام مترجم)، clip_XX_bilingual_en_fa.srt.
   در SRT/VTT فارسی اول هر خط U+202B بگذار.
۲) برای هر کلیپ فایل clip_XX.json را دقیقاً با ساختار «SERIES_GUIDE_FA.md بخش ۳» بساز (همان کلیدها، همان نوع‌ها):
   - title_en / title_fa، cefr_level، topics، characters، scene_fa، summary_fa (با بررسی تصویری فریم‌ها؛ گوینده‌ها و مکان درست باشد)
   - content_warning_fa که با «ندارد / کم / متوسط / بالا» شروع شود + sensitivity (0..3)
   - transcript: هر خط انگلیسی با line_id، زمان نسبی، type (speech/sound/song) و ترجمه فارسی روان و دقیق
   - vocabulary: ۸–۱۰ واژه/عبارت با pos، IPA، معنی فارسی، تعریف انگلیسی، مثال از خود کلیپ + line_id/start/end همان جمله
   - expressions: ۳–۴ اصطلاح؛ grammar: ۱–۳ نکته به فارسی با مثال؛ culture_notes_fa: ۱–۴ نکته
   - exam: ۵ چهارگزینه‌ای درک مطلب (q_en + q_fa + explain_fa)، ۳ چهارگزینه‌ای واژگان، ۴ جای خالی شنیداری
     (sentence با _____ و answer که عیناً در جمله است)، ۳ درست/نادرست، ۱ مرتب‌سازی (۵ جمله عیناً از transcript با
     برچسب A..E و پاسخ مثل «CABED»)، ۲ دیکته (answer عیناً همان جمله transcript)، ۱ تمرین گفتاری و ۱ نوشتاری (fa + en)
۳) با «python shavix_series.py check» همه کلیپ‌ها را اعتبارسنجی کن تا خطا صفر شود.
۴) با «python shavix_series.py pack» فایل‌های index.json، data/all_clips.json و سطر catalog.json را بساز با:
   id = <شناسه یکتا مثل big-bang-theory-s05e02>، base_url = https://media.shavix.xyz/series/<مسیر>
۵) خروجی را به‌صورت زیپ‌های کوچک (هر کلیپ یک زیپ زیر ۱۵ مگابایت) + یک زیپ «data + index.json + catalog.json»
   تحویل بده و هشدارهای محتوایی هر کلیپ را در یک جدول خلاصه کن.
```

## ۶) چک‌لیست کیفیت

- [ ] هیچ جمله‌ای در مرز کلیپ‌ها نصفه نمانده است (پایان هر کلیپ در سکوت باشد).
- [ ] زیرنویس انگلیسی با دهان شخصیت‌ها هم‌زمان است. ۳ کلیپ را با چشم بررسی کنید.
- [ ] گوینده‌ها و مکان در `scene_fa` و `summary_fa` درست است (از روی فریم‌ها).
- [ ] `check` بدون خطاست.
- [ ] هشدار محتوا و `sensitivity` برای همه کلیپ‌ها پر شده است.
- [ ] `id` سریال یکتاست و `index`، `data` و `poster` در `catalog.json` باز می‌شوند (در مرورگر امتحان کنید).
- [ ] حق نشر استفاده آموزشی از ویدیو بررسی شده است.


---

## افزودن قسمت با «لینک مستقیم» (بدون برش و آپلود ویدیو)

از نسخه ۲.۷ هر صحنه می‌تواند بخشی از یک فایل کامل قسمت (mkv یا mp4) روی هر هاستی باشد. در all_clips.json برای هر کلیپ این فیلدها را بگذارید:

- `video_url`: لینک مستقیم فایل کامل قسمت
- `video_start` و `video_end`: ثانیه شروع و پایان صحنه در فایل کامل
- `thumbnail_url`: می‌تواند مسیر asset داخل برنامه باشد (مثلاً `assets/series/<id>/thumbs/clip_01.jpg`)

زمان‌های transcript نسبت به شروع صحنه است. پخش‌کننده خودش به `video_start` می‌رود و در `video_end` متوقف می‌شود. نمونه: `assets/series/big-bang-theory-s05e02` تا `e06`.

---

## نسخه ۲.۸: سریال «فرندز» و برچسب «تازه»

- فرندز فصل ۶، قسمت‌های ۱ تا ۳ (`friends-s06e01` تا `friends-s06e03`) به همان روش «لینک مستقیم» نسخه ۲.۷ اضافه شده‌اند. هر صحنه با `video_url` + `video_start`/`video_end` بخشی از فایل کامل قسمت را پخش می‌کند.
- قفسه سینما حالا سطرهای `catalog.json` را بر اساس `title_en` گروه‌بندی می‌کند؛ پس هر سریال یک قفسه جدا دارد.
- فیلد اختیاری `"new": true` در سطر catalog، برچسب «تازه ✨» را کنار نام سریال نشان می‌دهد.
- برای قرار دادن روی هاست: پوشه‌های `assets/series/friends-s06e0N/` را در `series/friends/season-6-e0N/` بگذارید (`index.json` در ریشه و `all_clips.json` در `data/`). اگر روی هاست نباشند، برنامه از نسخه داخلی استفاده می‌کند.
