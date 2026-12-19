import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;
// Flutter 3.47+ 기본 템플릿은 package:material_ui를 쓰지만, 구버전 Flutter(3.24+) 호환을 위해
// 기존 material.dart를 유지한다.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'ad_service.dart';
import 'app_strings.dart';
import 'email_verification.dart';
import 'error_messages.dart';
import 'expense_export.dart';
import 'expense_format.dart';
import 'expense_theme.dart';
import 'personal_budget.dart';
import 'pro_subscription.dart';
import 'receipt_ai.dart';
import 'receipt_ai_service.dart';
import 'receipt_batch.dart';
import 'receipt_parser.dart';
import 'receipt_save.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
final money = NumberFormat('#,##0', 'ko_KR');

/// 전역 스낵바(이메일 인증 완료 안내 등)를 띄우는 Messenger 키.
final GlobalKey<ScaffoldMessengerState> rootMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// 원화 금액 표시. 음수는 `-₩1,000` 꼴로 보여 준다.
String formatWon(int amount) =>
    amount < 0 ? '-₩${money.format(-amount)}' : '₩${money.format(amount)}';

/// `YYYY-MM`을 현재 언어의 연·월 표시(`2026년 12월` / `2026-12` / `2026年12月`)로 바꾼다.
String _yearMonthLabel(AppStrings s, String yearMonth) {
  final parsed = parseYearMonth(yearMonth) ?? DateTime.now();
  return s.tr('yearMonthLabel', {'year': parsed.year, 'month': parsed.month});
}

// 화면에 영어 예외 원문이 그대로 노출되지 않도록 현재 언어 안내로 바꾼다.
String _localizeAuthError(
  String msg, {
  String? fallback,
  AppLanguage language = AppLanguage.ko,
}) => localizeAuthError(msg, fallback: fallback, language: language);
String _localizeGeneralError(
  Object? error, {
  String? fallback,
  AppLanguage language = AppLanguage.ko,
}) => localizeGeneralError(error, fallback: fallback, language: language);

void _showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// 로그아웃 전 확인 다이얼로그. 확인을 누르면 true.
Future<bool> _confirmLogout(BuildContext context) async {
  final s = AppStrings.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(s['logoutConfirmTitle']),
      content: Text(s['logoutConfirmMessage']),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(s['cancel']),
        ),
        FilledButton(
          key: const ValueKey('logout-confirm-button'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(s['logout']),
        ),
      ],
    ),
  );
  return ok == true;
}

/// 저장한 지출 날짜가 이번 달(기기 현재 월)이 아닌지 확인한다.
/// 기본 내역 조회가 '이번 달'이라 저장 직후 내역에 안 보일 수 있어 안내 문구에 쓴다.
bool _isOutsideCurrentMonth(String usedOn) {
  final thisMonth = DateFormat('yyyy-MM').format(DateTime.now());
  return !usedOn.trim().startsWith(thisMonth);
}

/// 개인 지출 관리 모드와 회사 지출 관리 모드.
enum AppMode { personal, company }

extension AppModeInfo on AppMode {
  String label(AppStrings s) => s[this == AppMode.personal ? 'modePersonal' : 'modeCompany'];
  String title(AppStrings s) =>
      s[this == AppMode.personal ? 'personalModeTitle' : 'companyModeTitle'];
  String get expenseType => this == AppMode.personal ? 'personal' : 'company';
  AppMode get opposite => this == AppMode.personal ? AppMode.company : AppMode.personal;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 처리되지 않은 예외가 앱을 즉시 종료시키지 않도록 전역 오류 핸들러를 등록한다.
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('Flutter error: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('Unhandled async error: $error\n$stack');
    return true;
  };
  // 첫 실행이면 기기 언어(ko/en/ja, 그 외 English)로 언어를 정하고 저장된 설정이 있으면 그대로 쓴다.
  await AppLanguageController.instance.load();
  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseAnonKey);
  }
  // AdMob 초기화는 앱 시작을 막지 않도록 백그라운드에서 진행한다.
  // 테스트 환경에서는 AdService가 플러그인을 호출하지 않고 건너뛴다.
  unawaited(AdService.instance.initialize());
  // Pro 구독 캐시·VIP 여부 확인과 구매 스트림 연결도 앱 시작을 막지 않는다.
  unawaited(ProAccessController.instance.initialize());
  ProPurchaseService.instance.start();
  runApp(const ReceiptAiApp());
}

bool get cloudReady => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
SupabaseClient get db => Supabase.instance.client;

class ReceiptAiApp extends StatelessWidget {
  const ReceiptAiApp({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppLanguage>(
    valueListenable: AppLanguageController.instance,
    builder: (context, language, _) {
      final s = AppStrings(language);
      return AppLanguageScope(
        notifier: AppLanguageController.instance,
        child: ProAccessLifecycleObserver(
          child: MaterialApp(
            title: s['appTitle'],
            debugShowCheckedModeBanner: false,
            scaffoldMessengerKey: rootMessengerKey,
            locale: language.locale,
            supportedLocales: AppLanguage.supportedLocales,
            // ignore: deprecated_member_use
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: buildPastelCandyTheme(),
            home: cloudReady ? const AuthGate() : const SetupNotice(),
          ),
        ),
      );
    },
  );
}

/// 앱 전역에서 Supabase 인증 이벤트와 생명주기를 지켜본다.
/// - 앱이 포그라운드로 돌아오거나 인증 상태가 바뀌면 VIP 상태를 다시 확인한다.
///   (이메일 연결·VIP 등록 후 앱을 완전히 껐다 켜지 않아도 배지·광고 제로가 반영되게)
/// - 확인 메일 링크(딥링크 `receiptwallet://auth/callback`)로 돌아와 이메일 인증이 막 완료되면
///   "이메일 인증이 완료되었어요!" 안내를 띄운다.
class ProAccessLifecycleObserver extends StatefulWidget {
  const ProAccessLifecycleObserver({super.key, required this.child});

  final Widget child;

  /// 위젯 테스트에서 Supabase 없이 로그인 사용자를 흉내 낼 때 사용한다.
  @visibleForTesting
  static User? Function()? currentUserOverride;

  @override
  State<ProAccessLifecycleObserver> createState() => _ProAccessLifecycleObserverState();
}

class _ProAccessLifecycleObserverState extends State<ProAccessLifecycleObserver>
    with WidgetsBindingObserver {
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listenAuth();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_checkEmailVerified(_currentUser()));
    });
  }

  @override
  void dispose() {
    _authSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _listenAuth() {
    try {
      _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((state) {
        unawaited(_checkEmailVerified(state.session?.user ?? _currentUser()));
      });
    } catch (error) {
      // Supabase 초기화 전(테스트 등)에는 조용히 넘어간다.
      debugPrint('Auth observer listen skipped: $error');
    }
  }

  User? _currentUser() {
    final override = ProAccessLifecycleObserver.currentUserOverride;
    if (override != null) return override();
    try {
      return Supabase.instance.client.auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  /// 확인 메일 링크로 돌아와 이메일 인증이 완료됐으면 스낵바로 알린다.
  Future<void> _checkEmailVerified(User? user) async {
    if (user == null) return;
    final verified = await EmailVerificationStore.instance.consumeVerified(
      hasConfirmedEmail: user.emailConfirmedAt != null,
      email: user.email,
    );
    if (!verified) return;
    final s = AppStrings(AppLanguageController.instance.value);
    rootMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(s['emailVerifiedDone'], key: const ValueKey('email-verified-snack')),
        duration: const Duration(seconds: 5),
      ),
    );
    unawaited(ProAccessController.instance.refreshVip());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ProAccessController.instance.refreshVip());
      unawaited(_checkEmailVerified(_currentUser()));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class SetupNotice extends StatelessWidget {
  const SetupNotice({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s['appTitle'])),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(s['setupNoticeBody']),
        ),
      ),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _connecting = false;
  String? _error;
  AppMode? _mode;
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    _authSub = db.auth.onAuthStateChange.listen((state) {
      // 이메일 계정에서 로그아웃하면 모드 선택으로 돌아가고 다시 기기 자동 연결(익명) 상태가 된다.
      if (state.event == AuthChangeEvent.signedOut) {
        if (mounted) setState(() => _mode = null);
        WidgetsBinding.instance.addPostFrameCallback((_) => _ensureSession());
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureSession());
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  Future<void> _ensureSession() async {
    if (!mounted || _connecting || db.auth.currentUser != null) return;
    final s = AppStrings.of(context);
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      await db.auth.signInAnonymously();
    } on AuthException catch (e) {
      debugPrint('Auto-connect auth error: ${e.message}');
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = _localizeAuthError(
            e.message,
            fallback: s['autoConnectFailed'],
            language: s.language,
          );
        });
      }
      return;
    } catch (e) {
      debugPrint('Auto-connect error: $e');
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = _localizeGeneralError(e, fallback: s['autoConnectFailed'], language: s.language);
        });
      }
      return;
    }
    if (!mounted) return;
    if (db.auth.currentUser == null) {
      setState(() {
        _connecting = false;
        _error = s['autoConnectFailed'];
      });
      return;
    }
    setState(() => _connecting = false);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: db.auth.onAuthStateChange,
    builder: (context, snapshot) {
      final s = AppStrings.of(context);
      if (db.auth.currentUser != null) {
        final mode = _mode;
        if (mode == null) {
          return ModeSelectPage(onSelect: (selected) => setState(() => _mode = selected));
        }
        return HomePage(
          key: ValueKey('home-${mode.name}'),
          initialMode: mode,
          onExitMode: () => setState(() => _mode = null),
        );
      }
      if (_error != null) {
        return Scaffold(
          body: SafeArea(
            child: _ErrorView(message: _error!, onRetry: _ensureSession),
          ),
        );
      }
      return _LoadingView(message: s['autoConnecting']);
    },
  );
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController(), password = TextEditingController();
  bool signup = false, busy = false;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final s = AppStrings.of(context);
    final emailText = email.text.trim();
    final passwordText = password.text;
    if (emailText.isEmpty || !RegExp(r'^[^@\s]+@[^@\s]+$').hasMatch(emailText)) {
      _showSnack(context, s['emailInvalid']);
      return;
    }
    if (passwordText.length < 6) {
      _showSnack(context, s['passwordTooShort']);
      return;
    }
    setState(() => busy = true);
    try {
      if (signup) {
        final res = await db.auth.signUp(
          email: emailText,
          password: passwordText,
          emailRedirectTo: authDeepLink,
        );
        if (res.session == null) {
          // 확인 메일 링크로 돌아와 인증이 끝나면 완료 안내를 띄우기 위해 저장한다.
          await EmailVerificationStore.instance.markPending(emailText);
        }
        if (!mounted) return;
        _showSnack(
          context,
          res.session == null ? s['signupEmailSent'] : s['signupComplete'],
        );
      } else {
        await db.auth.signInWithPassword(email: emailText, password: passwordText);
      }
    } on AuthException catch (e) {
      debugPrint('Login error: ${e.message}');
      if (mounted) _showSnack(context, _localizeAuthError(e.message, language: s.language));
    } catch (e) {
      debugPrint('Login error: $e');
      if (mounted) _showSnack(context, _localizeGeneralError(e, language: s.language));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s['appTitle'])),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Icon(Icons.receipt_long, size: 64, color: Color(0xff176b55)),
            Text(s[signup ? 'signup' : 'login'], style: Theme.of(context).textTheme.headlineMedium),
            TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              decoration: InputDecoration(labelText: s['emailLabel'], hintText: s['emailHint']),
            ),
            TextField(
              controller: password,
              obscureText: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) {
                if (!busy) submit();
              },
              decoration: InputDecoration(
                labelText: s['passwordLabel'],
                helperText: s['passwordHelper'],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: busy ? null : submit,
              child: Text(busy ? s['processing'] : s[signup ? 'signUpButton' : 'login']),
            ),
            TextButton(
              onPressed: () => setState(() => signup = !signup),
              child: Text(s[signup ? 'backToLogin' : 'signup']),
            ),
          ],
        ),
      ),
    );
  }
}

