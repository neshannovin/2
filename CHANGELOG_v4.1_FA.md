# Shavix 4.1: حساب کاربری و همگام‌سازی ابری

نسخه: `4.1.0+13`. سرور: PocketBase روی `https://api.shavix.xyz`. سمت سرور هیچ تغییری داده نشده است.

## ورود
- قبل از Root/Onboarding یک صفحه ورود نمایش داده می‌شود با این گزینه‌ها:
  - **ورود با حساب گوگل**
  - **ورود/ثبت‌نام با ایمیل و رمز** (رمز حداقل ۸ حرف، همراه با «رمز را فراموش کرده‌ام»)
  - **ورود استاد**
  - **ادامه بدون حساب**
- ورود گوگل با `authWithOAuth2('google', ...)` انجام می‌شود و صفحه در مرورگر سیستم باز می‌شود (اندروید و ویندوز). داخل برنامه هیچ client id یا secret ای نیست.
- نشست با `AsyncAuthStore` روی SharedPreferences (کلید `pb_auth`) ذخیره می‌شود.
- در شروع برنامه `authRefresh` زده می‌شود. اگر دستگاه آفلاین باشد، برنامه با توکن ذخیره‌شده ادامه می‌دهد. این مرحله حداکثر ۳ ثانیه برنامه را منتظر نگه می‌دارد.

## استاد
- نام کاربری و رمز ثابت کاملاً حذف شد: `teacherUser`، `teacherLegacyUser`، `teacherDefaultPass`، `teacherPass` و `teacherLogged`. کلیدهای قدیمی `tpass` و `tlogged` هم یک بار از گوشی‌ها پاک می‌شوند.
- «ورود استاد» با همان حساب‌ها انجام می‌شود. **نقش (role) هر بار از پاسخ سرور خوانده می‌شود**: یا پاسخ ورود، یا یک `authRefresh` تازه.
  - اگر نقش `teacher` بود، TeacherHome باز می‌شود.
  - اگر نبود، پیام «این حساب استاد نیست» نمایش داده می‌شود.
- ارسال ماسک متن ویدیو هم فقط برای حساب استاد مجاز است.

## هویت
- بعد از ورود، `Store.uid` برابر id کاربر PocketBase می‌شود.
- داده‌های بدون حساب این دستگاه در اولین ورود با حساب ادغام می‌شوند.
- شناسه قبلی نصب در `prev_uids` نگه داشته می‌شود. برنامه پروفایل roster و تحویل‌های دانش‌آموز را با id جدید دوباره روی MQTT منتشر می‌کند و ردیف قدیمی را از roster استاد برمی‌دارد.
- تکلیف‌ها و بازخوردهایی که برای شناسه قدیمی فرستاده شده بودند هم دریافت می‌شوند.

## همگام‌سازی (`user_data`)
- یک ردیف برای هر کاربر. ستون `data` در قالب `{"v":1,"keys":{key:[type,value]},"stamps":{key:ms}}` است و ستون‌های `xp` و `streak` هم پر می‌شوند. اگر ردیف وجود نداشته باشد ساخته می‌شود.
- ترتیب هر همگام‌سازی همیشه این است: **دریافت از سرور، ادغام، ارسال**. برای همین داده بیشتر هیچ‌وقت با داده کمتر جایگزین نمی‌شود.
- زمان ارسال:
  - ۱۰ ثانیه بعد از آخرین تغییر
  - وقتی برنامه به پس‌زمینه می‌رود (paused/hidden)
  - قبل از بسته شدن پنجره ویندوز
  - قبل از خروج از حساب
  - اگر ارسال ناموفق باشد، با فاصله‌های بیشتر (۱۵ ثانیه تا ۵ دقیقه) دوباره تلاش می‌شود
