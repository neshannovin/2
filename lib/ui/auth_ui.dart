import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';
import '../classroom/teacher_ui.dart';
import '../core/cloud.dart';
import '../core/store.dart';
import 'common.dart';

// =====================================================================
//  Shavix 5.0 – accounts
//   AuthPage          e-mail + password: sign in / sign up / forgot
//                     password, teacher sign-in, «ورود مهمان» (guest –
//                     everything works offline on this device).
//                     v5.0: Google sign-in was removed on every platform.
//   AccountCard       account box in Settings (status, sync now, sign out)
//   openTeacherPanel  teacher button: role is checked on the server
//   ensureTeacher     for teacher-only actions (e.g. watermark mask)
// =====================================================================

final _emailRe = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

class AuthPage extends StatefulWidget {
  /// Opened from «ورود استاد».
  final bool teacher;

  /// Shown before the app (offers «ورود مهمان»).
  final bool gate;

  /// In teacher mode: open the teacher panel after a successful check.
  final bool openPanel;
  final VoidCallback? onDone;
  const AuthPage({super.key, this.teacher = false, this.gate = false, this.openPanel = true, this.onDone});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  late bool teacherMode = widget.teacher;
  bool signup = false, hide = true, hide2 = true;
  String? busy;
  final emailC = TextEditingController(), passC = TextEditingController(), pass2C = TextEditingController(), nameC = TextEditingController();

  @override
  void dispose() {
    emailC.dispose();
    passC.dispose();
    pass2C.dispose();
    nameC.dispose();
    super.dispose();
  }

  Future<void> _run(Future<RecordAuth> Function() login) async {
    if (busy != null) return;
    setState(() => busy = signup ? 'در حال ساخت حساب…' : 'در حال ورود…');
    try {
      final a = await login();
      if (!mounted) return;
      setState(() => busy = 'در حال بازیابی پیشرفت از حساب…');
      await Cloud.afterLogin(a);
      if (!mounted) return;
      var teacherOk = false;
      if (teacherMode) {
        teacherOk = Cloud.isTeacher;
        if (!teacherOk) toast(context, 'این حساب استاد نیست');
      } else {
        toast(context, Cloud.status.value.startsWith('همگام') ? 'خوش آمدی! پیشرفتت با حساب همگام شد ✨' : 'وارد شدی. ${Cloud.status.value}');
      }
      _finish(teacherOk);
    } on CloudError catch (e) {
      if (mounted) toast(context, e.fa);
    } catch (e) {
      if (mounted) toast(context, Cloud.errorFa(e));
    } finally {
      if (mounted) setState(() => busy = null);
    }
  }

  void _finish(bool teacherOk) {
    final nav = Navigator.of(context);
    final panel = teacherOk && widget.openPanel;
    if (widget.gate) {
      widget.onDone?.call();
      if (panel) nav.push(MaterialPageRoute(builder: (_) => const TeacherHome()));
      return;
    }
    if (panel) {
      nav.pushReplacement(MaterialPageRoute(builder: (_) => const TeacherHome()));
    } else {
      nav.pop(teacherOk);
    }
  }

  void _email() {
    final e = emailC.text.trim(), p = passC.text;
    if (!_emailRe.hasMatch(e)) {
      toast(context, 'ایمیل را درست وارد کن.');
      return;
    }
    if (p.length < 8) {
      toast(context, 'رمز باید حداقل ۸ حرف باشد.');
      return;
    }
    if (signup && pass2C.text != p) {
      toast(context, 'تکرار رمز با خود رمز یکی نیست.');
      return;
    }
    _run(() => signup ? Cloud.signUpEmail(e, p, nameC.text.trim().isNotEmpty ? nameC.text.trim() : Store.name) : Cloud.loginEmail(e, p));
  }

  Future<void> _forgot() async {
    final e = emailC.text.trim();
    if (!_emailRe.hasMatch(e)) {
      toast(context, 'اول ایمیلت را در کادر بنویس.');
      return;
    }
    try {
      await Cloud.requestPasswordReset(e);
      if (mounted) toast(context, 'اگر این ایمیل ثبت شده باشد، لینک تغییر رمز برایش فرستاده شد.');
    } on CloudError catch (x) {
      if (mounted) toast(context, x.fa);
    }
  }

