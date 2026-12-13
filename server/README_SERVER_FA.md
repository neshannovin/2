# Shavix 5.0 – راه‌اندازی سرور «جهان‌های زنده»

> **تغییر مهم نسخه ۵:** ورود با گوگل از اپ حذف شد (اندروید و ویندوز). ورود فقط با **ایمیل و رمز**، **ثبت‌نام با ایمیل و رمز** و **ورود مهمان** است.
> فایل `pb_hooks/shavix_google.pb.js` هم حذف شد. اگر روی سرور هنوز هست، آن را پاک کنید و PocketBase را دوباره اجرا کنید. بخش «۳) ورود بومی گوگل» در ادامه‌ی این سند دیگر لازم نیست. فقط قسمت «keystore ثابت و GitHub Secrets» برای امضای ثابت APK هنوز مفید است، چون بدون آن نصب نسخه‌ی تازه روی نسخه‌ی قبلی انجام نمی‌شود.

## فایل‌های تازه

```
server/
 ├─ pb_migrations/1766000000_shavix_worlds.js   ← ۶ مجموعه‌ی تازه
 └─ pb_hooks/
     ├─ shavix_worlds.pb.js                     ← مسیرها و قوانین جهان‌ها
     └─ shavix_lib.js                           ← تابع تازه‌ی newWorldRoom
```

## نصب

1. این سه فایل را در پوشه‌های هم‌نام سرور کپی کنید: `pb_migrations` و `pb_hooks`.
2. PocketBase را دوباره اجرا کنید. مهاجرت خودکار اجرا می‌شود و این مجموعه‌ها ساخته می‌شوند:
   - `world_presence`: حضور زنده‌ی هر کاربر (جهان و کمپ)
   - `world_requests`: درخواست گفتگو، مطالعه، دوئل، دست تکان دادن و دوستی
   - `world_rooms`: اتاق مطالعه، تماشای گروهی، تیم، گفتگوی دونفره و فانوس سؤال
   - `world_messages`: پیام‌های اتاق‌ها (بلادرنگ)
   - `world_notes`: کپسول‌های زمان
   - `world_reports`: گزارش‌ها (فقط مدیر می‌بیند)
3. آزمایش سریع با یک توکن کاربر:
   ```
   curl -s -H "Authorization: <TOKEN>" https://api.shavix.xyz/api/shavix/world/stats
   ```
   پاسخ باید `{"counts":{},"governors":{}}` یا مشابه آن باشد. اگر 404 گرفتید، یعنی فایل hook روی سرور نیست.

## مسیرها (همه نیاز به ورود دارند و هیچ‌وقت ایمیل برنمی‌گردانند)

| مسیر | کار |
|---|---|
| `POST /api/shavix/world/presence` | ضربان حضور (هر ۴۵ ثانیه). با `hidden:true` کاربر نامرئی می‌شود |
| `GET /api/shavix/world/here/{world}` | هم‌سفرهای ۳ دقیقه‌ی اخیر یک جهان |
| `GET /api/shavix/world/stats` | تعداد زنده‌ی هر جهان و «فرماندار» هفته |
| `POST /api/shavix/world/request` | درخواست تازه، با محدودیت ۱۵ درخواست باز و ۴۰ درخواست در ساعت |
| `POST /api/shavix/world/requests/{id}/respond` | پذیرش یا رد. پذیرش گفتگو اتاق دونفره می‌سازد و پذیرش مطالعه اتاق مشترک |
| `POST /api/shavix/world/requests/{id}/cancel` | لغو درخواست خودم |
| `POST /api/shavix/world/requests/{id}/score` | ثبت امتیاز دوئل |
| `POST /api/shavix/world/rooms` و `.../{id}/join`، `.../leave`، `.../chest` | اتاق‌ها و صندوق واژه‌ی مشترک |
| `POST /api/shavix/world/beacon/{world}` | اتاق «فانوس سؤال» هر جهان |
| `POST /api/shavix/world/notes` و `.../{id}/like` | کپسول زمان و پسندیدن |
| `POST /api/shavix/world/report` | گزارش کاربر. درخواست‌های باز او به گزارش‌دهنده هم رد می‌شود |

## ایمنی