class ModeSelectPage extends StatelessWidget {
  const ModeSelectPage({super.key, required this.onSelect});
  final ValueChanged<AppMode> onSelect;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s['appTitle'])),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 16),
            Text(s['modeSelectQuestion'], style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(s['modeSelectDescription']),
            const SizedBox(height: 24),
            _ModeCard(
              icon: Icons.person,
              title: AppMode.personal.title(s),
              description: s['personalModeDesc'],
              onTap: () => onSelect(AppMode.personal),
            ),
            const SizedBox(height: 16),
            _ModeCard(
              icon: Icons.business,
              title: AppMode.company.title(s),
              description: s['companyModeDesc'],
              onTap: () => onSelect(AppMode.company),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({required this.icon, required this.title, required this.description, required this.onTap});
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Row(
          children: [
            Icon(icon, size: 48, color: const Color(0xff176b55)),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(description),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    ),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.initialMode, this.onExitMode});
  final AppMode initialMode;
  final VoidCallback? onExitMode;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  int _refreshTick = 0;
  late AppMode mode = widget.initialMode;

  Future<({List<Map<String, dynamic>> rows, PersonalBudget budget})> load() async {
    final rows = await db
        .from('expenses')
        .select()
        .eq('expense_type', mode.expenseType)
        .order('used_on', ascending: false)
        .order('created_at', ascending: false);
    // 개인 모드 전용 고정 지출·월 용돈은 기기 로컬(shared_preferences)에서 읽는다.
    final budget = await PersonalBudgetStore.instance.load();
    return (rows: List<Map<String, dynamic>>.from(rows as List), budget: budget);
  }

  void _refreshAll() => setState(() => _refreshTick++);

  /// 개인 모드 전용 「고정 지출 & 월 용돈」 화면을 열고, 돌아오면 홈을 새로고침한다.
  Future<void> _openBudget() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const PersonalBudgetPage()),
    );
    if (mounted) _refreshAll();
  }

  Future<void> _openDetail(Map<String, dynamic> expense) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ExpenseDetailPage(expense: expense, mode: mode)),
    );
    if (changed == true && mounted) _refreshAll();
  }

  void _toggleMode() {
    setState(() {
      mode = mode.opposite;
      tab = 0;
      _refreshTick++;
    });
    final strings = AppStrings.of(context);
    _showSnack(context, strings.tr('switchedToMode', {'mode': mode.label(strings)}));
  }

  Future<void> _signOut() async {
    if (!await _confirmLogout(context) || !mounted) return;
    try {
      await db.auth.signOut();
      await ProAccessController.instance.refreshVip();
    } catch (e) {
      debugPrint('Sign out error: $e');
      if (!mounted) return;
      final strings = AppStrings.of(context);
      _showSnack(
        context,
        _localizeGeneralError(e, fallback: strings['logoutFailed'], language: strings.language),
      );
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: db.auth.onAuthStateChange,
    builder: (context, _) {
      final strings = AppStrings.of(context);
      final user = db.auth.currentUser;
      final canSignOut = user != null && !user.isAnonymous;
      final pages = [
        _dashboard(),
        // refreshTick이 바뀌면 목록만 다시 불러온다. 선택한 기간 필터(전체 등)는 유지된다.
        ExpensesPage(key: ValueKey('list-${mode.name}'), mode: mode, refreshTick: _refreshTick, onChanged: _refreshAll),
        ReceiptEntryPage(key: ValueKey('entry-${mode.name}'), mode: mode, onChanged: _refreshAll),
        StatisticsPage(key: ValueKey('stats-${mode.name}-$_refreshTick'), mode: mode),
        SettingsPage(key: ValueKey('settings-${mode.name}'), mode: mode),
      ];
      return Scaffold(
        appBar: AppBar(
          title: Text(strings['appTitle']),
          actions: [
            ActionChip(
              tooltip: strings['switchModeTooltip'],
              avatar: const Icon(Icons.swap_horiz, size: 18),
              label: Text(strings.tr('modeButtonLabel', {'mode': mode.label(strings)})),
              onPressed: _toggleMode,
            ),
            if (widget.onExitMode != null)
              IconButton(
                tooltip: strings['modeSelectScreen'],
                onPressed: widget.onExitMode,
                icon: const Icon(Icons.grid_view_outlined),
              ),
            // 익명 사용자는 로그아웃하면 새 익명 계정이 되어 기존 내역을 잃으므로 로그아웃 버튼을 숨긴다.
            if (canSignOut)
              IconButton(
                tooltip: strings['logout'],
                onPressed: _signOut,
                icon: const Icon(Icons.logout),
              ),
          ],
        ),
        body: pages[tab],
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            boxShadow: [BoxShadow(color: Color(0x146C6FA8), blurRadius: 16, offset: Offset(0, -4))],
          ),
          // 안드로이드 3버튼 내비 바 겹침 방지: SafeArea를 유지한다.
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 내비게이션 바 바로 위에 작은 배너 광고 1개. 광고가 없으면 공간을 차지하지 않는다.
                const AdBannerWidget(),
                NavigationBar(
                  backgroundColor: Colors.white,
                  surfaceTintColor: Colors.transparent,
                  selectedIndex: tab,
                  onDestinationSelected: (v) => setState(() => tab = v),
                  destinations: [
                    NavigationDestination(icon: const Icon(Icons.home_outlined), selectedIcon: const Icon(Icons.home_rounded), label: strings['navHome']),
                    NavigationDestination(icon: const Icon(Icons.receipt_long_outlined), selectedIcon: const Icon(Icons.receipt_long_rounded), label: strings['navExpenses']),
                    NavigationDestination(icon: const Icon(Icons.add_circle_outline_rounded), selectedIcon: const Icon(Icons.add_circle_rounded), label: strings['navEntry']),
                    NavigationDestination(icon: const Icon(Icons.bar_chart_outlined), selectedIcon: const Icon(Icons.bar_chart_rounded), label: strings['navStats']),
                    NavigationDestination(icon: const Icon(Icons.settings_outlined), selectedIcon: const Icon(Icons.settings_rounded), label: strings['navSettings']),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _dashboard() => FutureBuilder<({List<Map<String, dynamic>> rows, PersonalBudget budget})>(
    key: ValueKey('dashboard-${mode.name}-$_refreshTick'),
    future: load(),
    builder: (context, snap) {
      final strings = AppStrings.of(context);
      final lang = strings.language;
      final rows = snap.data?.rows ?? [];
      final budget = snap.data?.budget ?? PersonalBudget();
      final now = DateTime.now();
      final month = yearMonthKey(now);
      final current = rows.where((r) => (r['used_on']?.toString() ?? '').startsWith(month)).toList();
      final total = current.fold<int>(0, (a, r) => a + ((r['amount'] as num?)?.toInt() ?? 0));
      // 용돈 차감·사용률에는 '용돈' 체크된 개인 지출만 합산한다.
      // 기간 직접 지정이 켜져 있으면 그 기간(여러 달에 걸칠 수 있음) 합계를 쓴다.
      final allowanceSpent = mode == AppMode.personal
          ? sumAllowanceSpentForBudget(rows, month, budget)
          : 0;
      final dailyAverage = dailyAverageSpent(total, now.day);
      // 최다 지출 분야: 이번 달 금액 합계가 가장 큰 지출 종류.
      final categoryTotals = <String, int>{};
      for (final r in current) {
        final key = normalizeExpenseCategoryKey(r['category']?.toString());
        categoryTotals[key] = (categoryTotals[key] ?? 0) + ((r['amount'] as num?)?.toInt() ?? 0);
      }
      String? topCategory;
      var topAmount = 0;
      categoryTotals.forEach((key, value) {
        if (value > topAmount) {
          topAmount = value;
          topCategory = key;
        }
      });
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: RefreshIndicator(
            onRefresh: () async => _refreshAll(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                _heroCard(strings, total, budget, allowanceSpent, month),
                const SizedBox(height: 12),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _miniStat(
                          strings['homeStatReceipts'],
                          strings.tr('countUnit', {'n': current.length}),
                          Icons.receipt_long_rounded,
                          const Color(0xFF5B8DEF),
                          const Color(0xFFE9EEFF),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _miniStat(
                          strings['homeStatDailyAvg'],
                          formatWon(dailyAverage),
                          Icons.calendar_today_rounded,
                          const Color(0xFF3DBE9A),
                          const Color(0xFFE3F7F1),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _miniStat(
                          strings['homeStatTopCategory'],
                          topCategory == null ? '-' : categoryLabel(topCategory, lang),
                          topCategory == null ? Icons.category_rounded : expenseCategoryStyle(topCategory).icon,
                          topCategory == null ? PastelCandy.textSecondary : expenseCategoryStyle(topCategory).color,
                          topCategory == null ? const Color(0xFFEEF1F6) : expenseCategoryStyle(topCategory).softColor,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 8),
                  child: Text(
                    strings['dashboardRecent'],
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: PastelCandy.textPrimary),
                  ),
                ),
                if (snap.hasData && rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(strings['dashboardEmpty'], style: const TextStyle(color: PastelCandy.textSecondary)),
                  ),
                // 최근 지출은 이번 달에 저장된 것뿐 아니라 날짜와 상관없이 최근 5건을 보여 준다.
                ...rows.take(5).map(_recentTile),
                if (snap.hasError)
                  _ErrorView(
                    message: _localizeGeneralError(
                      snap.error,
                      fallback: strings['loadExpensesFailed'],
                      language: lang,
                    ),
                    onRetry: _refreshAll,
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );

  /// 홈 상단 히어로 카드: 스카이블루→인디고·바이올렛 그라데이션 + 이번 달 총지출 + 촬영 바로가기.
  /// 개인 모드에서는 남은 용돈 진행 바(월 수입 입력 시 남는 여유 금액까지)를 함께 보여 준다.
  Widget _heroCard(AppStrings strings, int total, PersonalBudget budget, int spent, String yearMonth) => Container(
    key: const ValueKey('home-hero-card'),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      gradient: PastelCandy.heroGradient,
      borderRadius: BorderRadius.circular(26),
      boxShadow: const [BoxShadow(color: Color(0x336C63FF), blurRadius: 22, offset: Offset(0, 10))],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          strings.tr('dashboardThisMonthExpense', {'mode': mode.label(strings)}),
          style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            '₩${money.format(total)}',
            style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -0.5),
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const ValueKey('home-take-photo-button'),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: PastelCandy.heroEnd,
              padding: const EdgeInsets.symmetric(vertical: 13),
              elevation: 0,
            ),
            onPressed: () => setState(() => tab = 2),
            icon: const Icon(Icons.camera_alt_rounded, size: 20),
            label: Text(strings['homeTakePhotoButton'], maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ),
        if (mode == AppMode.personal) ...[
          const SizedBox(height: 14),
          PersonalBudgetHeroSummary(mode: mode, budget: budget, spent: spent, yearMonth: yearMonth, onTap: _openBudget),
        ],
      ],
    ),
  );

  Widget _miniStat(String title, String value, IconData icon, Color color, Color soft) => Container(
    padding: const EdgeInsets.all(12),
    decoration: PastelCandy.cardDecoration(radius: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: soft, shape: BoxShape.circle),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(height: 8),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, color: PastelCandy.textSecondary, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: PastelCandy.textPrimary),
          ),
        ),
      ],
    ),
  );

  Widget _recentTile(Map<String, dynamic> r) {
    final lang = AppStrings.of(context).language;
    final category = r['category']?.toString();
    final rawPurpose = r['purpose']?.toString();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: PastelCandy.cardDecoration(radius: 18),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        onTap: () => _openDetail(r),
        leading: CategoryAvatar(category: category),
        title: Text(
          itemDisplayText(rawPurpose, lang),
          style: const TextStyle(fontWeight: FontWeight.w700, color: PastelCandy.textPrimary),
        ),
        subtitle: Text(
          '${r['used_on']} · ${categoryDisplayLabel(category, rawPurpose, lang)}',
          style: const TextStyle(color: PastelCandy.textSecondary, fontSize: 12),
        ),
        trailing: ExpenseTrailing(amount: (r['amount'] as num?)?.toInt() ?? 0),
      ),
    );
  }
}

class ReceiptEntryPage extends StatefulWidget {
  const ReceiptEntryPage({
    super.key,
    required this.mode,
    this.pickImageOverride,
    this.pickImagesOverride,
    this.onChanged,
  });
  final AppMode mode;

  /// 위젯 테스트에서 카메라/갤러리 플러그인 없이 사진 선택(1장)을 흉내 낼 때 사용한다.
  final Future<XFile?> Function(ImageSource source)? pickImageOverride;

  /// 위젯 테스트에서 '사진 불러오기'(1~5장) 선택을 흉내 낼 때 사용한다.
  final Future<List<XFile>> Function()? pickImagesOverride;

  /// 저장이 끝난 뒤 홈·내역·통계 화면을 새로고침하도록 부모에게 알린다.
  final VoidCallback? onChanged;

  @override
  State<ReceiptEntryPage> createState() => _ReceiptEntryPageState();
}

/// 일괄 판독 진행 문구에 쓰는 판독 종류.
enum _BatchScanKind {
  fast,
  ai;

  String label(AppStrings s) => s[this == _BatchScanKind.fast ? 'scanKindFast' : 'scanKindAi'];
}

class _ReceiptEntryPageState extends State<ReceiptEntryPage> {
  final picker = ImagePicker();
  final usedOn = TextEditingController(text: DateFormat('yyyy-MM-dd').format(DateTime.now()));
  final amount = TextEditingController();
  final merchant = TextEditingController();
  final purpose = TextEditingController();
  final place = TextEditingController();
  final memo = TextEditingController();
  File? image;
  String get expenseType => widget.mode.expenseType;
  String category = 'other';
  String ocrText = '';
  bool busy = false;
  bool scanned = false;
  bool aiBusy = false;
  bool aiFilled = false;

  /// 개인 모드 전용 '용돈' 체크 상태(기본값 true). 회사 모드에서는 쓰지 않는다.
  bool isAllowance = true;

  /// AI 정밀 판독 확인 창·보상형 광고를 띄우는 동안 버튼을 막는다.
  bool _aiPrompting = false;

  /// 2~5장 일괄 등록 카드 목록. 비어 있으면 기존 1장 입력 폼을 쓴다.
  final List<BatchReceiptItem> _batch = [];
  bool _batchBusy = false;
  bool _batchSaving = false;
  int _batchProgress = 0;
  int _batchTotal = 0;
  _BatchScanKind? _batchKind;

  bool get _isBatchMode => _batch.isNotEmpty;
  bool get _isCompany => widget.mode == AppMode.company;
  bool get _anyBusy => busy || aiBusy || _batchBusy || _batchSaving || _aiPrompting;

  /// Pro·VIP 여부(구독·VIP가 켜지면 AI 판독 문구와 광고 흐름이 바로 바뀐다).
  bool get _adFree => ProAccessController.instance.value.hasProAccess;

  @override
  void initState() {
    super.initState();
    ProAccessController.instance.addListener(_onProAccessChanged);
  }