- قانون‌های ادغام:
  - عددهای پیشرفت: max
  - `done_*`، `onboarded`، `placed` و `cosmos_asked`: اجتماع (OR)
  - `srs`: از هر کارت، نسخه‌ای که reps بیشتری دارد
  - JSON ها (`mysubs`، `feedback`، `sent`، `tv_prog`، `tv_words` و …): ادغام عمیق. رکوردهایی که `at` دارند، نسخه جدیدترشان می‌ماند.
  - لیست‌ها: اجتماع
  - بقیه: آن‌که جدیدتر تغییر کرده
  - استثنا: عددهای تنظیماتی `level`، `goal`، `rate`، `clip_speed` و `cosmos_weight` تابع قانون «جدیدتر» هستند، نه max. `inbox` هم کامل با نسخه جدیدتر جایگزین می‌شود، چون همگام‌سازی کلاس آن را از نو می‌سازد.
- اگر حجم داده به سقف ۵ مگابایت نزدیک شود، صداهای base64 داخل تحویل‌ها و بازخوردها در نسخه سرور حذف می‌شوند. روی دستگاه باقی می‌مانند.

## تنظیمات
- بخش تازه «حساب کاربری» با وضعیت همگام‌سازی، دکمه «همگام‌سازی» و دکمه «خروج از حساب».
- «خروج از حساب» اول یک ارسال آخر انجام می‌دهد. اگر ارسال انجام نشود، قبل از خروج هشدار داده می‌شود.
- «پاک کردن همه پیشرفت‌ها» فقط داده‌های همین دستگاه را پاک می‌کند و از حساب خارج می‌شود (بدون ارسال). روی سرور چیزی حذف نمی‌شود.

## کلیدهای SharedPreferences

**همگام می‌شوند (داده کاربر):**
`xp`، `streak`، `bestStreak`، `lastDay`، `dxp_*`، `sk_*`، `cnt_*`، `srs`، `us_*`، `done_*`، `hook_*`، `level`، `placed`، `onboarded`، `name`، `avatar`، `goal`، `accent`، `rate`، `theme`، `dark`، `leaves`، `snow`، `space_anim`، `rp3_best_*`، `deb_*` (بهترین امتیاز مناظره)، `fluency_caps`، `inbox`، `mysubs`، `feedback`، `sent`، `t_fb` (بازخوردهای فرستاده‌شده استاد)، `tv_prog`، `tv_words`، `tv_last`، `tv_sub`، `tv_family`، `tv_fade`، `tv_rl`، `tv_rl_in_*`، `tv_pre_*`، `tv_pre_score_*`، `tv_ip_best`، `tv_bl_ok`، `tv_bl_all`، `tv_or_ok`، `tv_or_all`، `tv_exam_tip`، `tv_warn_*`، `clip_auto`، `clip_fa`، `clip_loop`، `clip_mute`، `clip_speed`، `clip_sub`، `cosmos_birth`، `cosmos_current`، `cosmos_jalali`، `cosmos_visited`، `cosmos_weight`، `cosmos_asked`، `prev_uids`.
هر کلید جدیدی که در آینده اضافه شود هم به‌طور پیش‌فرض همگام می‌شود، مگر این‌که در فهرست زیر اضافه شود.

**فقط روی همین دستگاه می‌مانند** (`Prefs.deviceOnly` در `lib/core/prefs.dart`):
`uid`، `tpass`، `tlogged`، `lastSync`، `win_tts`، `wb_draft`، `wb_student`، `wm_best` و `wm_src` (کش ماسک)، `t_roster` و `t_subs` (کش استاد)، `winter_default_v1` و `space_default_v3` (پرچم‌های یک‌باره)، `pb_auth`، `auth_skip`، `uid_legacy`، و هر کلیدی که با `cloud_` یا `__` شروع شود.

## فایل‌ها
- جدید: `lib/core/prefs.dart`، `lib/core/cloud.dart`، `lib/ui/auth_ui.dart`
- تغییر: `lib/core/store.dart`، `lib/main.dart`، `lib/classroom/sync.dart`، `lib/classroom/class_ui.dart`، `lib/classroom/teacher_ui.dart`، `lib/ui/mask_editor.dart`، `lib/ui/pages.dart`، `pubspec.yaml`، `ci/AndroidManifest.xml`، `README.md`، `CHANGELOG_v3_FA.md`