- هر ارتباط یک‌به‌یک فقط بعد از **پذیرش** طرف مقابل باز می‌شود.
- گزارش و مسدودسازی در کارت هم‌سفر و روی هر پیام (با نگه داشتن انگشت) در دسترس است.
- کاربر مسدودشده در فهرست‌ها، پیام‌ها و درخواست‌ها دیده نمی‌شود. مسدودسازی فعلاً روی دستگاه کاربر ذخیره می‌شود.
- اتاق‌های «فقط انگلیسی» پیام‌هایی را که حروف فارسی دارند رد می‌کنند. هر کاربر هم حداکثر یک پیام در هر ۱.۵ ثانیه می‌تواند بفرستد.
- «حالت نامرئی» حضور کاربر را از سرور پاک می‌کند.
- پیشنهاد: گزارش‌ها را در پنل مدیر (مجموعه‌ی `world_reports`) مرتب بررسی کنید. اگر کاربران زیر سن قانونی دارید، گفتگوی دونفره را فقط برای اعضای یک کلاس فعال کنید یا کلاً ببندید. برای بستن کامل، در `shavix_worlds.pb.js` نوع `chat` را از فهرست مجاز حذف کنید.

---

# Shavix 4.2: راهنمای سرور (PocketBase 0.23+) و ورود بومی گوگل

سرور: `https://api.shavix.xyz`

```
server/
├─ pb_migrations/1765120000_shavix_classes.js   ← collectionهای کلاس + فیلد username
└─ pb_hooks/
   ├─ shavix_lib.js            ← توابع مشترک (فایل pb.js نیست و خودکار اجرا نمی‌شود)
   ├─ shavix_google.pb.js      ← POST /api/shavix/google-native
   ├─ shavix_users.pb.js       ← قفل role، خصوصی ماندن ایمیل، username، جستجوی استاد
   └─ shavix_classes.pb.js     ← قوانین سمت سرور و routeهای کلاس‌ها
```

## ۱) نصب روی سرور

1. یک **پشتیبان** بگیرید: `pb_data` را کپی کنید، یا از Dashboard ← Settings ← Backups استفاده کنید.
2. هر دو پوشه را کنار فایل اجرایی `pocketbase` کپی کنید:
   ```bash
   cp -r server/pb_hooks/*      /path/to/pocketbase/pb_hooks/
   cp -r server/pb_migrations/* /path/to/pocketbase/pb_migrations/
   ```
3. PocketBase را دوباره اجرا کنید (مثلاً `systemctl restart pocketbase`). migration موقع شروع خودکار اجرا می‌شود. اجرای دستی هم ممکن است: `./pocketbase migrate up`.
4. در Dashboard بررسی کنید که collectionهای `classes`، `class_messages`، `class_requests` و `class_submissions` ساخته شده‌اند و `users` فیلد `username` دارد. به همه‌ی حساب‌های موجود یک `username` تصادفی داده می‌شود و کاربر بعداً می‌تواند آن را عوض کند.
5. آزمون سریع (باید خطای 401 با `token_rejected` یا `invalid_token` بدهد، نه 404):
   ```bash
   curl -s -X POST https://api.shavix.xyz/api/shavix/google-native \
        -H 'Content-Type: application/json' -d '{"idToken":"a.b.c"}'
   ```

> **برگرداندن تغییرات:** `./pocketbase migrate down 1` همه‌ی collectionهای کلاس و فیلد `username` را حذف می‌کند.

## ۲) طراحی داده و قوانین دسترسی

| collection | خواندن (list/view) | ساختن | ویرایش | حذف |
|---|---|---|---|---|
| `classes` | استاد کلاس یا عضو | فقط `role = teacher` و `teacher = خودش` | فقط استاد کلاس (hook فقط فیلدهای تنظیمات را می‌پذیرد) | استاد کلاس |
| `class_messages` | استاد یا عضو همان کلاس | عضو یا استاد (hook محدودیت‌ها را اعمال می‌کند) | فقط نویسنده‌ی پیام: متن؛ استاد: متن و payload | نویسنده یا استاد کلاس |
| `class_requests` | کاربرِ درخواست یا استاد کلاس | فقط از routeها | فقط از routeها | — |
| `class_submissions` | دانش‌آموز صاحب پاسخ یا استاد | خود دانش‌آموزِ عضو، فقط برای پیام نوع «تکلیف» | دانش‌آموز تا وقتی نمره نگرفته؛ استاد فقط بازخورد | استاد کلاس |