  void _onProAccessChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    ProAccessController.instance.removeListener(_onProAccessChanged);
    usedOn.dispose();
    amount.dispose();
    merchant.dispose();
    purpose.dispose();
    place.dispose();
    memo.dispose();
    for (final item in _batch) {
      item.dispose();
    }
    _batch.clear();
    super.dispose();
  }

  /// 금액 입력칸의 현재 숫자 값. 쉼표나 공백이 섞여 있어도 숫자만 읽는다.
  int get amountValue => int.tryParse(amount.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  // ---------------------------------------------------------------- 사진 선택

  Future<void> choose(ImageSource source) async {
    if (_anyBusy) return;
    if (source == ImageSource.camera) {
      final loaded = await _loadImage(source);
      if (!loaded || !mounted) return;
      await _runFastScan();
      return;
    }
    await _applyPickedFiles(await _pickImages());
  }

  /// 갤러리에서 1~5장을 고른다. 5장을 넘겨 고르면 앞 5장만 쓴다.
  Future<List<XFile>> _pickImages() async {
    try {
      final override = widget.pickImagesOverride;
      if (override != null) return await override();
      final singleOverride = widget.pickImageOverride;
      if (singleOverride != null) {
        // 1장 선택만 흥내 내는 테스트/환경에서는 1장짜리 목록으로 처리한다.
        final picked = await singleOverride(ImageSource.gallery);
        return picked == null ? const <XFile>[] : <XFile>[picked];
      }
      return await picker.pickMultiImage(
        imageQuality: 85,
        maxWidth: 1600,
        maxHeight: 1600,
        limit: maxBatchReceipts,
      );
    } catch (e) {
      debugPrint('Multi-photo pick error: $e');
      if (mounted) {
        final s = AppStrings.of(context);
        _showSnack(
          context,
          _localizeGeneralError(e, fallback: s['photoLoadFailed'], language: s.language),
        );
      }
      return const <XFile>[];
    }
  }

  /// 고른 사진 장수에 따라 1장이면 기존 단일 입력 폼, 2장 이상이면 일괄 등록 카드로 전환한다.
  Future<void> _applyPickedFiles(List<XFile> picked, {bool ai = false}) async {
    if (picked.isEmpty || !mounted) return;
    final limited = limitReceiptImages(picked);
    if (limited.length < picked.length) _showSnack(context, AppStrings.of(context)['batchLimitNotice']);
    if (limited.length > 1) {
      _startBatch(limited);
      if (ai) {
        await _runBatchAiScan();
      } else {
        await _runBatchFastScan();
      }
      return;
    }
    setState(() {
      _clearBatchItems();
      image = File(limited.first.path);
      scanned = false;
      aiFilled = false;
      ocrText = '';
    });
    if (ai) {
      await runAiScan();
    } else {
      await _runFastScan();
    }
  }

  /// 사진 소스(카메라/갤러리)로 영수증 사진을 가져와 미리보기 상태에 반영한다.
  /// 사진을 가져오지 못하거나 사용자가 취소하면 false를 돌려준다.
  Future<bool> _loadImage(ImageSource source) async {
    XFile? picked;
    try {
      picked = widget.pickImageOverride != null
          ? await widget.pickImageOverride!(source)
          : await picker.pickImage(
              source: source,
              imageQuality: 85,
              maxWidth: 1600,
              maxHeight: 1600,
            );
    } catch (e) {
      debugPrint('Photo pick error: $e');
      if (mounted) {
        final s = AppStrings.of(context);
        _showSnack(
          context,
          _localizeGeneralError(
            e,
            fallback: source == ImageSource.camera ? s['cameraOpenFailed'] : s['photoLoadFailed'],
            language: s.language,
          ),
        );
      }
      return false;
    }
    final x = picked;
    if (x == null || !mounted) return false;
    setState(() {
      image = File(x.path);
      scanned = false;
      aiFilled = false;
    });
    return true;
  }

  /// 사진이 아직 없을 때 판독 버튼을 누르면 영수증 촬영 / 사진 불러오기 중 하나를 고르는 하단 시트를 띄운다.
  Future<ImageSource?> _pickImageSourceFromSheet() {
    final s = AppStrings.of(context);
    return showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(s['photoSheetTitle'], style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: Text(s['takePhoto']),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo),
              title: Text(s['loadPhotos']),
              subtitle: Text(s['loadPhotosSubtitle']),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// 사진이 없을 때 판독 버튼에서 호출한다.
  /// 시트로 촬영/불러오기 소스를 고른 뒤 사진을 가져와 선택한 판독을 바로 실행한다.
  Future<void> _chooseSourceAndScan({required bool ai}) async {
    if (_anyBusy) return;
    final source = await _pickImageSourceFromSheet();
    if (source == null || !mounted) return;
    if (source == ImageSource.gallery) {
      await _applyPickedFiles(await _pickImages(), ai: ai);
      return;
    }
    final loaded = await _loadImage(source);
    if (!loaded || !mounted) return;
    if (ai) {
      await runAiScan();
    } else {
      await _runFastScan();
    }
  }

  /// 미리보기 사진을 탭했을 때 전체 화면에서 확대·축소해 볼 수 있는 뷰어를 연다.
  void _openFullScreenImage() {
    final file = image;
    if (file == null) return;
    final s = AppStrings.of(context);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => FullScreenImageViewer(
          image: Image.file(
            file,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => Center(
              child: Text(s['photoDisplayFailed'], style: const TextStyle(color: Colors.white)),
            ),
          ),
        ),
      ),
    );
  }

  /// 일괄 등록 카드의 썸네일을 탭하면 같은 전체 화면 뷰어를 연다.
  void _openBatchImage(BatchReceiptItem item) {
    final s = AppStrings.of(context);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => FullScreenImageViewer(
          image: Image.file(
            item.file,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => Center(
              child: Text(s['photoDisplayFailed'], style: const TextStyle(color: Colors.white)),
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ 판독

  /// ML Kit 한국어 OCR로 영수증 글자를 읽고, 좌표로 같은 가로줄을 복원한다.
  Future<String> _recognizeWith(TextRecognizer recognizer, File file) async {
    final result = await recognizer.processImage(InputImage.fromFilePath(file.path));
    final boxes = <OcrLineBox>[];
    for (final block in result.blocks) {
      for (final line in block.lines) {
        final box = line.boundingBox;
        boxes.add(OcrLineBox(line.text, box.left, box.top, box.right, box.bottom));
      }
    }
    final reconstructed = reconstructReceiptText(boxes);
    return reconstructed.trim().isNotEmpty ? reconstructed : result.text;
  }

  /// 온디바이스 ML Kit 무료 빠른 판독을 실행해 규칙 기반으로 칸을 채운다.
  Future<void> _runFastScan() async {
    final file = image;
    if (file == null || _anyBusy) return;
    final s = AppStrings.of(context);
    setState(() {
      busy = true;
      scanned = false;
      aiFilled = false;
    });
    TextRecognizer? recognizer;
    try {
      recognizer = TextRecognizer(script: TextRecognitionScript.korean);
      final recognizedText = await _recognizeWith(recognizer, file);
      if (!mounted) return;
      _parse(recognizedText, s.language);
      setState(() {
        ocrText = recognizedText;
        scanned = true;
      });
      if (recognizedText.trim().isEmpty) {
        _showSnack(context, s['noTextFound']);
      }
    } catch (e) {
      debugPrint('Receipt OCR error: $e');
      if (mounted) {
        _showSnack(
          context,
          _localizeGeneralError(e, fallback: s['ocrFailed'], language: s.language),
        );
      }
    } finally {
      try {
        await recognizer?.close();
      } catch (e) {
        debugPrint('Receipt OCR close error: $e');
      }
      if (mounted) setState(() => busy = false);
    }
  }

  /// Gemini 정밀 판독 Edge Function 호출.
  static Future<dynamic> _invokeAnalyzeReceipt(Map<String, dynamic> body) async {
    final response = await db.functions.invoke('analyze-receipt', body: body);
    return response.data;
  }

  /// AI 정밀 판독 확인 창에 보여 줄 내용. 1장이면 간단하게 안내한다.
  static String aiScanDialogMessage(int count, AppStrings s) {
    if (count <= 1) return s['aiDialogMessageOne'];
    return s.tr('aiDialogMessageMany', {'n': count, 'max': maxBatchReceipts});
  }

  /// AI 정밀 판독 확인 창을 띄우고, 확인하면 보상형 광고를 틀어 준다.
  /// 광고를 끝까지 시청하면 true를 돌려준다(취소·중간 닫기·불러오기 실패는 false).
  Future<bool> _confirmAiScanWithAd(int count) async {
    if (_aiPrompting) return false;
    // Pro·VIP는 확인 창·광고 없이 바로 AI 정밀 판독을 진행한다.
    if (_adFree) return true;
    final s = AppStrings.of(context);
    setState(() => _aiPrompting = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(s['aiDialogTitle']),
          content: Text(aiScanDialogMessage(count, s)),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(s['cancel'])),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(s['watchAdAndScan']),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return false;
      final adResult = await AdService.instance.showRewardedAd();
      if (!mounted) return false;
      if (adResult == RewardedAdResult.rewarded) return true;
      if (adResult == RewardedAdResult.dismissed) {
        _showSnack(context, s['adNotCompleted']);
        return false;
      }
      _showSnack(context, s['adUnavailable']);
      return false;
    } finally {
      if (mounted) setState(() => _aiPrompting = false);
    }
  }

  /// AI 정밀 판독: 확인 창에서 광고를 끝까지 보면 선택한 1장을 바로 Gemini로 판독한다.
  /// 압축한 영수증 사진을 Gemini 정밀 판독 Edge Function으로 보내
  /// 사용 월/일·금액·상호명·지출 종류·품목을 자동으로 채운다.
  Future<void> runAiScan() async {
    final file = image;
    if (file == null) {
      _showSnack(context, AppStrings.of(context)['pickPhotoFirst']);
      return;
    }
    if (_anyBusy) return;
    final s = AppStrings.of(context);
    final proceed = await _confirmAiScanWithAd(1);
    if (!proceed || !mounted) return;
    setState(() => aiBusy = true);
    try {
      final result = await ReceiptAiService.analyzeFile(
        file,
        invoke: _invokeAnalyzeReceipt,
        language: s.language,
      );
      if (!mounted) return;
      setState(() {
        _applyAiResult(result, s.language);
        aiFilled = true;
      });
      _showSnack(context, s['aiFilled']);
    } on ReceiptAiException catch (e) {
      if (mounted) _showSnack(context, e.message);
    } catch (e) {
      debugPrint('AI scan error: $e');
      if (mounted) {
        _showSnack(context, _localizeGeneralError(e, fallback: s['aiFailed'], language: s.language));
      }
    } finally {
      if (mounted) setState(() => aiBusy = false);
    }
  }

  /// AI 정밀 판독 결과를 입력칸에 반영한다. 판독하지 못한 값은 기존 입력을 유지한다.
  void _applyAiResult(ReceiptAiResult result, AppLanguage language) {
    if (result.usedOn.isNotEmpty) usedOn.text = result.usedOn;
    if (result.amount > 0) amount.text = money.format(result.amount);
    if (result.merchantName.isNotEmpty) merchant.text = result.merchantName;
    final mapping = mapAiCategoryToApp(
      aiCategory: result.category,
      customCategory: result.customCategory,
      purpose: result.purpose,
    );
    category = mapping.category;
    if (result.purpose.isNotEmpty) {
      purpose.text = formatItemDisplay(result.purpose, language);
    }
  }

  void _parse(String text, AppLanguage language) {
    final parsedDate = parseUsedOn(text);
    if (parsedDate != null) usedOn.text = parsedDate;

    final parsedAmount = parseAmount(text);
    amount.text = parsedAmount == null ? '' : money.format(parsedAmount);

    final item = parseItem(text);
    if (item != null) purpose.text = formatItemDisplay(item, language);

    category = suggestCategory(text);
    merchant.text = parseMerchant(text) ?? '';
  }

  // -------------------------------------------------------------- 일괄 등록

  void _startBatch(List<XFile> files) {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    setState(() {
      _clearBatchItems();
      _resetSingleForm();
      for (final (index, file) in files.indexed) {
        _batch.add(BatchReceiptItem(number: index + 1, file: File(file.path), defaultDate: today));
      }
      _batchProgress = 0;
      _batchTotal = _batch.length;
      _batchKind = null;
    });
  }

  /// 일괄 카드 목록을 비운다. 화면에서 빠진 뒤에 입력칸을 정리한다.
  void _clearBatchItems() {
    final removed = List<BatchReceiptItem>.from(_batch);
    _batch.clear();
    _batchProgress = 0;
    _batchTotal = 0;
    _batchKind = null;
    if (removed.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final item in removed) {
        item.dispose();
      }
    });
  }

  void _resetSingleForm() {
    image = null;
    ocrText = '';
    scanned = false;
    aiFilled = false;
    usedOn.text = DateFormat('yyyy-MM-dd').format(DateTime.now());
    amount.clear();
    merchant.clear();
    purpose.clear();
    place.clear();
    memo.clear();
    category = 'other';
    isAllowance = true;
  }

  void _resetBatch() {
    if (_anyBusy) return;
    setState(_clearBatchItems);
  }

  void _renumberBatch() {
    for (var i = 0; i < _batch.length; i++) {
      _batch[i].number = i + 1;
    }
  }

  void _removeBatchItem(BatchReceiptItem item) {
    if (_anyBusy) return;
    final removing = _batch.contains(item) ? item : null;
    setState(() {
      _batch.remove(item);
      _renumberBatch();
      _batchTotal = _batch.length;
    });
    if (removing == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => removing.dispose());
  }

  /// 일괄 등록 중에 사진을 더 넣는다(합계 5장까지).
  Future<void> _appendMoreImages() async {
    if (_anyBusy) return;
    final picked = await _pickImages();
    if (picked.isEmpty || !mounted) return;
    final room = maxBatchReceipts - _batch.length;
    if (room <= 0) {
      _showSnack(context, AppStrings.of(context)['batchMaxPhotos']);
      return;
    }
    final limited = picked.take(room).toList(growable: false);
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    setState(() {
      for (final file in limited) {
        _batch.add(BatchReceiptItem(number: _batch.length + 1, file: File(file.path), defaultDate: today));
      }
      _batchTotal = _batch.length;
    });
    if (picked.length > room) _showSnack(context, AppStrings.of(context)['batchLimitNotice']);
    await _runBatchFastScan(onlyPending: true);
  }

  List<BatchReceiptItem> _batchTargets({required bool onlyPending}) => onlyPending
      ? _batch.where((item) => item.status == BatchReceiptStatus.pending).toList()
      : List<BatchReceiptItem>.of(_batch);

  /// 일괄 빠른 판독: 광고 없음 · 횟수 차감 없음. 사진을 순서대로 온디바이스 판독한다.
  Future<void> _runBatchFastScan({bool onlyPending = false}) async {
    if (_anyBusy) return;
    final s = AppStrings.of(context);
    final targets = _batchTargets(onlyPending: onlyPending);
    if (targets.isEmpty) return;
    setState(() {
      _batchBusy = true;
      _batchKind = _BatchScanKind.fast;
      _batchProgress = 0;
      _batchTotal = targets.length;
      for (final item in targets) {
        item.message = null;
      }
    });
    TextRecognizer? recognizer;
    try {
      recognizer = TextRecognizer(script: TextRecognitionScript.korean);
      for (var i = 0; i < targets.length; i++) {
        final item = targets[i];
        if (!mounted) return;
        setState(() {
          item.status = BatchReceiptStatus.scanning;
          _batchProgress = i + 1;
        });
        try {
          final text = await _recognizeWith(recognizer, item.file);
          if (!mounted) return;
          setState(() {
            if (text.trim().isEmpty) {
              item.status = BatchReceiptStatus.failure;
              item.message = s['batchNoText'];
            } else {
              item.applyOcr(text, language: s.language);
              item.status = BatchReceiptStatus.success;
              item.message = null;
            }
          });
        } catch (e) {
          debugPrint('Batch quick scan error: $e');
          if (!mounted) return;
          setState(() {
            item.status = BatchReceiptStatus.failure;
            item.message = s['batchOcrFailed'];
          });
        }
      }
      if (!mounted) return;
      final failed = targets.where((item) => item.status == BatchReceiptStatus.failure).length;
      if (failed > 0) {
        _showSnack(
          context,
          s.tr('batchFastSummary', {'ok': targets.length - failed, 'failed': failed}),
        );
      }
    } finally {
      try {
        await recognizer?.close();
      } catch (e) {
        debugPrint('Receipt OCR close error: $e');
      }
      if (mounted) {
        setState(() {
          _batchBusy = false;
          _batchKind = null;
        });
      }
    }
  }

  /// 일괄 AI 정밀 판독: 확인 창에서 광고를 끝까지 보면 현재 선택된 N장(최대 5장)을 순서대로 Gemini로 판독한다.
  Future<void> _runBatchAiScan() async {
    if (_anyBusy) return;
    final s = AppStrings.of(context);
    final targets = _batchTargets(onlyPending: false);
    if (targets.isEmpty) return;
    final proceed = await _confirmAiScanWithAd(targets.length);
    if (!proceed || !mounted) return;
    setState(() {
      _batchBusy = true;
      _batchKind = _BatchScanKind.ai;
      _batchProgress = 0;
      _batchTotal = targets.length;
      for (final item in targets) {
        item.message = null;
      }
    });
    var succeeded = 0;
    var failed = 0;
    try {
      for (var i = 0; i < targets.length; i++) {
        final item = targets[i];
        if (!mounted) return;
        setState(() {
          item.status = BatchReceiptStatus.scanning;
          _batchProgress = i + 1;
        });
        try {
          final result = await ReceiptAiService.analyzeFile(
            item.file,
            invoke: _invokeAnalyzeReceipt,
            language: s.language,
          );
          if (!mounted) return;
          setState(() {
            item.applyAi(result, language: s.language);
            item.status = BatchReceiptStatus.success;
            item.message = null;
          });
          succeeded++;
        } on ReceiptAiException catch (e) {
          failed++;
          if (!mounted) return;
          setState(() {
            item.status = BatchReceiptStatus.failure;
            item.message = e.message;
          });
        } catch (e) {
          debugPrint('Batch AI scan error: $e');
          failed++;
          if (!mounted) return;
          setState(() {
            item.status = BatchReceiptStatus.failure;
            item.message = _localizeGeneralError(e, fallback: s['aiFailed'], language: s.language);
          });
        }
      }
      if (!mounted) return;
      _showSnack(
        context,
        failed == 0
            ? s.tr('batchAiComplete', {'n': succeeded})
            : s.tr('batchAiMixed', {'ok': succeeded, 'failed': failed}),
      );
    } finally {
      if (mounted) {
        setState(() {
          _batchBusy = false;
          _batchKind = null;
        });
      }
    }
  }

  // ------------------------------------------------------------------ 저장

  /// 저장 직전에 기기 자동 연결(익명 로그인) 상태를 확인하고 사용자 id를 돌려준다.
  Future<String?> _ensureUser() async {
    final userId = await ReceiptSaveService.ensureUserId();
    if (userId == null && mounted) {
      _showSnack(context, AppStrings.of(context)['userNotConnected']);
    }
    return userId;
  }

  Future<void> save() async {
    if (busy) return;
    final s = AppStrings.of(context);
    final usedOnText = usedOn.text.trim();
    // 사용 월/일과 금액만 필수이고, 품목·사용 장소는 비워 둔 채로 저장해도 된다.
    final problem = validateExpenseFields(
      usedOn: usedOnText,
      amount: amountValue,
      language: s.language,
    );
    if (problem != null) {
      _showSnack(context, problem);
      return;
    }
    final amountToSave = amountValue;
    setState(() => busy = true);
    try {
      final userId = await _ensureUser();
      if (userId == null) return;
      final expenseId = await ReceiptSaveService.save(
        ReceiptSavePayload(
          userId: userId,
          expenseType: expenseType,
          usedOn: usedOnText,
          amount: amountToSave,
          merchantName: merchant.text.trim(),
          category: category,
          purpose: buildStoredPurpose(purpose.text.trim()),
          ocrText: ocrText,
          ocrStatus: aiFilled ? 'ai_gemini' : (scanned ? 'local_ocr' : 'manual'),
          categorySource: aiFilled ? 'ai_gemini' : (scanned ? 'ocr_rule_suggestion' : 'manual'),
          place: place.text.trim(),
          memo: memo.text.trim(),
          image: image,
        ),
        language: s.language,
      );
      // 개인 모드에서만 '용돈' 체크 상태를 기기 로컬에 기록한다(DB 스키마 변경 없음).
      if (!_isCompany) {
        await PersonalBudgetStore.instance.setAllowance(expenseId, isAllowance);
      }
      if (!mounted) return;
      final outOfMonthHint = _isOutsideCurrentMonth(usedOnText) ? s['savedOutOfMonthSuffix'] : '';
      _showSnack(context, '${s['savedReceipt']}$outOfMonthHint');
      setState(_resetSingleForm);
      widget.onChanged?.call();
    } on ReceiptSaveException catch (e) {
      if (mounted) _showSnack(context, e.message);
    } catch (e) {
      debugPrint('Save error: $e');
      if (mounted) {
        _showSnack(context, _localizeGeneralError(e, fallback: s['saveFailed'], language: s.language));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// N장 전체 저장: 카드마다 Storage 업로드 + receipts insert + expenses insert를 순서대로 처리한다.
  Future<void> _saveBatch() async {
    if (_anyBusy) return;
    final s = AppStrings.of(context);
    final problems = <String>[];
    for (final item in _batch) {
      final problem = item.validate(language: s.language);
      if (problem != null) {
        problems.add(s.tr('photoNumberReason', {'n': item.number, 'reason': problem}));
      }
    }
    if (problems.isNotEmpty) {
      _showSnack(context, problems.join('\n'));
      return;
    }
    setState(() => _batchSaving = true);
    try {
      final userId = await _ensureUser();
      if (userId == null) return;
      final savedItems = <BatchReceiptItem>[];
      final failedNumbers = <String>[];
      for (final item in List<BatchReceiptItem>.of(_batch)) {
        try {
          final expenseId = await ReceiptSaveService.save(
            ReceiptSavePayload(
              userId: userId,
              expenseType: expenseType,
              usedOn: item.usedOn.text.trim(),
              amount: item.amountValue,
              merchantName: item.merchant.text.trim(),
              category: item.category,
              purpose: item.storedPurpose,
              ocrText: item.ocrText,
              ocrStatus: item.status == BatchReceiptStatus.success ? item.ocrStatus : 'manual',
              categorySource: item.status == BatchReceiptStatus.success ? item.categorySource : 'manual',
              place: item.place.text.trim(),
              memo: item.memo.text.trim(),
              image: item.file,
            ),
            language: s.language,
          );
          // 개인 모드에서만 카드별 '용돈' 체크 상태를 기기 로컬에 기록한다.
          if (!_isCompany) {
            await PersonalBudgetStore.instance.setAllowance(expenseId, item.isAllowance);
          }
          savedItems.add(item);
        } catch (e) {
          debugPrint('Batch save error: $e');
          failedNumbers.add(s.tr('photoNumberShort', {'n': item.number}));
        }
      }
      final outOfMonth = savedItems.any((item) => _isOutsideCurrentMonth(item.usedOn.text));
      final outOfMonthHint = outOfMonth ? s['batchSavedOutOfMonthSuffix'] : '';
      if (!mounted) return;
      if (failedNumbers.isEmpty) {
        _showSnack(context, '${s.tr('batchSaved', {'n': savedItems.length})}$outOfMonthHint');
        setState(_clearBatchItems);
        widget.onChanged?.call();
        return;
      }
      final removed = List<BatchReceiptItem>.from(savedItems);
      setState(() {
        for (final item in removed) {
          _batch.remove(item);
        }
        _renumberBatch();
        _batchTotal = _batch.length;
      });
      if (removed.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          for (final item in removed) {
            item.dispose();
          }
        });
      }
      _showSnack(
        context,
        s.tr('batchPartialSaved', {
              'saved': savedItems.length,
              'failed': failedNumbers.join(', '),
            }) +
            outOfMonthHint,
      );
    } catch (e) {
      debugPrint('Batch save error: $e');
      if (mounted) {
        _showSnack(context, _localizeGeneralError(e, fallback: s['saveFailed'], language: s.language));
      }
    } finally {
      if (mounted) setState(() => _batchSaving = false);
    }
  }

  // ------------------------------------------------------------------ 화면

  @override
  Widget build(BuildContext context) => _isBatchMode ? _buildBatchView(context) : _buildSingleView(context);

  Widget _buildSingleView(BuildContext context) {
    final s = AppStrings.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          s.tr('entryTitle', {'mode': widget.mode.label(s)}),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: (busy || aiBusy) ? null : () => choose(ImageSource.camera),
                icon: const Icon(Icons.camera_alt),
                label: Text(s['takePhoto']),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: (busy || aiBusy) ? null : () => choose(ImageSource.gallery),
                icon: const Icon(Icons.photo),
                label: Text(s['loadPhotos']),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          s['batchHint'],
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
        if (image != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: GestureDetector(
              onTap: _openFullScreenImage,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Image.file(
                        image!,
                        height: 150,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) => SizedBox(
                          height: 150,
                          child: Center(child: Text(s['photoDisplayFailed'])),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: fullScreenHintBadge(context),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          const SizedBox(height: 12),
        // 사진 미리보기 바로 아래(사진이 없으면 촬영/불러오기 버튼 바로 아래)에
        // 무료 빠른 판독 / AI 정밀 판독 버튼을 항상 나란히 둔다.
        ReceiptScanButtons(
          busy: busy,
          aiBusy: aiBusy,
          adFree: _adFree,
          onFastScan: (busy || aiBusy)
              ? null
              : (image == null ? () => _chooseSourceAndScan(ai: false) : _runFastScan),
          onAiScan: (busy || aiBusy)
              ? null
              : (image == null ? () => _chooseSourceAndScan(ai: true) : runAiScan),
        ),
        const SizedBox(height: 8),
        if (busy || aiBusy) const LinearProgressIndicator(),
        if (aiFilled)
          Text(s['aiScanCompleteCheck'], style: const TextStyle(color: Colors.green))
        else if (scanned)
          Text(s['fastScanCompleteCheck'], style: const TextStyle(color: Colors.green)),
        _field(s['fieldUsedOnEntry'], usedOn, hint: s['hintDate']),
        _field(s['fieldAmountEntry'], amount, numeric: true),
        _field(s['fieldMerchantEntry'], merchant),
        const SizedBox(height: 8),
        _categoryField(
          s['fieldCategoryEntry'],
          category,
          (value) => setState(() => category = value),
        ),
        _field(s['fieldItemEntry'], purpose, hint: s['hintItem']),
        if (!_isCompany)
          AllowanceCheckboxField(
            key: const ValueKey('allowance-checkbox-single'),
            value: isAllowance,
            onChanged: (busy || aiBusy) ? null : (value) => setState(() => isAllowance = value),
          ),
        if (expenseType == 'company') ...[
          _field(s['fieldPlaceEntry'], place, hint: s['hintPlace']),
          _field(s['fieldMemoEntry'], memo, hint: s['hintMemo']),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: (busy || aiBusy) ? null : save,
          icon: const Icon(Icons.save_outlined),
          label: Text(busy ? s['saving'] : s['saveToCloud']),
        ),
        const SizedBox(height: 8),
        Text(s['categoryFootnote'], style: const TextStyle(fontSize: 12, color: Colors.grey)),
      ],
        ),
      ),
    );
  }

  Widget _buildBatchView(BuildContext context) {
    final s = AppStrings.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          s.tr('batchTitle', {'mode': widget.mode.label(s)}),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                s.tr('batchSelected', {'n': _batch.length}),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            TextButton.icon(
              onPressed: _anyBusy ? null : _appendMoreImages,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
              label: Text(s['addPhotos']),
            ),
            TextButton.icon(
              onPressed: _anyBusy ? null : _resetBatch,
              icon: const Icon(Icons.close, size: 18),
              label: Text(s['cancel']),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ReceiptScanButtons(
          busy: _batchBusy && _batchKind == _BatchScanKind.fast,
          aiBusy: _batchBusy && _batchKind == _BatchScanKind.ai,
          adFree: _adFree,
          onFastScan: _anyBusy ? null : () => _runBatchFastScan(),
          onAiScan: _anyBusy ? null : _runBatchAiScan,
        ),
        if (_batchBusy) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(value: _batchTotal > 0 ? _batchProgress / _batchTotal : null),
          const SizedBox(height: 4),
          Text(
            s.tr('scanProgress', {
              'kind': (_batchKind ?? _BatchScanKind.fast).label(s),
              'i': _batchProgress,
              'total': _batchTotal,
            }),
          ),
        ],
        if (_batchSaving) ...[
          const SizedBox(height: 10),
          const LinearProgressIndicator(),
          const SizedBox(height: 4),
          Text(s['saving']),
        ],
        for (final item in _batch) ...[
          const SizedBox(height: 12),
          _batchCard(item),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _anyBusy ? null : _saveBatch,
          icon: const Icon(Icons.save_outlined),
          label: Text(_batchSaving ? s['saving'] : s.tr('batchSaveAll', {'n': _batch.length})),
        ),
        const SizedBox(height: 8),
        Text(s['batchFootnote'], style: const TextStyle(fontSize: 12, color: Colors.grey)),
      ],
        ),
      ),
    );
  }

  Widget _batchCard(BatchReceiptItem item) {
    final s = AppStrings.of(context);
    final statusColor = switch (item.status) {
      BatchReceiptStatus.pending => Colors.grey,
      BatchReceiptStatus.scanning => Colors.blue,
      BatchReceiptStatus.success => Colors.green,
      BatchReceiptStatus.failure => Theme.of(context).colorScheme.error,
    };
    return Card(
      key: ValueKey('batch-card-${item.number}'),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: () => _openBatchImage(item),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 76,
                      height: 76,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.file(
                            item.file,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) => const ColoredBox(
                              color: Color(0xffe8e8e8),
                              child: Icon(Icons.receipt_long, color: Colors.grey),
                            ),
                          ),
                          Align(
                            alignment: Alignment.bottomRight,
                            child: Container(
                              margin: const EdgeInsets.all(4),
                              padding: const EdgeInsets.all(2),
                              decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                              child: const Icon(Icons.zoom_in, size: 14, color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.tr('photoNumber', {'n': item.number}),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: statusColor.withAlpha(30),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          item.status.label(s.language),
                          style: TextStyle(fontSize: 12, color: statusColor, fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (item.message != null) ...[
                        const SizedBox(height: 4),
                        Text(item.message!, style: TextStyle(fontSize: 11, color: statusColor)),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: s['removePhotoTooltip'],
                  onPressed: _anyBusy ? null : () => _removeBatchItem(item),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            _batchField(s['fieldUsedOn'], item.usedOn, hint: s['hintDate']),
            _batchField(s['fieldAmount'], item.amount, numeric: true),
            _batchField(s['fieldMerchant'], item.merchant),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s['fieldCategory'], style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(height: 6),
                  CategoryChips(
                    selected: item.category,
                    enabled: !(_batchBusy || _batchSaving),
                    onSelected: (value) => setState(() => item.category = value),
                  ),
                ],
              ),
            ),
            _batchField(s['fieldItem'], item.purpose, hint: s['hintItem']),
            if (!_isCompany)
              AllowanceCheckboxField(
                key: ValueKey('allowance-checkbox-${item.number}'),
                value: item.isAllowance,
                onChanged: (_batchBusy || _batchSaving)
                    ? null
                    : (value) => setState(() => item.isAllowance = value),
              ),
            if (_isCompany) ...[
              _batchField(s['fieldPlace'], item.place, hint: s['hintPlace']),
              _batchField(s['fieldMemo'], item.memo, hint: s['hintMemo']),
            ],
          ],
        ),
      ),
    );
  }

  Widget _categoryField(String label, String selected, ValueChanged<String> onSelected) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 6),
        CategoryChips(selected: selected, onSelected: onSelected),
      ],
    ),
  );

  Widget _batchField(String label, TextEditingController controller, {bool numeric = false, String? hint}) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: TextFormField(
      controller: controller,
      enabled: !(_batchBusy || _batchSaving),
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      decoration: InputDecoration(labelText: label, hintText: hint, isDense: true, border: const OutlineInputBorder()),
    ),
  );

  Widget _field(String label, TextEditingController controller, {bool numeric = false, String? hint}) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: TextFormField(
      controller: controller,
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      decoration: InputDecoration(labelText: label, hintText: hint, border: const OutlineInputBorder()),
    ),
  );
}