  Future<void> _guest() async {
    await Cloud.setSkipped(true);
    widget.onDone?.call();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: widget.gate ? null : AppBar(title: Text(teacherMode ? 'ورود استاد' : 'حساب کاربری')),
      body: SafeArea(
        child: Stack(children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: AutofillGroup(
                child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(22, 24, 22, 24), children: [
                  Icon(teacherMode ? Icons.admin_panel_settings_rounded : Icons.rocket_launch_rounded, size: 72, color: cs.primary),
                  const SizedBox(height: 10),
                  Text(teacherMode ? 'ورود استاد' : 'به کهکشان شاوکس خوش آمدی', textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  Text(
                    teacherMode
                        ? 'با ایمیل و رمز حساب استادت وارد شو. دسترسی پنل فقط برای حساب‌هایی است که روی سرور نقش «استاد» دارند.'
                        : 'با حساب، پیشرفتت روی سرور می‌ماند و هم‌سفرهای جهان‌ها را می‌بینی. می‌توانی بدون حساب هم به‌عنوان مهمان شروع کنی.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: softText(context), height: 1.7, fontSize: 13),
                  ),
                  const SizedBox(height: 20),
                  if (!teacherMode)
                    SegmentedButton<bool>(
                      segments: const [ButtonSegment(value: false, label: Text('ورود'), icon: Icon(Icons.login_rounded)), ButtonSegment(value: true, label: Text('ثبت‌نام'), icon: Icon(Icons.person_add_alt_1_rounded))],
                      selected: {signup},
                      onSelectionChanged: (s) => setState(() => signup = s.first),
                    ),
                  const SizedBox(height: 14),
                  if (signup && !teacherMode) ...[
                    TextField(controller: nameC, textInputAction: TextInputAction.next, autofillHints: const [AutofillHints.name], decoration: const InputDecoration(labelText: 'نام (اختیاری)', prefixIcon: Icon(Icons.person_rounded))),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: emailC,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    textDirection: TextDirection.ltr,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(labelText: 'ایمیل', prefixIcon: Icon(Icons.mail_rounded)),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passC,
                    obscureText: hide,
                    textInputAction: signup ? TextInputAction.next : TextInputAction.done,
                    textDirection: TextDirection.ltr,
                    autofillHints: [signup ? AutofillHints.newPassword : AutofillHints.password],
                    decoration: InputDecoration(
                      labelText: 'رمز (حداقل ۸ حرف)',
                      prefixIcon: const Icon(Icons.lock_rounded),
                      suffixIcon: IconButton(icon: Icon(hide ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => hide = !hide)),
                    ),
                    onSubmitted: (_) {
                      if (!signup) _email();
                    },
                  ),
                  if (signup && !teacherMode) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: pass2C,
                      obscureText: hide2,
                      textDirection: TextDirection.ltr,
                      autofillHints: const [AutofillHints.newPassword],
                      decoration: InputDecoration(
                        labelText: 'تکرار رمز',
                        prefixIcon: const Icon(Icons.lock_reset_rounded),
                        suffixIcon: IconButton(icon: Icon(hide2 ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => hide2 = !hide2)),
                      ),
                      onSubmitted: (_) => _email(),
                    ),
                  ],
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    onPressed: busy == null ? _email : null,
                    icon: Icon(signup && !teacherMode ? Icons.person_add_alt_1_rounded : Icons.login_rounded),
                    label: Text(signup && !teacherMode ? 'ساخت حساب و ورود' : 'ورود', style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  if (!signup) TextButton(onPressed: busy == null ? _forgot : null, child: const Text('رمز را فراموش کرده‌ام')),
                  if (widget.gate && !teacherMode) ...[
                    const SizedBox(height: 6),
                    Row(children: [
                      const Expanded(child: Divider()),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('یا', style: TextStyle(color: softText(context)))),
                      const Expanded(child: Divider()),
                    ]),
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: busy == null ? _guest : null,
                      icon: const Icon(Icons.person_outline_rounded),
                      label: const Text('ورود مهمان (بدون حساب)'),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('مهمان‌ها همه‌ی درس‌ها و جهان‌ها را دارند؛ پیشرفت فقط روی همین دستگاه می‌ماند و بخش هم‌سفرها نیاز به حساب دارد.', textAlign: TextAlign.center, style: TextStyle(color: softText(context), fontSize: 11.5, height: 1.6)),
                    ),
                  ],
                  const SizedBox(height: 10),
                  if (!widget.teacher)
                    TextButton.icon(
                      onPressed: busy == null
                          ? () => setState(() {
                                teacherMode = !teacherMode;
                                signup = false;
                              })
                          : null,
                      icon: Icon(teacherMode ? Icons.school_rounded : Icons.admin_panel_settings_rounded),
                      label: Text(teacherMode ? 'ورود دانش‌آموز' : 'ورود استاد'),
                    ),
                ]),
              ),
            ),
          ),
          if (busy != null)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black54,
                child: Center(
                  child: Card(
                    margin: const EdgeInsets.all(28),
                    child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(busy!, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// «ورود استاد» button: the role comes from the server every time.
Future<void> openTeacherPanel(BuildContext context) async {
  if (!Cloud.signedIn) {
    await push(context, const AuthPage(teacher: true));
    return;
  }
  final nav = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: Card(child: Padding(padding: EdgeInsets.all(22), child: CircularProgressIndicator()))),
  );
  String? role;
  String? err;
  try {
    role = await Cloud.fetchRole();
  } on CloudError catch (e) {
    err = e.fa;
  } catch (e) {
    err = Cloud.errorFa(e);
  }
  if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  if (!context.mounted) return;
  if (err != null) {
    toast(context, err);
  } else if (role == 'teacher') {
    nav.push(MaterialPageRoute(builder: (_) => const TeacherHome()));
  } else {
    toast(context, 'این حساب استاد نیست');
  }
}

/// For teacher-only actions outside the panel. Returns true for a teacher.
Future<bool> ensureTeacherAccount(BuildContext context) async {
  if (Cloud.isTeacher) return true;
  if (!Cloud.signedIn) {
    toast(context, 'برای این کار با حساب استاد وارد شو.');
    await push(context, const AuthPage(teacher: true, openPanel: false));
    return Cloud.isTeacher;
  }
  try {
    final r = await Cloud.fetchRole();
    if (r == 'teacher') return true;
    if (context.mounted) toast(context, 'این حساب استاد نیست');
  } on CloudError catch (e) {
    if (context.mounted) toast(context, e.fa);
  }
  return false;
}

/// Account box for the settings page.
class AccountCard extends StatelessWidget {
  const AccountCard({super.key});

  Future<void> _signOut(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('خروج از حساب'),
        content: const Text('آخرین تغییرات روی سرور ذخیره می‌شود و بعد داده‌های این حساب از روی این دستگاه برداشته می‌شود. با ورود دوباره همه‌چیز برمی‌گردد.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('خروج')),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    final ok = await Cloud.signOut();
    if (ok || !context.mounted) return;
    final force = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('ذخیره روی سرور انجام نشد'),
        content: Text('${Cloud.status.value}\nاگر الان خارج شوی، تغییراتی که هنوز به سرور نرسیده‌اند از این دستگاه پاک می‌شوند.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('بمان و بعداً تلاش کن')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('باز هم خارج شو')),
        ],
      ),
    );
    if (force == true) await Cloud.signOut(force: true);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: Cloud.state,
      builder: (context, _, __) {
        if (!Cloud.signedIn) {
          return SoftCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.cloud_off_rounded),
                title: Text('بدون حساب'),
                subtitle: Text('پیشرفتت فقط روی همین دستگاه است. با ورود، همه‌چیز روی سرور نگه داشته می‌شود.'),
              ),
              FilledButton.icon(
                onPressed: () => push(context, const AuthPage()),
                icon: const Icon(Icons.login_rounded),
                label: const Text('ورود یا ساخت حساب'),
              ),
            ]),
          );
        }
        return SoftCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.cloud_done_rounded, color: kGood),
              title: Text(Cloud.displayName.isNotEmpty ? Cloud.displayName : 'حساب من'),
              subtitle: Text(Cloud.email, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
              trailing: Cloud.isTeacher ? const Chip(label: Text('استاد')) : null,
            ),
            ValueListenableBuilder<String>(
              valueListenable: Cloud.status,
              builder: (_, s, __) => s.isEmpty ? const SizedBox.shrink() : Text(s, style: TextStyle(color: softText(context), fontSize: 12.5)),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: ValueListenableBuilder<bool>(
                  valueListenable: Cloud.busy,
                  builder: (_, b, __) => OutlinedButton.icon(
                    onPressed: b ? null : () => Cloud.sync(reason: 'manual', force: true),
                    icon: b ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.sync_rounded),
                    label: const Text('همگام‌سازی'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: kBad),
                  onPressed: () => _signOut(context),
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('خروج از حساب'),
                ),
              ),
            ]),
          ]),
        );
      },
    );
  }
}