کارهایی که سرور در hookها انجام می‌دهد:
- `sender`، `sender_name` و `sender_role` همیشه از حساب واقعی پر می‌شوند و جعل نمی‌شوند. `reactions`، `votes` و `pinned` موقع ساخت پیام صفر می‌شوند.
- برای دانش‌آموز این موارد روی سرور چک می‌شود: بی‌صدا شدن (`muted`)، باز بودن گفتگو (`allow_chat`)، مجاز بودن فایل (`allow_files`)، حالت «فقط انگلیسی» (پیامی که حرف فارسی دارد رد می‌شود)، حالت آرام (`slow_mode`) و نوع پیام. ساختن تکلیف، نظرسنجی، واژه‌ی کلاس، کلاس زنده و مانند این‌ها فقط کار استاد است.
- **چت خصوصی بین دانش‌آموزان وجود ندارد.** پیام فقط داخل یک کلاس ساخته می‌شود و `reply_to` باید به پیامی از همان کلاس اشاره کند.
- عضو شدن، دعوت، تأیید، بیرون کردن، بی‌صدا کردن، واکنش، رأی و پین فقط از routeها انجام می‌شود. این routeها همه‌چیز را چک می‌کنند و تغییرات را داخل transaction انجام می‌دهند. خودِ API فیلد `members` را قبول نمی‌کند.
- **ایمیل هیچ‌جا برگردانده نمی‌شود.** جستجوی استاد فقط روی `name` و `username` انجام می‌شود و خروجی آن `{id, name, username}` است. فیلد `emailVisibility` هم همیشه `false` نگه داشته می‌شود.
- **قفل نقش:** کاربر عادی نمی‌تواند `role` خودش را تغییر دهد. این قفل یک حفره‌ی احتمالی قبلی را هم می‌بندد. نقش را فقط ادمین در Dashboard تنظیم می‌کند.
- فایل‌های کلاس `protected` هستند. باز کردن آن‌ها توکن کوتاه‌مدت فایل لازم دارد و فقط برای اعضای همان کلاس کار می‌کند. حداکثر حجم هر فایل ۵۰ مگابایت است.

Routeها (همه به کاربر واردشده نیاز دارند):

```
POST /api/shavix/google-native            {idToken}            ← بدون نیاز به ورود
GET  /api/shavix/users/search?q=          فقط استاد
GET  /api/shavix/me/username-free?u=
GET  /api/shavix/classes/find?q=          نام یا @شناسه
POST /api/shavix/classes/{id}/join        {note}
POST /api/shavix/classes/{id}/invite      {user}               فقط استاد
POST /api/shavix/requests/{id}/respond    {accept}
POST /api/shavix/requests/{id}/cancel
POST /api/shavix/classes/{id}/member      {user, action: kick|mute|unmute}
POST /api/shavix/classes/{id}/leave
GET  /api/shavix/classes/{id}/members
GET  /api/shavix/classes/{id}/board
POST /api/shavix/messages/{id}/react      {emoji}
POST /api/shavix/messages/{id}/vote       {option}
POST /api/shavix/messages/{id}/pin        {pinned}             فقط استاد
```

## ۳) ورود بومی گوگل در اندروید (منسوخ در نسخه ۵ – فقط بخش امضای APK هنوز کاربرد دارد)

مسیر کار این است:

1. اپ با `google_sign_in` 7 (Credential Manager) پنجره‌ی انتخاب حساب را **داخل خود اپ** باز می‌کند. مرورگر باز نمی‌شود و اتصال realtime هم لازم نیست.
2. گوگل یک ID token برمی‌گرداند که `aud` آن Web Client ID است:
   `572264697200-lg5frf8nvtrb031vhkrb9hr1r4lb1179.apps.googleusercontent.com`
3. اپ این توکن را به `POST /api/shavix/google-native` می‌فرستد. سرور آن را با `https://oauth2.googleapis.com/tokeninfo` بررسی می‌کند. شرط‌ها: `aud` برابر Web Client ID باشد، `iss` برابر `accounts.google.com` باشد، `exp` نگذشته باشد و `email_verified = true` باشد.
4. سرور کاربر را با ایمیل پیدا می‌کند یا می‌سازد. کاربر جدید **بدون role** ساخته می‌شود. اگر حساب موجود verified نبود، رمز آن تصادفی می‌شود و حساب verified می‌شود، چون کسی که بدون مالکیت ایمیل آن را ساخته بود دیگر نباید بتواند وارد شود. بعد سرور پاسخ استاندارد PocketBase را برمی‌گرداند: `{token, record}`.
5. اگر این مسیر شکست بخورد، صفحه‌ی ورود گزینه‌ی **«روش دیگر: ورود گوگل با مرورگر»** را نشان می‌دهد که همان روش قبلی است. ورود ویندوز و ورود با ایمیل تغییری نکرده‌اند.

### الف) ساخت keystore ثابت (فقط یک بار)

روی کامپیوتری که JDK دارد این دستور را بزنید (`keytool` همراه JDK یا Android Studio نصب می‌شود):

```bash
keytool -genkeypair -v \
  -keystore shavix-release.jks \
  -alias shavix \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -storetype JKS
```

یک رمز قوی برای keystore و یک رمز برای کلید وارد کنید (می‌توانند یکی باشند). اسم و سازمان دلخواه است.