/// 개인 모드 전용 '용돈' 체크박스 (품목 입력칸 바로 아래 작은 체크박스).
/// 회사 모드에서는 호출하지 않아 절대 보이지 않는다.
class AllowanceCheckboxField extends StatelessWidget {
  const AllowanceCheckboxField({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final enabled = onChanged != null;
    return Padding(
      padding: const EdgeInsets.only(top: 4, left: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: enabled ? () => onChanged!(!value) : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 30,
              height: 30,
              child: Checkbox(
                value: value,
                onChanged: enabled ? (v) => onChanged!(v ?? true) : null,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              s['allowanceCheckboxLabel'],
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: enabled ? PastelCandy.textPrimary : PastelCandy.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 고정 8개 지출 종류를 칩으로 나열해 하나만 고르게 한다(자유 입력 없음).
class CategoryChips extends StatelessWidget {
  const CategoryChips({
    super.key,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
  });

  final String selected;
  final ValueChanged<String>? onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final current = normalizeExpenseCategoryKey(selected);
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final key in expenseCategoryKeys)
          _categoryChip(key, current == key, s),
      ],
    );
  }

  /// 8종 지출 종류 칩: 지출 종류 고유 파스텔 컬러·아이콘을 적용한다.
  Widget _categoryChip(String key, bool isSelected, AppStrings s) {
    final style = expenseCategoryStyle(key);
    return ChoiceChip(
      key: ValueKey('category-chip-$key'),
      avatar: Icon(style.icon, size: 17, color: isSelected ? Colors.white : style.color),
      showCheckmark: false,
      label: Text(categoryLabel(key, s.language)),
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : style.deepText,
        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
      ),
      selected: isSelected,
      selectedColor: style.color,
      backgroundColor: style.softColor,
      side: BorderSide(color: isSelected ? style.color : style.softColor),
      onSelected: (enabled && onSelected != null) ? (_) => onSelected!(key) : null,
    );
  }
}

/// 영수증 사진 미리보기 아래(사진이 없으면 촬영/불러오기 버튼 바로 아래)에 나란히 표시되는 두 판독 버튼.
/// 1) 빠른 판독 — 온디바이스 ML Kit 재판독 (무료 기본 스캐너)
/// 2) AI 정밀 판독 — 보통은 짧은 광고를 끝까지 보고 1~5장을 Gemini로 판독하고,
///    Pro·VIP([adFree])이면 광고 없이 바로 판독한다.
class ReceiptScanButtons extends StatelessWidget {
  const ReceiptScanButtons({
    super.key,
    required this.onFastScan,
    required this.onAiScan,
    this.busy = false,
    this.aiBusy = false,
    this.adFree = false,
  });

  final VoidCallback? onFastScan;
  final VoidCallback? onAiScan;
  final bool busy;
  final bool aiBusy;

  /// Pro·VIP: AI 정밀 판독이 광고 없이 바로 실행되는 상태.
  final bool adFree;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: onFastScan,
                icon: busy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.bolt),
                label: Text(
                  s['fastScanButton'],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                s['fastScanSubtitle'],
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                onPressed: onAiScan,
                icon: aiBusy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.auto_awesome),
                label: Text(
                  s['aiScanButton'],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                adFree ? s['aiScanSubtitlePro'] : s['aiScanSubtitle'],
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 영수증 사진 미리보기 위에 올려 두는 작은 '전체 보기' 힌트 배지.
Widget fullScreenHintBadge(BuildContext context) {
  final s = AppStrings.of(context);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.zoom_in, size: 14, color: Colors.white),
        const SizedBox(width: 4),
        Text(s['fullScreenHint'], style: const TextStyle(fontSize: 11, color: Colors.white)),
      ],
    ),
  );
}

/// 영수증 이미지를 검은 배경의 전체 화면에서 확대·축소(핀치 줌)해 볼 수 있는 뷰어.
/// 우상단 X 버튼(또는 시스템 뒤로 가기)으로 닫는다.
class FullScreenImageViewer extends StatelessWidget {
  const FullScreenImageViewer({super.key, required this.image});

  final Widget image;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text(s['receiptPhotoTitle']),
        actions: [
          IconButton(
            tooltip: s['close'],
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
      body: SafeArea(
        child: InteractiveViewer(
          minScale: 0.8,
          maxScale: 4.0,
          child: Center(child: image),
        ),
      ),
    );
  }
}

/// 지출 목록 항목 오른쪽의 금액과 수정 진입 아이콘.
/// 항목(또는 아이콘)을 누르면 상세 화면에서 수정·삭제·영수증 사진 전체 보기를 할 수 있다.
class ExpenseTrailing extends StatelessWidget {
  const ExpenseTrailing({super.key, required this.amount});
  final int amount;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '₩${money.format(amount)}',
          style: const TextStyle(fontWeight: FontWeight.w800, color: PastelCandy.textPrimary),
        ),
        const SizedBox(width: 6),
        Tooltip(
          message: s['editDeleteTooltip'],
          child: const Icon(Icons.edit_outlined, size: 18, color: PastelCandy.primary),
        ),
      ],
    );
  }
}

enum _ExpensePeriod { thisMonth, lastMonth, all, custom }

class ExpensesPage extends StatefulWidget {
  const ExpensesPage({super.key, required this.mode, this.onChanged, this.refreshTick = 0});
  final AppMode mode;
  final VoidCallback? onChanged;

  /// 부모(홈)가 저장·수정·삭제를 알리면 값이 올라가고, 목록만 다시 불러온다.
  /// 선택한 기간 필터(전체 등)는 그대로 유지된다.
  final int refreshTick;
  @override
  State<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends State<ExpensesPage> {
  _ExpensePeriod period = _ExpensePeriod.thisMonth;
  DateTime? customStart;
  DateTime? customEnd;
  bool newestFirst = true;
  bool exporting = false;
  late Future<List<Map<String, dynamic>>> _future;

  /// 개인 지출 중 '용돈' 체크를 해제한 지출 ID 목록(입력 화면에서 보여 줄 배지용).
  Set<String> _nonAllowanceIds = {};

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(covariant ExpensesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      _future = _load();
    }
  }

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  /// 전체 보기일 때는 null(기간 제한 없음).
  (DateTime, DateTime)? get _range {
    final now = DateTime.now();
    switch (period) {
      case _ExpensePeriod.thisMonth:
        return (DateTime(now.year, now.month, 1), DateTime(now.year, now.month + 1, 0));
      case _ExpensePeriod.lastMonth:
        return (DateTime(now.year, now.month - 1, 1), DateTime(now.year, now.month, 0));
      case _ExpensePeriod.all:
        return null;
      case _ExpensePeriod.custom:
        final start = customStart ?? DateTime(now.year, now.month, 1);
        final end = customEnd ?? _today;
        return start.isAfter(end) ? (end, start) : (start, end);
    }
  }

  String _dateText(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

  String _periodText(AppStrings s) {
    final range = _range;
    if (range == null) return s['periodAll'];
    return '${_dateText(range.$1)} ~ ${_dateText(range.$2)}';
  }

  Future<List<Map<String, dynamic>>> _load() async {
    var query = db.from('expenses').select().eq('expense_type', widget.mode.expenseType);
    final range = _range;
    if (range != null) {
      query = query.gte('used_on', _dateText(range.$1)).lte('used_on', _dateText(range.$2));
    }
    final rows = await query
        .order('used_on', ascending: !newestFirst)
        .order('created_at', ascending: !newestFirst);
    final budget = await PersonalBudgetStore.instance.load();
    _nonAllowanceIds = budget.nonAllowanceExpenseIds;
    return List<Map<String, dynamic>>.from(rows as List);
  }

  void _reload() {
    setState(() => _future = _load());
  }

  Future<void> _openDetail(Map<String, dynamic> expense) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ExpenseDetailPage(expense: expense, mode: widget.mode)),
    );
    if (changed != true) return;
    if (widget.onChanged != null) {
      // 대시보드·내역·통계를 한 번에 새로고침한다(부모가 이 페이지를 새로 만든다).
      widget.onChanged!();
    } else if (mounted) {
      _reload();
    }
  }

  void _selectPeriod(_ExpensePeriod value) {
    if (value == _ExpensePeriod.custom) {
      _pickCustomRange();
      return;
    }
    setState(() {
      period = value;
      _future = _load();
    });
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final s = AppStrings.of(context);
    final initialStart = customStart ?? DateTime(now.year, now.month, 1);
    final start = await showDatePicker(
      context: context,
      locale: s.language.locale,
      initialDate: initialStart,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: s['datePickerStartHelp'],
      cancelText: s['cancel'],
      confirmText: s['datePickerNext'],
    );
    if (start == null || !mounted) return;
    final initialEnd = (customEnd != null && !customEnd!.isBefore(start)) ? customEnd! : start;
    final end = await showDatePicker(
      context: context,
      locale: s.language.locale,
      initialDate: initialEnd,
      firstDate: start,
      lastDate: DateTime(2100),
      helpText: s['datePickerEndHelp'],
      cancelText: s['cancel'],
      confirmText: s['confirm'],
    );
    if (end == null || !mounted) return;
    setState(() {
      period = _ExpensePeriod.custom;
      customStart = start;
      customEnd = end;
      _future = _load();
    });
  }

  Future<void> _exportExcel() async {
    if (exporting) return;
    final s = AppStrings.of(context);
    setState(() => exporting = true);
    try {
      final rows = await _future;
      if (!mounted) return;
      if (rows.isEmpty) {
        _showSnack(context, s['noExpensesToExport']);
        return;
      }
      final bytes = buildExpensesWorkbook(rows, language: s.language);
      final dir = await getTemporaryDirectory();
      final range = _range;
      final name = range == null
          ? s['exportFileNameAll']
          : s.tr('exportFileNameRange', {
              'start': _dateText(range.$1),
              'end': _dateText(range.$2),
            });
      final file = File('${dir.path}/$name');
      await file.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: s['exportShareText'],
          title: s['exportShareTitle'],
        ),
      );
      if (!mounted) return;
      _showSnack(context, s['exportSuccess']);
      // 추천 1: 엑셀 저장/공유 성공 직후, 쿨타임(3분)을 충족하면 전면 광고를 1회 노출한다.
      // 광고를 못 띄워도 엑셀 저장 흐름은 이미 끝났으므로 조용히 통과한다.
      unawaited(AdService.instance.onExcelExported());
    } catch (e) {
      debugPrint('Excel export error: $e');
      if (!mounted) return;
      _showSnack(context, _localizeGeneralError(e, fallback: s['exportFailed'], language: s.language));
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final lang = strings.language;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<_ExpensePeriod>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: _ExpensePeriod.thisMonth, label: Text(strings['periodThisMonth'], maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ButtonSegment(value: _ExpensePeriod.lastMonth, label: Text(strings['periodLastMonth'], maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ButtonSegment(value: _ExpensePeriod.all, label: Text(strings['periodAll'], maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ButtonSegment(value: _ExpensePeriod.custom, label: Text(strings['periodCustom'], maxLines: 1, overflow: TextOverflow.ellipsis)),
                ],
                selected: {period},
                onSelectionChanged: (v) => _selectPeriod(v.first),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(strings.tr('listSummary', {
                      'mode': widget.mode.label(strings),
                      'range': _periodText(strings),
                    })),
                  ),
                  TextButton.icon(
                    onPressed: _reload,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: Text(strings['refresh']),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        setState(() {
                          newestFirst = !newestFirst;
                          _future = _load();
                        });
                      },
                      icon: Icon(newestFirst ? Icons.arrow_downward : Icons.arrow_upward, size: 18),
                      label: Text(
                        newestFirst ? strings['sortNewest'] : strings['sortOldest'],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: exporting ? null : _exportExcel,
                      icon: const Icon(Icons.table_view, size: 18),
                      label: Text(
                        exporting ? strings['saving'] : strings['excelSave'],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _future,
            builder: (context, snap) {
              if (snap.hasError) {
                return _ErrorView(
                  message: _localizeGeneralError(
                    snap.error,
                    fallback: strings['loadExpensesFailed'],
                    language: lang,
                  ),
                  onRetry: _reload,
                );
              }
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final rows = snap.data!;
              if (rows.isEmpty) {
                return Center(child: Text(strings['noExpensesInPeriod']));
              }
              final total = rows.fold<int>(0, (a, r) => a + ((r['amount'] as num?)?.toInt() ?? 0));
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView(
                  children: [
                    ...rows.map(
                      (r) {
                        final place = r['place']?.toString() ?? '';
                        final rawPurpose = r['purpose']?.toString();
                        final excludedFromAllowance = widget.mode == AppMode.personal &&
                            _nonAllowanceIds.contains(r['id']?.toString());
                        return Container(
                          margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                          decoration: PastelCandy.cardDecoration(radius: 16),
                          child: ListTile(
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            onTap: () => _openDetail(r),
                            leading: CategoryAvatar(category: r['category']?.toString()),
                            title: Text(
                              itemDisplayText(rawPurpose, lang),
                              style: const TextStyle(fontWeight: FontWeight.w700, color: PastelCandy.textPrimary),
                            ),
                            subtitle: Text(
                              '${r['used_on']} · ${r['merchant_name'] ?? ''} · ${categoryDisplayLabel(r['category']?.toString(), rawPurpose, lang)}'
                              '${place.isEmpty ? '' : strings.tr('placeLine', {'place': place})}'
                              '${excludedFromAllowance ? ' · ${strings['allowanceExcludedBadge']}' : ''}',
                              style: const TextStyle(color: PastelCandy.textSecondary, fontSize: 12),
                            ),
                            isThreeLine: place.isNotEmpty,
                            trailing: ExpenseTrailing(amount: (r['amount'] as num?)?.toInt() ?? 0),
                          ),
                        );
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      child: Text(
                        strings.tr('totalSummary', {'amount': money.format(total), 'n': rows.length}),
                        textAlign: TextAlign.end,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
        ),
      ),
    );
  }
}

/// 지출 내역 하나의 상세 화면. 영수증 사진 미리보기와 수정·삭제를 제공한다.
class ExpenseDetailPage extends StatefulWidget {
  const ExpenseDetailPage({super.key, required this.expense, required this.mode});

  /// 위젯 테스트에서 실제 서버 없이 수정 저장 호출을 확인할 때 사용한다.
  @visibleForTesting
  static Future<void> Function(String id, Map<String, dynamic> values)? updateOverride;

  final Map<String, dynamic> expense;
  final AppMode mode;

  @override
  State<ExpenseDetailPage> createState() => _ExpenseDetailPageState();
}

class _ExpenseDetailPageState extends State<ExpenseDetailPage> {
  late final TextEditingController usedOn;
  late final TextEditingController amount;
  late final TextEditingController merchant;
  late final TextEditingController purpose;
  late final TextEditingController place;
  late final TextEditingController memo;
  late String category;
  bool busy = false;
  bool imageLoading = true;
  String? imageUrl;
  String? imageMessageKey;

  /// 개인 모드 전용 '용돈' 체크 상태(기기 로컬 저장, 기본값 true).
  bool isAllowance = true;

  bool get isCompany => widget.mode == AppMode.company;

  @override
  void initState() {
    super.initState();
    final e = widget.expense;
    usedOn = TextEditingController(text: e['used_on']?.toString() ?? '');
    final savedAmount = (e['amount'] as num?)?.toInt() ?? 0;
    amount = TextEditingController(text: savedAmount > 0 ? money.format(savedAmount) : '');
    merchant = TextEditingController(text: e['merchant_name']?.toString() ?? '');
    final parsedPurpose = parseStoredPurpose(e['purpose']?.toString());
    purpose = TextEditingController(text: parsedPurpose.purpose);
    category = normalizeExpenseCategoryKey(e['category']?.toString());
    place = TextEditingController(text: e['place']?.toString() ?? '');
    memo = TextEditingController(text: e['memo']?.toString() ?? '');
    _loadReceiptImage();
    _loadAllowanceState();
  }

  /// 기기 로컬에 저장된 지출별 용돈 체크 상태를 읽어 온다(개인 모드 전용).
  Future<void> _loadAllowanceState() async {
    if (isCompany) return;
    final budget = await PersonalBudgetStore.instance.load();
    if (!mounted) return;
    setState(() => isAllowance = budget.isAllowanceExpense(widget.expense['id']?.toString()));
  }

  @override
  void dispose() {
    usedOn.dispose();
    amount.dispose();
    merchant.dispose();
    purpose.dispose();
    place.dispose();
    memo.dispose();
    super.dispose();
  }

  /// 금액 입력칸의 현재 숫자 값. 쉼표나 공백이 섞여 있어도 숫자만 읽는다.
  int get amountValue => int.tryParse(amount.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  Future<void> _loadReceiptImage() async {
    final receiptId = widget.expense['receipt_id']?.toString();
    if (receiptId == null || receiptId.isEmpty) {
      imageLoading = false;
      imageMessageKey = 'noReceiptPhoto';
      return;
    }
    try {
      final receipt = await db.from('receipts').select('image_path').eq('id', receiptId).maybeSingle();
      final imagePath = receipt?['image_path']?.toString();
      if (imagePath == null || imagePath.isEmpty) {
        if (!mounted) return;
        setState(() {
          imageLoading = false;
          imageMessageKey = 'noReceiptPhoto';
        });
        return;
      }
      final url = await db.storage.from('receipts').createSignedUrl(imagePath, 60 * 30);
      if (!mounted) return;
      setState(() {
        imageUrl = url;
        imageLoading = false;
      });
    } catch (e) {
      debugPrint('Receipt photo load error: $e');
      if (!mounted) return;
      setState(() {
        imageLoading = false;
        imageMessageKey = 'receiptPhotoLoadFailed';
      });
    }
  }

  Future<void> _save() async {
    final s = AppStrings.of(context);
    final usedOnText = usedOn.text.trim();
    // 사용 월/일과 금액만 필수이고, 품목·사용 장소는 비워 둔 채로 수정 저장해도 된다.
    final problem = validateExpenseFields(
      usedOn: usedOnText,
      amount: amountValue,
      language: s.language,
    );
    if (problem != null) {
      _showSnack(context, problem);
      return;
    }
    final amountToSave = amountValue;
    final storedPurpose = buildStoredPurpose(purpose.text.trim());
    final placeText = place.text.trim();
    final memoText = memo.text.trim();
    final values = {
      'used_on': usedOnText,
      'amount': amountToSave,
      'merchant_name': merchant.text.trim(),
      'category': category,
      'purpose': storedPurpose,
      'place': isCompany && placeText.isNotEmpty ? placeText : null,
      'memo': isCompany && memoText.isNotEmpty ? memoText : null,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    setState(() => busy = true);
    try {
      final override = ExpenseDetailPage.updateOverride;
      if (override != null) {
        await override(widget.expense['id'].toString(), values);
      } else {
        await db.from('expenses').update(values).eq('id', widget.expense['id']);
      }
      // 개인 모드에서만 '용돈' 체크 상태를 기기 로컬에 반영한다(DB 스키마 변경 없음).
      if (!isCompany) {
        await PersonalBudgetStore.instance.setAllowance(
          widget.expense['id'].toString(),
          isAllowance,
        );
      }
      if (!mounted) return;
      _showSnack(context, s['editSaved']);
      Navigator.of(context).pop(true);
    } catch (e) {
      debugPrint('Expense update error: $e');
      if (mounted) {
        _showSnack(context, _localizeGeneralError(e, fallback: s['editFailed'], language: s.language));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _delete() async {
    final s = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s['deleteDialogTitle']),
        content: Text(s['deleteDialogContent']),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(s['cancel'])),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text(s['delete'])),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final expenseId = widget.expense['id'];
    final receiptId = widget.expense['receipt_id']?.toString();
    setState(() => busy = true);
    try {
      var receiptCleanupFailed = false;
      if (receiptId != null && receiptId.isNotEmpty) {
        // 1) 연결된 영수증 사진을 Storage에서 삭제한다. 사진 삭제가 실패해도 DB 삭제는 계속 진행한다.
        try {
          final receipt = await db.from('receipts').select('image_path').eq('id', receiptId).maybeSingle();
          final imagePath = receipt?['image_path']?.toString();
          if (imagePath != null && imagePath.isNotEmpty) {
            await db.storage.from('receipts').remove([imagePath]);
          }
        } catch (e) {
          debugPrint('Receipt photo delete error: $e');
        }
      }
      // 2) 지출 내역 → 3) 영수증 기록 순서로 삭제한다.
      await db.from('expenses').delete().eq('id', expenseId);
      if (!isCompany) {
        await PersonalBudgetStore.instance.removeExpense(expenseId.toString());
      }
      if (receiptId != null && receiptId.isNotEmpty) {
        try {
          await db.from('receipts').delete().eq('id', receiptId);
        } catch (e) {
          debugPrint('Receipt record delete error: $e');
          receiptCleanupFailed = true;
        }
      }
      if (!mounted) return;
      _showSnack(
        context,
        receiptCleanupFailed ? s['deleteReceiptCleanupFailed'] : s['deletedExpense'],
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      debugPrint('Expense delete error: $e');
      if (mounted) {
        _showSnack(context, _localizeGeneralError(e, fallback: s['deleteFailed'], language: s.language));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _openFullScreenImage(String url) {
    final s = AppStrings.of(context);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => FullScreenImageViewer(
          image: Image.network(
            url,
            fit: BoxFit.contain,
            loadingBuilder: (context, widget, progress) => progress == null
                ? widget
                : const Center(child: CircularProgressIndicator(color: Colors.white)),
            errorBuilder: (context, error, stackTrace) => Center(
              child: Text(s['receiptPhotoLoadFailedShort'], style: const TextStyle(color: Colors.white)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _receiptPreview() {
    final s = AppStrings.of(context);
    final Widget child;
    if (imageLoading) {
      child = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 8),
          Text(s['receiptPhotoLoading']),
        ],
      );
    } else if (imageUrl != null) {
      final url = imageUrl!;
      child = GestureDetector(
        onTap: () => _openFullScreenImage(url),
        child: SizedBox(
          width: double.infinity,
          child: Stack(
            alignment: Alignment.bottomRight,
            children: [
              Image.network(
                url,
                height: 220,
                fit: BoxFit.contain,
                loadingBuilder: (context, widget, progress) => progress == null
                    ? widget
                    : SizedBox(
                        height: 220,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const CircularProgressIndicator(),
                            const SizedBox(height: 8),
                            Text(s['receiptPhotoLoading']),
                          ],
                        ),
                      ),
                errorBuilder: (context, error, stackTrace) => SizedBox(
                  height: 120,
                  child: Center(child: Text(s['receiptPhotoLoadFailedShort'])),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: fullScreenHintBadge(context),
              ),
            ],
          ),
        ),
      );
    } else {
      child = SizedBox(
        height: 120,
        child: Center(child: Text(s[imageMessageKey ?? 'noReceiptPhoto'])),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(width: double.infinity, child: Center(child: child)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s['detailTitle'])),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(s['receiptPhotoTitle'], style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _receiptPreview(),
            const SizedBox(height: 16),
            _field(s['fieldUsedOn'], usedOn, hint: s['hintDate']),
            _field(s['fieldAmount'], amount, numeric: true),
            _field(s['fieldMerchant'], merchant),
            const SizedBox(height: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s['fieldCategory'], style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 6),
                CategoryChips(
                  selected: category,
                  enabled: !busy,
                  onSelected: (value) => setState(() => category = value),
                ),
              ],
            ),
            _field(s['fieldItem'], purpose, hint: s['hintItem']),
            if (!isCompany)
              AllowanceCheckboxField(
                key: const ValueKey('allowance-checkbox-detail'),
                value: isAllowance,
                onChanged: busy ? null : (value) => setState(() => isAllowance = value),
              ),
            if (isCompany) ...[
              _field(s['fieldPlace'], place, hint: s['hintPlace']),
              _field(s['fieldMemo'], memo, hint: s['hintMemo']),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: busy ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: Text(busy ? s['processing'] : s['saveEdit']),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: busy ? null : _delete,
              icon: const Icon(Icons.delete_outline),
              label: Text(s['delete']),
              style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(String label, TextEditingController controller, {bool numeric = false, String? hint}) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: TextFormField(
      controller: controller,
      enabled: !busy,
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      decoration: InputDecoration(labelText: label, hintText: hint, border: const OutlineInputBorder()),
    ),
  );
}

class StatisticsPage extends StatefulWidget {
  const StatisticsPage({super.key, required this.mode});
  final AppMode mode;
  @override
  State<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends State<StatisticsPage> {
  int year = DateTime.now().year;
  int month = 0; // 0 = 전체
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await db
        .from('expenses')
        .select('used_on,category,amount')
        .eq('expense_type', widget.mode.expenseType)
        .order('used_on', ascending: false);
    return List<Map<String, dynamic>>.from(rows as List);
  }

  void _reload() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
    future: _future,
    builder: (context, snap) {
      final strings = AppStrings.of(context);
      final lang = strings.language;
      if (snap.hasError) {
        return _ErrorView(
          message: _localizeGeneralError(
            snap.error,
            fallback: strings['statsLoadFailed'],
            language: lang,
          ),
          onRetry: _reload,
        );
      }
      if (!snap.hasData) return const Center(child: CircularProgressIndicator());
      final rows = snap.data!;
      final dataYears = rows
          .map((r) => int.tryParse((r['used_on']?.toString() ?? '').split('-').first))
          .whereType<int>()
          .toSet();
      final years = {...dataYears, DateTime.now().year, year}.toList()..sort((a, b) => b.compareTo(a));
      final filtered = rows.where((r) => matchesYearMonth(r['used_on']?.toString(), year, month)).toList();
      int sumOf(Iterable<Map<String, dynamic>> list) =>
          list.fold<int>(0, (a, r) => a + ((r['amount'] as num?)?.toInt() ?? 0));
      final total = sumOf(filtered);
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
          Text(strings['statsTitle'], style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(
            strings.tr('statsOnlyMode', {'mode': widget.mode.label(strings)}),
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  key: ValueKey('stat-year-${years.join(',')}-$year'),
                  initialValue: year,
                  decoration: InputDecoration(labelText: strings['statsYear'], border: const OutlineInputBorder()),
                  items: years.map((y) => DropdownMenuItem(value: y, child: Text(strings.yearLabel(y)))).toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => year = v);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<int>(
                  key: ValueKey('stat-month-$month'),
                  initialValue: month,
                  decoration: InputDecoration(labelText: strings['statsMonth'], border: const OutlineInputBorder()),
                  items: [
                    DropdownMenuItem(value: 0, child: Text(strings['statsAll'])),
                    ...List.generate(12, (i) => DropdownMenuItem(value: i + 1, child: Text(strings.monthLabel(i + 1)))),
                  ],
                  onChanged: (v) => setState(() => month = v ?? 0),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(strings.statsTotalHeading(year, month), style: Theme.of(context).textTheme.titleMedium),
          Text('₩${money.format(total)}', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(widget.mode == AppMode.personal ? Icons.person : Icons.business),
            title: Text(strings.tr('statsModeExpense', {'mode': widget.mode.label(strings)})),
            trailing: Text('₩${money.format(total)}'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.receipt_long),
            title: Text(strings['statsCountTitle']),
            trailing: Text(strings.tr('countUnit', {'n': filtered.length})),
          ),
          const Divider(),
          Text(strings['statsByCategory'], style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          ...expenseCategoryKeys.map((c) {
            final value = sumOf(filtered.where((r) => normalizeExpenseCategoryKey(r['category']?.toString()) == c));
            return _categoryStat(c, value, total, strings);
          }),
            ],
          ),
        ),
      );
    },
  );

  /// 지출 종류별 금액과 비중 막대. 지출 종류 고유 파스텔 컬러·아이콘을 적용한다.
  Widget _categoryStat(String key, int value, int total, AppStrings strings) {
    final style = expenseCategoryStyle(key);
    final ratio = total > 0 ? (value / total).clamp(0.0, 1.0).toDouble() : 0.0;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: PastelCandy.cardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CategoryAvatar(category: key, size: 34),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  categoryLabel(key, strings.language),
                  style: const TextStyle(fontWeight: FontWeight.w700, color: PastelCandy.textPrimary),
                ),
              ),
              Text(
                '₩${money.format(value)}',
                style: const TextStyle(fontWeight: FontWeight.w800, color: PastelCandy.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              key: ValueKey('stats-bar-$key'),
              value: ratio,
              minHeight: 8,
              backgroundColor: style.softColor,
              color: style.color,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 40, color: Colors.grey),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: Text(s['retry'])),
            ],
          ],
        ),
      ),
    );
  }
}

class _LoadingView extends StatelessWidget {
  const _LoadingView({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(message),
          ],
        ),
      ),
    ),
  );
}

class _Credentials {
  const _Credentials(this.email, this.password);
  final String email;
  final String password;
}

/// 설정 맨 위의 `언어 / Language` 항목.
/// 누르면 아래로 차례차례 나열된 선택 목록(바텀시트)이 열린다.
/// 순서(위→아래 고정): 한국어 → English → 日本語. 현재 언어에 체크 표시.
/// 항목을 탭하면 시트가 닫히고 앱 재시작 없이 즉시 언어가 바뀌며 저장된다.
class LanguageSettingTile extends StatelessWidget {
  const LanguageSettingTile({super.key});

  Future<void> _openLanguageSheet(BuildContext context) async {
    final current = AppLanguageController.instance.value;
    final selected = await showModalBottomSheet<AppLanguage>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final s = AppStrings.of(sheetContext);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    s['languageSettingTitle'],
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              for (final language in AppLanguage.values)
                ListTile(
                  key: ValueKey('language-option-${language.code}'),
                  title: Text(language.nativeLabel),
                  selected: language == current,
                  trailing: language == current ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.of(sheetContext).pop(language),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (selected != null) {
      await AppLanguageController.instance.setLanguage(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return ListTile(
      key: const ValueKey('language-setting-tile'),
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.language),
      title: Text(s['languageSettingTitle']),
      subtitle: Text(s.language.nativeLabel),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _openLanguageSheet(context),
    );
  }
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.mode});

  /// 개인/회사 구분(설정 화면은 두 모드 모두 같은 항목을 보여 준다).
  final AppMode mode;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

/// 이메일 인증 상태(인증 완료 / 인증 대기 중)를 작게 보여 주는 배지.
class EmailVerificationStatusBadge extends StatelessWidget {
  const EmailVerificationStatusBadge({super.key, required this.verified});

  /// 이메일 인증 완료 여부(`user.emailConfirmedAt != null`).
  final bool verified;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Container(
      key: const ValueKey('email-verification-status'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: verified ? const Color(0xFFE3F7F1) : const Color(0xFFFFF3E0),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        verified ? s['emailStatusVerified'] : s['emailStatusPending'],
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: verified ? const Color(0xFF1F7A61) : const Color(0xFFB26A00),
        ),
      ),
    );
  }
}

class _SettingsPageState extends State<SettingsPage> {
  bool busy = false;

  @override
  void initState() {
    super.initState();
    // 설정 탭에 들어올 때마다 VIP 상태를 다시 확인한다(관리자가 VIP 에 추가한 뒤 바로 반영).
    unawaited(ProAccessController.instance.refreshVip());
  }

  Future<_Credentials?> _askCredentials({
    required String title,
    required String description,
    required String actionLabel,
  }) => showDialog<_Credentials>(
    context: context,
    builder: (_) => _AccountDialog(title: title, description: description, actionLabel: actionLabel),
  );

  Future<void> _linkEmail() async {
    final s = AppStrings.of(context);
    final creds = await _askCredentials(
      title: s['linkEmailTitle'],
      description: s['linkEmailDescription'],
      actionLabel: s['linkAction'],
    );
    if (creds == null || !mounted) return;
    setState(() => busy = true);
    try {
      final res = await db.auth.updateUser(
        UserAttributes(email: creds.email, password: creds.password),
        emailRedirectTo: authDeepLink,
      );
      if (!mounted) return;
      final user = res.user;
      final needsConfirm = user?.emailConfirmedAt == null;
      if (needsConfirm) {
        // 확인 메일 링크로 돌아와 인증이 끝나면 "이메일 인증이 완료되었어요!" 안내를 띄우기 위해 저장한다.
        await EmailVerificationStore.instance.markPending(user?.email ?? creds.email);
      }
      // 이메일 연결 직후(새 JWT 가 아직 발급되지 않아도) 서버 RPC 로 VIP 여부를 바로 확인한다.
      await ProAccessController.instance.refreshVip();
      if (!mounted) return;
      _showSnack(
        context,
        needsConfirm ? s['linkEmailSent'] : s['linkEmailDone'],
      );
    } on AuthException catch (e) {
      debugPrint('Email link auth error: ${e.message}');
      if (mounted) _showSnack(context, _localizeAuthError(e.message, language: s.language));
    } catch (e) {
      debugPrint('Email link error: $e');
      if (mounted) {
        _showSnack(context, _localizeGeneralError(e, fallback: s['linkEmailFailed'], language: s.language));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _loadExistingAccount() async {
    final s = AppStrings.of(context);
    final creds = await _askCredentials(
      title: s['loadExisting'],
      description: s['loadExistingDesc'],
      actionLabel: s['loadAction'],
    );
    if (creds == null || !mounted) return;
    setState(() => busy = true);
    try {
      await db.auth.signInWithPassword(email: creds.email, password: creds.password);
      if (!mounted) return;
      await ProAccessController.instance.refreshVip();
      if (!mounted) return;
      _showSnack(context, s['loadExistingDone']);
    } on AuthException catch (e) {
      debugPrint('Existing account auth error: ${e.message}');
      if (mounted) _showSnack(context, _localizeAuthError(e.message, language: s.language));
    } catch (e) {
      debugPrint('Existing account load error: $e');
      if (mounted) {
        _showSnack(context, _localizeGeneralError(e, fallback: s['loadExistingFailed'], language: s.language));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _logout() async {
    if (!await _confirmLogout(context) || !mounted) return;
    setState(() => busy = true);
    try {
      await db.auth.signOut();
      // 로그아웃 즉시 VIP 배지·광고 상태를 해제한다(곧 기기 자동 연결(익명)로 이어진다).
      await ProAccessController.instance.refreshVip();
    } on AuthException catch (e) {
      debugPrint('Logout auth error: ${e.message}');
      if (mounted) {
        final s = AppStrings.of(context);
        _showSnack(context, _localizeAuthError(e.message, fallback: s['logoutFailed'], language: s.language));
      }
    } catch (e) {
      debugPrint('Logout error: $e');
      if (mounted) {
        final s = AppStrings.of(context);
        _showSnack(context, _localizeGeneralError(e, fallback: s['logoutFailed'], language: s.language));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: db.auth.onAuthStateChange,
    builder: (context, _) {
      final s = AppStrings.of(context);
      final user = db.auth.currentUser;
      final isAnonymous = user?.isAnonymous ?? true;
      final email = user?.email;
      final hasEmail = email != null && email.isNotEmpty;
      final emailConfirmed = user?.emailConfirmedAt != null;
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(s['settingsTitle'], style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          // 설정 맨 위: 언어 / Language — 누르면 세로 목록(바텀시트)으로 언어를 고른다.
          const LanguageSettingTile(),
          const Divider(height: 24),
          // 영수증 지갑 Pro (월 구독) — 혜택·가격·구독·구매 복원은 탭해서 연 시트에서 본다.
          const ProSubscriptionCard(),
          const SizedBox(height: 8),
          // 「고정 지출 & 월 용돈」 진입은 설정이 아니라 개인 모드 홈의 돼지 패널 하나로만 둔다.
          Text(s['cloudBackupTitle'], style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (isAnonymous) ...[
            Text(s['anonymousStatus']),
            if (hasEmail) ...[
              const SizedBox(height: 8),
              Text(s.tr('pendingEmail', {'email': email})),
              const SizedBox(height: 4),
              const EmailVerificationStatusBadge(verified: false),
              const SizedBox(height: 4),
              Text(s['emailConfirmHint'], style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: busy ? null : _linkEmail,
              icon: const Icon(Icons.mark_email_read_outlined),
              label: Text(s['linkEmail']),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: busy ? null : _loadExistingAccount,
              icon: const Icon(Icons.login),
              label: Text(s['loadExisting']),
            ),
          ] else ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.verified_user_outlined),
              title: Text(s['emailConnected']),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(email ?? s['noEmailInfo']),
                  const SizedBox(height: 6),
                  EmailVerificationStatusBadge(verified: emailConfirmed),
                  if (!emailConfirmed) ...[
                    const SizedBox(height: 4),
                    Text(s['emailConfirmHint'], style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('settings-logout-button'),
              onPressed: busy ? null : _logout,
              icon: const Icon(Icons.logout),
              label: Text(s['logout']),
            ),
          ],
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(),
            ),
          const Divider(height: 32),
          ListTile(leading: const Icon(Icons.cloud_done), title: Text(s['cloudSaveTitle']), subtitle: Text(s['cloudSaveSubtitle'])),
          ListTile(leading: const Icon(Icons.lock), title: Text(s['protectionTitle']), subtitle: Text(s['protectionSubtitle'])),
          ListTile(leading: const Icon(Icons.info_outline), title: Text(s['appVersionTitle']), subtitle: Text(s['appVersionSubtitle'])),
        ],
          ),
        ),
      );
    },
  );
}

class _AccountDialog extends StatefulWidget {
  const _AccountDialog({required this.title, required this.description, required this.actionLabel});
  final String title;
  final String description;
  final String actionLabel;
  @override
  State<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<_AccountDialog> {
  final email = TextEditingController();
  final password = TextEditingController();
  String? error;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  void _submit() {
    final s = AppStrings.of(context);
    final emailText = email.text.trim();
    final passwordText = password.text;
    if (emailText.isEmpty || !RegExp(r'^[^@\s]+@[^@\s]+$').hasMatch(emailText)) {
      setState(() => error = s['emailInvalid']);
      return;
    }
    if (passwordText.length < 6) {
      setState(() => error = s['passwordTooShort']);
      return;
    }
    Navigator.of(context).pop(_Credentials(emailText, passwordText));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.description),
            const SizedBox(height: 16),
            TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              decoration: InputDecoration(labelText: s['emailLabel'], hintText: s['emailHint']),
            ),
            TextField(
              controller: password,
              obscureText: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: s['passwordLabel'],
                helperText: s['passwordHelper'],
              ),
            ),
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(s['cancel'])),
        FilledButton(onPressed: _submit, child: Text(widget.actionLabel)),
      ],
    );
  }
}

// ===========================================================================
// 영수증 지갑 Pro (월 구독) · VIP 무료 이용
// - 결제는 Google Play Billing(in_app_purchase). 스토어가 없으면 안내만 하고 넘긴다.
// - Pro·VIP 이면 광고를 모두 숨기고 AI 정밀 판독을 광고 없이 실행한다.
// ===========================================================================

/// 설정 상단의 「영수증 지갑 Pro」 카드. 누르면 혜택·가격·구독·구매 복원 시트를 연다.
class ProSubscriptionCard extends StatelessWidget {
  const ProSubscriptionCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return ValueListenableBuilder<ProAccessState>(
      valueListenable: ProAccessController.instance,
      builder: (context, state, _) {
        final subtitle = state.isVip
            ? s['proVipBadge']
            : state.isPro
            ? s['proSubtitleActive']
            : s['proSubtitleFree'];
        return Container(
          key: const ValueKey('pro-card'),
          decoration: BoxDecoration(
            gradient: PastelCandy.heroGradient,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [BoxShadow(color: Color(0x336C63FF), blurRadius: 16, offset: Offset(0, 8))],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => showProSubscriptionSheet(context),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(56),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.workspace_premium_rounded, color: Colors.white),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s['proTitle'],
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            key: const ValueKey('pro-card-subtitle'),
                            style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    if (state.isVip)
                      Container(
                        key: const ValueKey('pro-vip-badge'),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          s['proVipBadge'],
                          style: const TextStyle(
                            color: PastelCandy.heroEnd,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    const Icon(Icons.chevron_right, color: Colors.white),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Pro 구독 시트를 연다(혜택·가격·구독하기·구매 복원).
Future<void> showProSubscriptionSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: Colors.white,
  builder: (_) => const _ProSubscriptionSheet(),
);

class _ProSubscriptionSheet extends StatefulWidget {
  const _ProSubscriptionSheet();

  @override
  State<_ProSubscriptionSheet> createState() => _ProSubscriptionSheetState();
}

class _ProSubscriptionSheetState extends State<_ProSubscriptionSheet> {
  bool busy = false;
  String? notice;
  String? storePrice;

  @override
  void initState() {
    super.initState();
    _loadStorePrice();
  }

  /// 스토어에서 실제 가격을 읽어 온다. 없는 환경(디버그·미출시)에서는 앱 기본 표시 가격을 쓴다.
  Future<void> _loadStorePrice() async {
    final product = await ProPurchaseService.instance.queryMonthlyProduct();
    if (!mounted || product == null) return;
    setState(() => storePrice = product.price);
  }

  Future<void> _subscribe() async {
    if (busy) return;
    final s = AppStrings.of(context);
    setState(() {
      busy = true;
      notice = null;
    });
    final outcome = await ProPurchaseService.instance.buyMonthly();
    if (!mounted) return;
    setState(() {
      busy = false;
      notice = switch (outcome) {
        ProPurchaseOutcome.purchased => s['proSubtitleActive'],
        ProPurchaseOutcome.pending => s['proSubscribePending'],
        ProPurchaseOutcome.canceled => s['proSubscribeCanceled'],
        ProPurchaseOutcome.storeUnavailable => s['proStoreUnavailable'],
        ProPurchaseOutcome.nothingToRestore => s['proRestoreNone'],
        ProPurchaseOutcome.failed => s['proSubscribeFailed'],
      };
    });
  }

  Future<void> _restore() async {
    if (busy) return;
    final s = AppStrings.of(context);
    setState(() {
      busy = true;
      notice = null;
    });
    final outcome = await ProPurchaseService.instance.restore();
    if (!mounted) return;
    setState(() {
      busy = false;
      notice = switch (outcome) {
        ProPurchaseOutcome.purchased => s['proRestoreDone'],
        ProPurchaseOutcome.pending => s['proSubscribePending'],
        ProPurchaseOutcome.nothingToRestore => s['proRestoreNone'],
        ProPurchaseOutcome.storeUnavailable => s['proStoreUnavailable'],
        ProPurchaseOutcome.canceled || ProPurchaseOutcome.failed => s['proSubscribeFailed'],
      };
    });
  }

  Widget _benefit(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: PastelCandy.heroEnd),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 13, color: PastelCandy.textPrimary, height: 1.35),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 4,
          bottom: 20 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: ValueListenableBuilder<ProAccessState>(
          valueListenable: ProAccessController.instance,
          builder: (context, state, _) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.workspace_premium_rounded, color: PastelCandy.heroEnd, size: 26),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s['proTitle'],
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: PastelCandy.textPrimary),
                      ),
                    ),
                    if (state.isVip)
                      Container(
                        key: const ValueKey('pro-sheet-vip-badge'),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0EBFF),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          s['proVipBadge'],
                          style: const TextStyle(color: Color(0xFF7C5CFA), fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (state.isVip)
                  Text(
                    s['proVipBenefit'],
                    key: const ValueKey('pro-vip-benefit'),
                    style: const TextStyle(fontSize: 13, color: PastelCandy.textPrimary, height: 1.35),
                  )
                else ...[
                  Text(
                    s['proBenefitsTitle'],
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: PastelCandy.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  _benefit(Icons.block_rounded, s['proBenefitNoAds']),
                  _benefit(Icons.auto_awesome, s['proBenefitAiScan']),
                  _benefit(Icons.receipt_long_rounded, s['proBenefitSave']),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.sell_outlined, size: 18, color: PastelCandy.textSecondary),
                    const SizedBox(width: 8),
                    Text(
                      storePrice == null ? s['proPriceFallback'] : '${s['proStorePriceLabel']} · $storePrice',
                      key: const ValueKey('pro-price'),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: PastelCandy.textPrimary),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (state.hasProAccess)
                  Container(
                    key: const ValueKey('pro-active-notice'),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE3F7F1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      s['proAlreadyActive'],
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF1F7A61)),
                    ),
                  )
                else
                  FilledButton.icon(
                    key: const ValueKey('pro-subscribe-button'),
                    onPressed: busy ? null : _subscribe,
                    icon: const Icon(Icons.workspace_premium_rounded, size: 18),
                    label: Text(s['proSubscribe']),
                  ),
                const SizedBox(height: 8),
                TextButton(
                  key: const ValueKey('pro-restore-button'),
                  onPressed: busy ? null : _restore,
                  child: Text(s['proRestore']),
                ),
                if (notice != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    notice!,
                    key: const ValueKey('pro-notice'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: PastelCandy.textSecondary, height: 1.3),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// 개인 모드 전용: 「고정 지출 & 월 용돈」
// - 회사 모드에서는 절대 노출하지 않고 개인 모드에서만 보인다.
// - 저장은 기기 로컬(shared_preferences JSON, lib/personal_budget.dart)만 쓴다.
// ===========================================================================

/// 홈 히어로 카드 안에 들어가는 남은 용돈 요약 패널(개인 모드 전용).
/// 탭하면 [고정 지출 & 월 용돈] 관리 화면으로 바로 이동한다.
class PersonalBudgetHeroSummary extends StatelessWidget {
  const PersonalBudgetHeroSummary({
    super.key,
    required this.mode,
    required this.budget,
    required this.spent,
    required this.onTap,
    this.yearMonth,
  });

  final AppMode mode;
  final PersonalBudget budget;

  /// 해당 기간(직접 지정 기간 또는 월)의 개인 영수증 지출 합계.
  final int spent;

  /// 월별 모드에서 기준으로 삼을 연·월(`YYYY-MM`). 비우면 현재 월.
  final String? yearMonth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // 회사 모드에서는 남은 용돈 패널을 절대 노출하지 않는다.
    if (mode != AppMode.personal) return const SizedBox.shrink();
    final s = AppStrings.of(context);
    final ym = yearMonth ?? yearMonthKey(DateTime.now());
    final customPeriodActive = budget.hasActiveCustomPeriod;
    final allowance = budget.activeAllowanceForMonth(ym);
    final hasAllowance = allowance > 0;
    final remaining = budget.remainingAllowanceFor(spent, yearMonth: ym);
    final over = budget.overspendAmountFor(spent, yearMonth: ym);
    final ratio = budget.allowanceUsageRatioFor(spent, yearMonth: ym);
    final percent = hasAllowance ? (spent / allowance * 100).round() : 0;
    final balance = budget.balanceForMonth(ym);
    final periodLabel = customPeriodActive
        ? formatCustomPeriodLabel(budget.customStartDate, budget.customEndDate)
        : null;
    final usedSummary = customPeriodActive
        ? s.tr('allowanceUsedSummaryPeriod', {'percent': percent, 'spent': money.format(spent)})
        : ym == yearMonthKey(DateTime.now())
            ? s.tr('allowanceUsedSummary', {'percent': percent, 'spent': money.format(spent)})
            : s.tr('allowanceUsedSummaryMonth', {
                'percent': percent,
                'spent': money.format(spent),
                'month': _yearMonthLabel(s, ym),
              });
    const white70 = Color(0xBFFFFFFF);

    return GestureDetector(
      key: const ValueKey('personal-budget-hero'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(38),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withAlpha(56)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 돼지 아이콘 줄 바로 위: 이 영역이 관리 화면으로 이동하는 버튼임을 보여 주는 라벨.
            Row(
              children: [
                Expanded(
                  child: Text(
                    s['budgetHeroManageLabel'],
                    key: const ValueKey('personal-budget-manage-label'),
                    style: const TextStyle(color: white70, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                const Icon(Icons.chevron_right, color: Colors.white, size: 18),
              ],
            ),
            const SizedBox(height: 6),
            if (!hasAllowance)
              Row(
                children: [
                  const Icon(Icons.savings_rounded, color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s['allowanceNotSetHint'],
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        if (periodLabel != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              periodLabel,
                              key: const ValueKey('home-allowance-period'),
                              style: const TextStyle(color: white70, fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              )
            else ...[
              Row(
                children: [
                  const Icon(Icons.savings_rounded, color: Colors.white, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s['remainingAllowanceLabel'],
                          style: const TextStyle(color: white70, fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        if (periodLabel != null)
                          Text(
                            periodLabel,
                            key: const ValueKey('home-allowance-period'),
                            style: const TextStyle(color: white70, fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    formatWon(remaining),
                    key: const ValueKey('home-remaining-allowance'),
                    style: TextStyle(
                      color: over > 0 ? const Color(0xFFFFD1D6) : Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  key: const ValueKey('home-allowance-progress'),
                  value: ratio,
                  minHeight: 9,
                  backgroundColor: Colors.white.withAlpha(70),
                  color: over > 0 ? PastelCandy.danger : Colors.white,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      usedSummary,
                      style: const TextStyle(color: white70, fontSize: 11),
                    ),
                  ),
                  if (over > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: PastelCandy.danger,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        s.tr('allowanceOverAmount', {'amount': money.format(over)}),
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                      ),
                    ),
                ],
              ),
            ],
            // 월 수입을 입력해 둔 경우에만 남는 여유 금액을 보여 준다(비어 있으면 숨김).
            if (balance != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(28),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        s['monthlyBalanceLabel'],
                        style: const TextStyle(color: white70, fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      formatWon(balance),
                      key: const ValueKey('home-monthly-balance'),
                      style: TextStyle(
                        color: balance < 0 ? const Color(0xFFFFD1D6) : Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 개인 모드 전용 「고정 지출 & 월 용돈」 관리 화면.
///
/// - 월 용돈을 입력하면 이번 달 개인 영수증 지출 중 '용돈' 체크된 지출 합계가 실시간으로 차감된다.
/// - 고정 지출은 큰 항목(그룹)을 추가하고, 단일 금액 또는 세부 항목(작은 항목)으로 나눈다.
/// - 큰 항목 합계는 세부 항목이 있으면 작은 항목들의 합, 단일 항목이면 해당 금액으로 자동 계산된다.
class PersonalBudgetPage extends StatefulWidget {
  const PersonalBudgetPage({super.key, this.spentLoaderOverride, this.onChanged});

  /// 위젯 테스트에서 실제 서버 없이 이번 달 지출 합계를 고정할 때 사용한다.
  final Future<int> Function()? spentLoaderOverride;

  /// 예산이 바뀌었을 때 부모(홈)에게 알린다.
  final VoidCallback? onChanged;

  @override
  State<PersonalBudgetPage> createState() => _PersonalBudgetPageState();
}

class _PersonalBudgetPageState extends State<PersonalBudgetPage> {
  PersonalBudget _budget = PersonalBudget();
  bool _loading = true;
  int _spent = 0;
  int _idSeed = 0;
  String _selectedMonth = yearMonthKey(DateTime.now());
  final Set<String> _expanded = {};
  final TextEditingController _allowance = TextEditingController();
  final TextEditingController _defaultAllowance = TextEditingController();
  final TextEditingController _customAllowance = TextEditingController();
  final TextEditingController _income = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _allowance.dispose();
    _defaultAllowance.dispose();
    _customAllowance.dispose();
    _income.dispose();
    super.dispose();
  }

  bool get _selectedMonthHasOverride => _budget.monthlyAllowanceByMonth.containsKey(_selectedMonth);

  void _syncAllowanceField() {
    final value = _budget.allowanceForMonth(_selectedMonth);
    _allowance.text = value > 0 ? money.format(value) : '';
  }

  /// 선택한 기간(월별 모드: [_selectedMonth], 직접 지정 모드: 시작일~종료일)의
  /// 개인·'용돈' 체크 지출 합계를 불러온다.
  Future<int> _loadSelectedSpent(PersonalBudget budget) async {
    final override = widget.spentLoaderOverride;
    if (override != null) return override();
    if (budget.useCustomPeriod) {
      final start = budget.customStart;
      final end = budget.customEnd;
      if (start == null || end == null || budget.customPeriodDateError != null) return 0;
      final rows = await db
          .from('expenses')
          .select('id, amount')
          .eq('expense_type', 'personal')
          .gte('used_on', dateOnlyKey(start))
          .lte('used_on', dateOnlyKey(end));
      return _sumAllowanceRows(rows, budget);
    }
    final month = parseYearMonth(_selectedMonth) ?? DateTime.now();
    final first = DateTime(month.year, month.month, 1);
    final last = DateTime(month.year, month.month + 1, 0);
    final rows = await db
        .from('expenses')
        .select('id, amount')
        .eq('expense_type', 'personal')
        .gte('used_on', dateOnlyKey(first))
        .lte('used_on', dateOnlyKey(last));
    return _sumAllowanceRows(rows, budget);
  }

  int _sumAllowanceRows(dynamic rows, PersonalBudget budget) {
    var total = 0;
    for (final row in (rows as List)) {
      final map = row as Map;
      if (!budget.isAllowanceExpense(map['id']?.toString())) continue;
      total += (map['amount'] as num?)?.toInt() ?? 0;
    }
    return total;
  }

  Future<void> _load() async {
    final budget = await PersonalBudgetStore.instance.load();
    var spent = 0;
    try {
      spent = await _loadSelectedSpent(budget);
    } catch (e) {
      debugPrint('PersonalBudget spent load error: $e');
    }
    if (!mounted) return;
    setState(() {
      _budget = budget;
      _selectedMonth = yearMonthKey(DateTime.now());
      _spent = spent;
      _syncAllowanceField();
      _defaultAllowance.text = budget.monthlyAllowance > 0 ? money.format(budget.monthlyAllowance) : '';
      _customAllowance.text = budget.customPeriodAllowance != null && budget.customPeriodAllowance! > 0
          ? money.format(budget.customPeriodAllowance!)
          : '';
      _income.text = budget.monthlyIncome != null && budget.monthlyIncome! > 0
          ? money.format(budget.monthlyIncome!)
          : '';
      _loading = false;
    });
  }

  Future<void> _refreshSpent() async {
    final budget = _budget;
    var spent = 0;
    try {
      spent = await _loadSelectedSpent(budget);
    } catch (e) {
      debugPrint('PersonalBudget spent load error: $e');
    }
    if (!mounted) return;
    setState(() => _spent = spent);
  }

  String _newId() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_idSeed++}';

  Future<void> _persist() async {
    await PersonalBudgetStore.instance.save(_budget);
    widget.onChanged?.call();
  }

  // ---------------------------------------------------- 용돈 설정(월별·기간 직접 지정)

  void _setAllowanceMode(bool custom) {
    if (_budget.useCustomPeriod == custom) return;
    setState(() => _budget.useCustomPeriod = custom);
    unawaited(_persist());
    unawaited(_refreshSpent());
  }

  void _selectMonth(String ym) {
    if (!isValidYearMonthKey(ym)) return;
    setState(() {
      _selectedMonth = ym;
      _syncAllowanceField();
    });
    unawaited(_refreshSpent());
  }

  void _shiftMonth(int delta) {
    final base = parseYearMonth(_selectedMonth) ?? DateTime(DateTime.now().year, DateTime.now().month);
    _selectMonth(yearMonthKey(DateTime(base.year, base.month + delta)));
  }

  /// 월별 모드: 선택한 달의 개별 용돈을 입력·저장한다. 0이면 개별 설정을 지워 기본값으로 되돌린다.
  void _onAllowanceChanged(String text) {
    final value = int.tryParse(text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    setState(() {
      if (value > 0) {
        _budget.monthlyAllowanceByMonth[_selectedMonth] = value;
      } else {
        _budget.monthlyAllowanceByMonth.remove(_selectedMonth);
      }
    });
    unawaited(_persist());
  }

  void _resetMonthAllowance() {
    setState(() {
      _budget.monthlyAllowanceByMonth.remove(_selectedMonth);
      _syncAllowanceField();
    });
    unawaited(_persist());
  }

  /// 기본 월 용돈(설정하지 않은 달에 적용되는 폴백 값).
  void _onDefaultAllowanceChanged(String text) {
    final value = int.tryParse(text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    setState(() {
      _budget.monthlyAllowance = value;
      if (!_selectedMonthHasOverride) _syncAllowanceField();
    });
    unawaited(_persist());
  }

  void _onCustomAllowanceChanged(String text) {
    final value = int.tryParse(text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    setState(() {
      _budget.customPeriodAllowance = value > 0 ? value : null;
    });
    unawaited(_persist());
  }

  Future<void> _pickCustomDate({required bool isStart}) async {
    final s = AppStrings.of(context);
    final now = DateTime.now();
    final start = _budget.customStart;
    final end = _budget.customEnd;
    final initial = (isStart ? start : end) ?? (isStart ? end : start) ?? now;
    final firstDate = DateTime(2020, 1, 1);
    final lastDate = DateTime(2035, 12, 31);
    final clamped = initial.isBefore(firstDate)
        ? firstDate
        : initial.isAfter(lastDate)
            ? lastDate
            : initial;
    final picked = await showDatePicker(
      context: context,
      initialDate: clamped,
      firstDate: firstDate,
      lastDate: lastDate,
      helpText: s[isStart ? 'startDateLabel' : 'endDateLabel'],
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _budget.customStartDate = dateOnlyKey(picked);
      } else {
        _budget.customEndDate = dateOnlyKey(picked);
      }
    });
    await _persist();
    await _refreshSpent();
  }

  void _onIncomeChanged(String text) {
    final digits = text.replaceAll(RegExp(r'[^0-9]'), '');
    setState(() => _budget.monthlyIncome = digits.isEmpty ? null : int.tryParse(digits));
    unawaited(_persist());
  }

  // ------------------------------------------------------------ 고정 지출 편집

  Future<void> _editGroup([FixedExpenseGroup? existing]) async {
    final s = AppStrings.of(context);
    final wasDetail = existing != null && (existing.useItems || existing.items.isNotEmpty);
    final nameController = TextEditingController(text: existing?.name ?? '');
    final amountController = TextEditingController(
      text: existing != null && !wasDetail && existing.amount > 0 ? money.format(existing.amount) : '',
    );
    final noteController = TextEditingController(text: existing?.note ?? '');
    var useItems = wasDetail;
    String? error;

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(existing == null ? s['fixedExpenseAddGroupTitle'] : s['fixedExpenseEditGroupTitle']),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const ValueKey('group-name-field'),
                  controller: nameController,
                  decoration: InputDecoration(
                    labelText: s['fixedExpenseNameLabel'],
                    hintText: s['fixedExpenseNameHint'],
                  ),
                ),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  key: const ValueKey('group-mode-toggle'),
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: false,
                      label: Text(s['fixedExpenseModeSingle'], maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    ButtonSegment(
                      value: true,
                      label: Text(s['fixedExpenseModeDetail'], maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                  selected: {useItems},
                  onSelectionChanged: (v) => setDialogState(() => useItems = v.first),
                ),
                if (!useItems) ...[
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('group-amount-field'),
                    controller: amountController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: s['fixedExpenseAmountLabel'],
                      hintText: s['fixedExpenseAmountHint'],
                    ),
                  ),
                ] else ...[
                  const SizedBox(height: 8),
                  Text(
                    s['fixedExpenseDetailModeHint'],
                    style: const TextStyle(fontSize: 12, color: PastelCandy.textSecondary),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('group-note-field'),
                  controller: noteController,
                  decoration: InputDecoration(
                    labelText: s['fixedExpenseNoteLabel'],
                    hintText: s['fixedExpenseNoteHint'],
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(color: PastelCandy.danger, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(s['cancel']),
            ),
            FilledButton(
              key: const ValueKey('group-save-button'),
              onPressed: () {
                final name = nameController.text.trim();
                final amount = int.tryParse(amountController.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
                if (name.isEmpty) {
                  setDialogState(() => error = s['fixedExpenseNameRequired']);
                  return;
                }
                if (!useItems && amount <= 0) {
                  setDialogState(() => error = s['fixedExpenseAmountRequired']);
                  return;
                }
                Navigator.of(dialogContext).pop(true);
              },
              child: Text(s['saveAction']),
            ),
          ],
        ),
      ),
    );

    final name = nameController.text.trim();
    final amount = int.tryParse(amountController.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    final note = noteController.text.trim();
    final mode = useItems;
    // 다이얼로그 닫힘 애니메이션이 끝나기 전에 컨트롤러를 dispose하면
    // TextField가 dispose된 ChangeNotifier를 건드릴 수 있어 여기서는 정리하지 않는다.
    if (saved != true || !mounted) return;
    setState(() {
      if (existing == null) {
        final group = FixedExpenseGroup(
          id: _newId(),
          name: name,
          amount: mode ? 0 : amount,
          note: note,
          useItems: mode,
        );
        _budget.groups.add(group);
        _expanded.add(group.id);
      } else {
        existing.name = name;
        existing.note = note;
        existing.useItems = mode;
        existing.amount = mode ? 0 : amount;
        _expanded.add(existing.id);
      }
    });
    await _persist();
  }

  Future<void> _editItem(FixedExpenseGroup group, [FixedExpenseItem? existing]) async {
    final s = AppStrings.of(context);
    final nameController = TextEditingController(text: existing?.name ?? '');
    final amountController = TextEditingController(
      text: existing != null && existing.amount > 0 ? money.format(existing.amount) : '',
    );
    final noteController = TextEditingController(text: existing?.note ?? '');
    String? error;

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(existing == null ? s['fixedExpenseAddItemTitle'] : s['fixedExpenseEditItemTitle']),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const ValueKey('item-name-field'),
                  controller: nameController,
                  decoration: InputDecoration(
                    labelText: s['fixedExpenseNameLabel'],
                    hintText: s['fixedExpenseItemNameHint'],
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('item-amount-field'),
                  controller: amountController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: s['fixedExpenseAmountLabel'],
                    hintText: s['fixedExpenseAmountHint'],
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('item-note-field'),
                  controller: noteController,
                  decoration: InputDecoration(
                    labelText: s['fixedExpenseNoteLabel'],
                    hintText: s['fixedExpenseItemNoteHint'],
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(color: PastelCandy.danger, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(s['cancel']),
            ),
            FilledButton(
              key: const ValueKey('item-save-button'),
              onPressed: () {
                final name = nameController.text.trim();
                final amount = int.tryParse(amountController.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
                if (name.isEmpty) {
                  setDialogState(() => error = s['fixedExpenseNameRequired']);
                  return;
                }
                if (amount <= 0) {
                  setDialogState(() => error = s['fixedExpenseAmountRequired']);
                  return;
                }
                Navigator.of(dialogContext).pop(true);
              },
              child: Text(s['saveAction']),
            ),
          ],
        ),
      ),
    );

    final name = nameController.text.trim();
    final amount = int.tryParse(amountController.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    final note = noteController.text.trim();
    // 다이얼로그 닫힘 애니메이션 중 TextField가 컨트롤러를 건드리지 않도록 dispose하지 않는다.
    if (saved != true || !mounted) return;
    setState(() {
      if (existing == null) {
        group.items.add(FixedExpenseItem(id: _newId(), name: name, amount: amount, note: note));
      } else {
        existing.name = name;
        existing.amount = amount;
        existing.note = note;
      }
      _expanded.add(group.id);
    });
    await _persist();
  }

  Future<void> _deleteGroup(FixedExpenseGroup group) async {
    final s = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s['fixedExpenseDeleteTitle']),
        content: Text(s.tr('fixedExpenseDeleteConfirm', {'name': group.name})),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(s['cancel'])),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PastelCandy.danger),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s['delete']),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _budget.groups.remove(group);
      _expanded.remove(group.id);
    });
    await _persist();
  }

  Future<void> _deleteItem(FixedExpenseGroup group, FixedExpenseItem item) async {
    final s = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s['fixedExpenseDeleteTitle']),
        content: Text(s.tr('fixedExpenseDeleteItemConfirm', {'name': item.name})),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(s['cancel'])),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PastelCandy.danger),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s['delete']),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => group.items.remove(item));
    await _persist();
  }

  // ------------------------------------------------------------------ 화면

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s['budgetPageTitle'])),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [
                      _summaryCard(s),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              s['fixedExpenseTitle'],
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: PastelCandy.textPrimary,
                              ),
                            ),
                          ),
                          FilledButton.icon(
                            key: const ValueKey('add-group-button'),
                            onPressed: () => _editGroup(),
                            icon: const Icon(Icons.add, size: 18),
                            label: Text(s['fixedExpenseAdd']),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (_budget.groups.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: PastelCandy.cardDecoration(radius: 18),
                          child: Text(
                            s['fixedExpenseEmpty'],
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: PastelCandy.textSecondary),
                          ),
                        ),
                      ..._budget.groups.map((group) => _groupCard(group, s)),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  /// 상단 요약·설정 카드: 용돈 설정(월별/기간 직접 지정), 남은 용돈 진행 바, 월 수입(선택), 고정 지출 총액.
  Widget _summaryCard(AppStrings s) {
    final customMode = _budget.useCustomPeriod;
    final customActive = customMode && _budget.hasActiveCustomPeriod;
    final customError = _budget.customPeriodDateError;
    final hasBothDates = _budget.hasCompleteCustomPeriodDates;
    final allowance = customMode
        ? (customActive ? _budget.customPeriodBaseAllowance : 0)
        : _budget.allowanceForMonth(_selectedMonth);
    final hasAllowance = allowance > 0;
    final remaining = allowance - _spent;
    final over = _spent > allowance ? _spent - allowance : 0;
    double ratio;
    if (allowance <= 0) {
      ratio = _spent > 0 ? 1.0 : 0.0;
    } else {
      ratio = _spent / allowance;
      if (ratio <= 0) {
        ratio = 0.0;
      } else if (ratio >= 1) {
        ratio = 1.0;
      }
    }
    final percent = hasAllowance ? (_spent / allowance * 100).round() : 0;
    final balance = _budget.balanceFor(allowance);
    final baseAllowance = _budget.monthlyAllowance;
    final monthHasOverride = _selectedMonthHasOverride;
    final periodLabel = _budget.hasCompleteCustomPeriodDates
        ? formatCustomPeriodLabel(_budget.customStartDate, _budget.customEndDate)
        : '';
    final usedSummary = customActive
        ? s.tr('allowanceUsedSummaryPeriod', {'percent': percent, 'spent': money.format(_spent)})
        : _selectedMonth == yearMonthKey(DateTime.now())
            ? s.tr('allowanceUsedSummary', {'percent': percent, 'spent': money.format(_spent)})
            : s.tr('allowanceUsedSummaryMonth', {
                'percent': percent,
                'spent': money.format(_spent),
                'month': _yearMonthLabel(s, _selectedMonth),
              });
    const white = Colors.white;
    const white70 = Color(0xBFFFFFFF);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: PastelCandy.heroGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [BoxShadow(color: Color(0x336C63FF), blurRadius: 22, offset: Offset(0, 10))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s['allowanceSettingsTitle'],
            style: const TextStyle(color: white70, fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          _allowanceModeToggle(s),
          const SizedBox(height: 8),
          Text(
            s[customMode ? 'customPeriodModeDescription' : 'monthlyModeDescription'],
            style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 11, height: 1.35),
          ),
          const SizedBox(height: 12),
          if (!customMode)
            ..._monthlyAllowanceFields(s, white, white70, baseAllowance, monthHasOverride)
          else
            ..._customPeriodFields(s, customError, hasBothDates, periodLabel),
          const SizedBox(height: 14),
          Container(height: 1, color: Colors.white.withAlpha(38)),
          const SizedBox(height: 14),
          if (customMode && !customActive)
            const SizedBox.shrink()
          else if (!hasAllowance)
            Text(s['allowanceNotSetHint'], style: const TextStyle(color: white70, fontSize: 12))
          else ...[
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s['remainingAllowanceLabel'],
                        style: const TextStyle(color: white70, fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      if (customActive)
                        Text(
                          periodLabel,
                          key: const ValueKey('summary-period-label'),
                          style: const TextStyle(color: white70, fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                ),
                Text(
                  formatWon(remaining),
                  key: const ValueKey('remaining-allowance-amount'),
                  style: TextStyle(
                    color: over > 0 ? const Color(0xFFFFD1D6) : white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                key: const ValueKey('allowance-progress'),
                value: ratio,
                minHeight: 10,
                backgroundColor: Colors.white.withAlpha(70),
                color: over > 0 ? PastelCandy.danger : white,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    usedSummary,
                    style: const TextStyle(color: white70, fontSize: 12),
                  ),
                ),
                if (over > 0)
                  Container(
                    key: const ValueKey('allowance-over-badge'),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: PastelCandy.danger, borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      s.tr('allowanceOverAmount', {'amount': money.format(over)}),
                      style: const TextStyle(color: white, fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Text(
            s['monthlyIncomeLabel'],
            style: const TextStyle(color: white70, fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const ValueKey('income-field'),
            controller: _income,
            keyboardType: TextInputType.number,
            onChanged: _onIncomeChanged,
            style: const TextStyle(color: white, fontSize: 16, fontWeight: FontWeight.w700),
            decoration: _heroFieldDecoration(s['monthlyIncomeHint']),
          ),
          if (balance != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    s['monthlyBalanceLabel'],
                    style: const TextStyle(color: white70, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  formatWon(balance),
                  key: const ValueKey('monthly-balance-amount'),
                  style: TextStyle(
                    color: balance < 0 ? const Color(0xFFFFD1D6) : white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  s['fixedExpenseTotalLabel'],
                  style: const TextStyle(color: white70, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                formatWon(_budget.fixedExpenseTotal),
                key: const ValueKey('fixed-total-amount'),
                style: const TextStyle(color: white, fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ],
      ),
    );
  }

  InputDecoration _heroFieldDecoration(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Color(0x99FFFFFF), fontWeight: FontWeight.w500),
    prefixText: '₩ ',
    prefixStyle: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
    filled: true,
    fillColor: Colors.white.withAlpha(38),
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Colors.white, width: 1.5),
    ),
  );

  Widget _allowanceModeToggle(AppStrings s) {
    Widget item({required Key key, required bool selected, required String label, required VoidCallback onTap}) {
      return Expanded(
        child: GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
            decoration: BoxDecoration(
              color: selected ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected ? PastelCandy.heroEnd : const Color(0xE6FFFFFF),
                fontSize: 13,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(38),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          item(
            key: const ValueKey('allowance-mode-monthly'),
            selected: !_budget.useCustomPeriod,
            label: s['allowanceModeMonthly'],
            onTap: () => _setAllowanceMode(false),
          ),
          item(
            key: const ValueKey('allowance-mode-custom'),
            selected: _budget.useCustomPeriod,
            label: s['allowanceModeCustomPeriod'],
            onTap: () => _setAllowanceMode(true),
          ),
        ],
      ),
    );
  }

  List<Widget> _monthlyAllowanceFields(
    AppStrings s,
    Color white,
    Color white70,
    int baseAllowance,
    bool monthHasOverride,
  ) {
    const white60 = Color(0x99FFFFFF);
    final fallbackHint = baseAllowance > 0
        ? s.tr('defaultAllowanceHintValue', {'amount': money.format(baseAllowance)})
        : s['allowanceHint'];
    final sortedMonths = _budget.monthlyAllowanceByMonth.keys.toList()..sort();
    return [
      Row(
        children: [
          IconButton(
            key: const ValueKey('prev-month-button'),
            tooltip: s['prevMonthTooltip'],
            visualDensity: VisualDensity.compact,
            onPressed: () => _shiftMonth(-1),
            icon: const Icon(Icons.chevron_left_rounded, color: Colors.white, size: 26),
          ),
          Expanded(
            child: Text(
              _yearMonthLabel(s, _selectedMonth),
              key: const ValueKey('selected-month-label'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800),
            ),
          ),
          IconButton(
            key: const ValueKey('next-month-button'),
            tooltip: s['nextMonthTooltip'],
            visualDensity: VisualDensity.compact,
            onPressed: () => _shiftMonth(1),
            icon: const Icon(Icons.chevron_right_rounded, color: Colors.white, size: 26),
          ),
        ],
      ),
      Row(
        children: [
          Expanded(
            child: Text(
              monthHasOverride ? s['monthAllowanceOverrideHint'] : s['monthAllowanceDefaultHint'],
              key: const ValueKey('month-allowance-state-hint'),
              style: TextStyle(color: white70, fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ),
          if (monthHasOverride)
            TextButton(
              key: const ValueKey('reset-month-allowance-button'),
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: _resetMonthAllowance,
              child: Text(
                s['resetToDefaultAllowance'],
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, decoration: TextDecoration.underline),
              ),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Text(s['allowanceInputLabel'], style: TextStyle(color: white70, fontSize: 12, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      TextField(
        key: const ValueKey('allowance-field'),
        controller: _allowance,
        keyboardType: TextInputType.number,
        onChanged: _onAllowanceChanged,
        style: TextStyle(color: white, fontSize: 22, fontWeight: FontWeight.w800),
        decoration: _heroFieldDecoration(monthHasOverride ? s['allowanceHint'] : fallbackHint),
      ),
      const SizedBox(height: 12),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s['defaultAllowanceLabel'],
            style: TextStyle(color: white70, fontSize: 11, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(s['defaultAllowanceHint'], style: const TextStyle(color: white60, fontSize: 10)),
        ],
      ),
      const SizedBox(height: 5),
      TextField(
        key: const ValueKey('default-allowance-field'),
        controller: _defaultAllowance,
        keyboardType: TextInputType.number,
        onChanged: _onDefaultAllowanceChanged,
        style: TextStyle(color: white, fontSize: 16, fontWeight: FontWeight.w700),
        decoration: _heroFieldDecoration(s['allowanceHint']),
      ),
      if (sortedMonths.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(
          s['monthlyAllowanceChipsTitle'],
          style: TextStyle(color: white70, fontSize: 11, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final ym in sortedMonths)
              GestureDetector(
                key: ValueKey('month-chip-$ym'),
                onTap: () => _selectMonth(ym),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: ym == _selectedMonth ? Colors.white : Colors.white.withAlpha(38),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white.withAlpha(70)),
                  ),
                  child: Text(
                    '$ym · ${formatWon(_budget.monthlyAllowanceByMonth[ym] ?? 0)}',
                    style: TextStyle(
                      color: ym == _selectedMonth ? PastelCandy.heroEnd : Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ];
  }

  List<Widget> _customPeriodFields(
    AppStrings s,
    CustomPeriodDateError? customError,
    bool hasBothDates,
    String periodLabel,
  ) {
    return [
      Row(
        children: [
          Expanded(
            child: _datePickerTile(
              key: const ValueKey('custom-start-button'),
              label: s['startDateLabel'],
              value: _budget.customStartDate,
              hint: s['selectDateHint'],
              onTap: () => _pickCustomDate(isStart: true),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Icon(Icons.arrow_forward_rounded, color: Color(0xBFFFFFFF), size: 16),
          ),
          Expanded(
            child: _datePickerTile(
              key: const ValueKey('custom-end-button'),
              label: s['endDateLabel'],
              value: _budget.customEndDate,
              hint: s['selectDateHint'],
              onTap: () => _pickCustomDate(isStart: false),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      if (customError == CustomPeriodDateError.endBeforeStart)
        Container(
          key: const ValueKey('custom-period-error'),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(color: PastelCandy.danger, borderRadius: BorderRadius.circular(10)),
          child: Text(
            s['customPeriodEndBeforeStart'],
            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
          ),
        )
      else if (hasBothDates)
        Row(
          children: [
            const Icon(Icons.date_range_rounded, color: Colors.white, size: 15),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                periodLabel,
                key: const ValueKey('custom-period-range-label'),
                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        )
      else
        Text(
          s['customPeriodIncomplete'],
          key: const ValueKey('custom-period-incomplete'),
          style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 11, fontWeight: FontWeight.w600),
        ),
      const SizedBox(height: 12),
      Text(
        s['customPeriodAllowanceLabel'],
        style: const TextStyle(color: Color(0xBFFFFFFF), fontSize: 12, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 6),
      TextField(
        key: const ValueKey('custom-allowance-field'),
        controller: _customAllowance,
        keyboardType: TextInputType.number,
        onChanged: _onCustomAllowanceChanged,
        style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
        decoration: _heroFieldDecoration(s['allowanceHint']),
      ),
      const SizedBox(height: 5),
      Text(
        s['customPeriodAllowanceHint'],
        style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 10, height: 1.3),
      ),
    ];
  }

  Widget _datePickerTile({
    required Key key,
    required String label,
    required String? value,
    required String hint,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: Colors.white.withAlpha(38), borderRadius: BorderRadius.circular(14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: Color(0xBFFFFFFF), fontSize: 11, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Row(
              children: [
                const Icon(Icons.calendar_today_rounded, color: Color(0xBFFFFFFF), size: 14),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    value ?? hint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: value == null ? const Color(0x99FFFFFF) : Colors.white,
                      fontSize: 13,
                      fontWeight: value == null ? FontWeight.w500 : FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _groupCard(FixedExpenseGroup group, AppStrings s) {
    final expanded = _expanded.contains(group.id);
    final detailMode = group.useItems || group.hasItems;
    return Container(
      key: ValueKey('group-card-${group.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: PastelCandy.cardDecoration(radius: 20),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => setState(() {
              if (expanded) {
                _expanded.remove(group.id);
              } else {
                _expanded.add(group.id);
              }
            }),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: const Color(0xFFF0EBFF), borderRadius: BorderRadius.circular(14)),
                    child: const Icon(Icons.receipt_long_rounded, color: Color(0xFF9B7EDE), size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: PastelCandy.textPrimary),
                        ),
                        Text(
                          detailMode
                              ? s.tr('fixedExpenseDetailCount', {'n': group.items.length})
                              : s['fixedExpenseSingleModeShort'],
                          style: const TextStyle(fontSize: 11, color: PastelCandy.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    formatWon(group.total),
                    style: const TextStyle(fontWeight: FontWeight.w800, color: PastelCandy.textPrimary),
                  ),
                  IconButton(
                    key: ValueKey('edit-group-${group.id}'),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                    tooltip: s['editAction'],
                    onPressed: () => _editGroup(group),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                  ),
                  IconButton(
                    key: ValueKey('delete-group-${group.id}'),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                    tooltip: s['delete'],
                    onPressed: () => _deleteGroup(group),
                    icon: const Icon(Icons.delete_outline, size: 18, color: PastelCandy.danger),
                  ),
                  Icon(
                    expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    color: PastelCandy.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(color: PastelCandy.border, height: 1),
                  if (detailMode) ...[
                    ...group.items.map((item) => _itemRow(group, item, s)),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: ValueKey('add-item-${group.id}'),
                        onPressed: () => _editItem(group),
                        icon: const Icon(Icons.add, size: 18),
                        label: Text(s['fixedExpenseAddItem']),
                      ),
                    ),
                  ] else ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              group.note.isEmpty ? s['fixedExpenseNoNote'] : group.note,
                              style: const TextStyle(fontSize: 12, color: PastelCandy.textSecondary),
                            ),
                          ),
                          Text(
                            s['fixedExpenseSingleMode'],
                            style: const TextStyle(fontSize: 12, color: PastelCandy.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _itemRow(FixedExpenseGroup group, FixedExpenseItem item, AppStrings s) => Padding(
    key: ValueKey('item-row-${item.id}'),
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: const BoxDecoration(color: Color(0xFF9B7EDE), shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.name,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: PastelCandy.textPrimary),
              ),
              if (item.note.isNotEmpty)
                Text(item.note, style: const TextStyle(fontSize: 11, color: PastelCandy.textSecondary)),
            ],
          ),
        ),
        Text(
          formatWon(item.amount),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: PastelCandy.textPrimary),
        ),
        IconButton(
          key: ValueKey('edit-item-${item.id}'),
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.all(4),
          constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
          tooltip: s['editAction'],
          onPressed: () => _editItem(group, item),
          icon: const Icon(Icons.edit_outlined, size: 16),
        ),
        IconButton(
          key: ValueKey('delete-item-${item.id}'),
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.all(4),
          constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
          tooltip: s['delete'],
          onPressed: () => _deleteItem(group, item),
          icon: const Icon(Icons.delete_outline, size: 16, color: PastelCandy.danger),
        ),
      ],
    ),
  );
}