> ⚠️ از فایل `shavix-release.jks` و رمزهایش چند نسخه‌ی پشتیبان نگه دارید. اگر گم شوند، نسخه‌های بعدی را با همان امضا نمی‌شود منتشر کرد و باید SHA-1 جدید را دوباره در گوگل ثبت کنید.

### ب) گرفتن SHA-1

```bash
keytool -list -v -keystore shavix-release.jks -alias shavix
```

خط `SHA1: AA:BB:...` را کپی کنید. workflow هم بعد از امضا SHA-1 و SHA-256 را در لاگ مرحله‌ی «Release signing» چاپ می‌کند.

### ج) گذاشتن در GitHub Secrets

در مخزن به Settings ← Secrets and variables ← Actions ← New repository secret بروید و این چهار مقدار را بسازید:

| Secret | مقدار |
|---|---|
| `KEYSTORE_BASE64` | محتوای base64 فایل keystore |
| `KEYSTORE_PASSWORD` | رمز keystore |
| `KEY_ALIAS` | `shavix` (یا alias خودتان) |
| `KEY_PASSWORD` | رمز کلید (اگر خالی باشد، همان رمز keystore استفاده می‌شود) |

ساخت base64:

```bash
# Linux / macOS
base64 -w0 shavix-release.jks > keystore.b64      # macOS: base64 -i shavix-release.jks -o keystore.b64
# Windows PowerShell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("shavix-release.jks")) | Set-Content keystore.b64
```

بعد محتوای `keystore.b64` را در `KEYSTORE_BASE64` بگذارید. workflow کارهای زیر را انجام می‌دهد:

- فایل را decode می‌کند.
- `android/key.properties` را می‌سازد.
- با `ci/android/apply_signing.py` بخش signingConfig مربوط به release را به `build.gradle.kts` (یا `build.gradle`) اضافه می‌کند.
- در پایان کار keystore و رمزها را از runner پاک می‌کند.

**اگر Secretها نباشند**، APK مثل قبل با کلید debug امضا می‌شود. کلید debug روی هر runner عوض می‌شود، پس ورود بومی گوگل کار نمی‌کند، ولی «روش دیگر» (مرورگر) کار می‌کند. یک هشدار هم در لاگ نشان داده می‌شود.

### د) ساخت Android client در Google Cloud

1. به [console.cloud.google.com](https://console.cloud.google.com) بروید و **همان پروژه‌ای** را باز کنید که Web Client ID بالا در آن است. این شرط مهم است: Android client و Web client باید در یک پروژه باشند.
2. به Google Auth Platform (یا APIs & Services) ← Clients ← Create client بروید.
3. Application type را **Android** بگذارید.
4. Package name را `com.shavix.shavix` بگذارید. این مقدار همان چیزی است که در CI با `--org com.shavix --project-name shavix` ساخته می‌شود.
5. در قسمت SHA-1 certificate fingerprint، مقدار SHA-1 مرحله‌ی «ب» را وارد کنید.
6. Create را بزنید. **Client ID اندروید لازم نیست جایی در کد گذاشته شود.** گوگل آن را از روی package و SHA-1 پیدا می‌کند و کد فقط Web Client ID را به‌عنوان `serverClientId` می‌فرستد.
7. در OAuth consent screen (Branding / Audience)، اگر برنامه در حالت Testing است، ایمیل آزمایش‌کننده‌ها را در Test users اضافه کنید، یا برنامه را Publish کنید.
8. اگر بعداً APK را با کلید دیگری هم امضا کردید (مثلاً Play App Signing)، SHA-1 آن کلید را هم در یک Android client جداگانه یا در همین client اضافه کنید.

### هـ) عیب‌یابی

| نشانه | علت معمول |
|---|---|
| «پیکربندی ورود گوگل… SHA-1 ثبت نشده» (`clientConfigurationError` یا `[28444] Developer console is not set up correctly`) | SHA-1 یا package در Android client اشتباه است، یا client در پروژه‌ی دیگری ساخته شده |
| «سرور هنوز برای ورود بومی گوگل به‌روز نشده» | فایل `shavix_google.pb.js` روی سرور نیست، یا PocketBase بعد از کپی فایل‌ها دوباره اجرا نشده |
| `bad_audience` | `WEB_CLIENT_ID` در `shavix_lib.js` با `serverClientId` در `lib/core/google_native.dart` یکی نیست |
| `google_unreachable` | سرور به `oauth2.googleapis.com` دسترسی ندارد (فایروال یا DNS) |
| «هیچ حساب گوگلی روی این گوشی نیست» | روی گوشی حساب گوگل نیست؛ از «روش دیگر» یا ورود با ایمیل استفاده کنید |
