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
import 'package:uuid/uuid.dart';

import 'ad_service.dart';
import 'error_messages.dart';
import 'expense_export.dart';
import 'expense_format.dart';
import 'receipt_ai.dart';
import 'receipt_ai_service.dart';
import 'receipt_parser.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
final money = NumberFormat('#,##0', 'ko_KR');

const List<DropdownMenuItem<String>> _categoryMenuItems = [
  DropdownMenuItem(value: 'meal', child: Text('식대')),
  DropdownMenuItem(value: 'snack', child: Text('간식')),
  DropdownMenuItem(value: 'fuel', child: Text('차량 유지비 - 주유')),
  DropdownMenuItem(value: 'parking', child: Text('차량 유지비 - 주차')),
  DropdownMenuItem(value: 'other', child: Text('기타')),
];

// 화면에 영어 예외 원문이 그대로 노출되지 않도록 한국어 안내로 바꾼다.
String _localizeAuthError(String msg, {String fallback = defaultAuthErrorMessage}) =>
    localizeAuthError(msg, fallback: fallback);
String _localizeGeneralError(Object? error, {String fallback = defaultGeneralErrorMessage}) =>
    localizeGeneralError(error, fallback: fallback);

void _showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// 사용 날짜가 실제 달력에 있는 'YYYY-MM-DD' 형식인지 확인한다.
bool _isValidDate(String text) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
  if (match == null) return false;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime(year, month, day);
  return date.year == year && date.month == month && date.day == day;
}

/// 개인 지출 관리 모드와 회사 지출 관리 모드.
enum AppMode { personal, company }

extension AppModeInfo on AppMode {
  String get label => this == AppMode.personal ? '개인' : '회사';
  String get title => this == AppMode.personal ? '개인 지출 관리' : '회사 지출 관리';
  String get expenseType => this == AppMode.personal ? 'personal' : 'company';
  AppMode get opposite => this == AppMode.personal ? AppMode.company : AppMode.personal;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 처리되지 않은 예외가 앱을 즉시 종료시키지 않도록 전역 오류 핸들러를 등록한다.
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('Flutter 오류: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('처리되지 않은 비동기 오류: $error\n$stack');
    return true;
  };
  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseAnonKey);
  }
  // AdMob 초기화는 앱 시작을 막지 않도록 백그라운드에서 진행한다.
  // 테스트 환경에서는 AdService가 플러그인을 호출하지 않고 건너뛴다.
  unawaited(AdService.instance.initialize());
  runApp(const ReceiptAiApp());
}

bool get cloudReady => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
SupabaseClient get db => Supabase.instance.client;

class ReceiptAiApp extends StatelessWidget {
  const ReceiptAiApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '영수증 AI',
    debugShowCheckedModeBanner: false,
    locale: const Locale('ko', 'KR'),
    supportedLocales: const [Locale('ko', 'KR')],
    // ignore: deprecated_member_use
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(colorSchemeSeed: const Color(0xff176b55), useMaterial3: true),
    home: cloudReady ? const AuthGate() : const SetupNotice(),
  );
}

class SetupNotice extends StatelessWidget {
  const SetupNotice({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('영수증 AI')),
    body: const SafeArea(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Text('앱의 클라우드 연결 설정이 아직 완료되지 않았습니다.\n\n앱을 최신 버전으로 다시 설치하거나 관리자에게 문의해 주세요.'),
      ),
    ),
  );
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
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      await db.auth.signInAnonymously();
    } on AuthException catch (e) {
      debugPrint('기기 자동 연결 오류: ${e.message}');
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = _localizeAuthError(e.message, fallback: '기기 자동 연결에 실패했습니다. 잠시 후 다시 시도해 주세요.');
        });
      }
      return;
    } catch (e) {
      debugPrint('기기 자동 연결 오류: $e');
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = _localizeGeneralError(e, fallback: '기기 자동 연결에 실패했습니다. 잠시 후 다시 시도해 주세요.');
        });
      }
      return;
    }
    if (!mounted) return;
    if (db.auth.currentUser == null) {
      setState(() {
        _connecting = false;
        _error = '기기 자동 연결에 실패했습니다. 잠시 후 다시 시도해 주세요.';
      });
      return;
    }
    setState(() => _connecting = false);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: db.auth.onAuthStateChange,
    builder: (context, snapshot) {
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
      return const _LoadingView(message: '기기 자동 연결을 준비하는 중입니다...');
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
    final emailText = email.text.trim();
    final passwordText = password.text;
    if (emailText.isEmpty || !RegExp(r'^[^@\s]+@[^@\s]+$').hasMatch(emailText)) {
      _showSnack(context, '이메일 주소를 정확히 입력해 주세요. (예: name@naver.com)');
      return;
    }
    if (passwordText.length < 6) {
      _showSnack(context, '비밀번호는 6자 이상으로 입력해 주세요.');
      return;
    }
    setState(() => busy = true);
    try {
      if (signup) {
        final res = await db.auth.signUp(email: emailText, password: passwordText);
        if (!mounted) return;
        _showSnack(
          context,
          res.session == null
              ? '가입 확인 메일을 보냈습니다. 메일함에서 인증 링크를 눌러 주세요.'
              : '회원가입이 완료되었습니다.',
        );
      } else {
        await db.auth.signInWithPassword(email: emailText, password: passwordText);
      }
    } on AuthException catch (e) {
      debugPrint('로그인 오류: ${e.message}');
      if (mounted) _showSnack(context, _localizeAuthError(e.message));
    } catch (e) {
      debugPrint('로그인 오류: $e');
      if (mounted) _showSnack(context, _localizeGeneralError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('영수증 AI')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Icon(Icons.receipt_long, size: 64, color: Color(0xff176b55)),
          Text(signup ? '회원가입' : '로그인', style: Theme.of(context).textTheme.headlineMedium),
          TextField(
            controller: email,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            decoration: const InputDecoration(labelText: '이메일', hintText: '예: name@naver.com'),
          ),
          TextField(
            controller: password,
            obscureText: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) {
              if (!busy) submit();
            },
            decoration: const InputDecoration(labelText: '비밀번호', helperText: '6자 이상 입력'),
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: busy ? null : submit, child: Text(busy ? '처리 중...' : signup ? '가입하기' : '로그인')),
          TextButton(onPressed: () => setState(() => signup = !signup), child: Text(signup ? '로그인으로 돌아가기' : '회원가입')),
        ],
      ),
    ),
  );
}

class ModeSelectPage extends StatelessWidget {
  const ModeSelectPage({super.key, required this.onSelect});
  final ValueChanged<AppMode> onSelect;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('영수증 AI')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 16),
          const Text('어떤 지출을 관리할까요?', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('개인 지출과 회사 지출은 따로 보관됩니다. 화면 위의 모드 버튼으로 언제든지 바꿀 수 있습니다.'),
          const SizedBox(height: 24),
          _ModeCard(
            icon: Icons.person,
            title: '개인 지출 관리',
            description: '개인 카드·현금 지출을 기록하고 통계로 확인합니다.',
            onTap: () => onSelect(AppMode.personal),
          ),
          const SizedBox(height: 16),
          _ModeCard(
            icon: Icons.business,
            title: '회사 지출 관리',
            description: '회사 지출을 사용 장소·비고와 함께 기록하고 통계로 확인합니다.',
            onTap: () => onSelect(AppMode.company),
          ),
        ],
      ),
    ),
  );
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

  Future<List<Map<String, dynamic>>> load() async {
    final rows = await db
        .from('expenses')
        .select()
        .eq('expense_type', mode.expenseType)
        .order('used_on', ascending: false);
    return List<Map<String, dynamic>>.from(rows as List);
  }

  void _refreshAll() => setState(() => _refreshTick++);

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
    _showSnack(context, '${mode.label} 모드로 전환했습니다.');
  }

  Future<void> _signOut() async {
    try {
      await db.auth.signOut();
    } catch (e) {
      debugPrint('로그아웃 오류: $e');
      if (!mounted) return;
      _showSnack(context, _localizeGeneralError(e, fallback: '로그아웃에 실패했습니다. 잠시 후 다시 시도해 주세요.'));
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: db.auth.onAuthStateChange,
    builder: (context, _) {
      final user = db.auth.currentUser;
      final canSignOut = user != null && !user.isAnonymous;
      final pages = [
        _dashboard(),
        ExpensesPage(key: ValueKey('list-${mode.name}-$_refreshTick'), mode: mode, onChanged: _refreshAll),
        ReceiptEntryPage(key: ValueKey('entry-${mode.name}'), mode: mode),
        StatisticsPage(key: ValueKey('stats-${mode.name}-$_refreshTick'), mode: mode),
        const SettingsPage(),
      ];
      return Scaffold(
        appBar: AppBar(
          title: const Text('영수증 AI'),
          actions: [
            ActionChip(
              tooltip: '다른 모드로 전환',
              avatar: const Icon(Icons.swap_horiz, size: 18),
              label: Text('${mode.label} 모드'),
              onPressed: _toggleMode,
            ),
            if (widget.onExitMode != null)
              IconButton(
                tooltip: '모드 선택 화면',
                onPressed: widget.onExitMode,
                icon: const Icon(Icons.grid_view_outlined),
              ),
            // 익명 사용자는 로그아웃하면 새 익명 계정이 되어 기존 내역을 잃으므로 로그아웃 버튼을 숨긴다.
            if (canSignOut)
              IconButton(
                tooltip: '로그아웃',
                onPressed: _signOut,
                icon: const Icon(Icons.logout),
              ),
          ],
        ),
        body: pages[tab],
        bottomNavigationBar: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 내비게이션 바 바로 위에 작은 배너 광고 1개. 광고가 없으면 공간을 차지하지 않는다.
              const AdBannerWidget(),
              NavigationBar(
                selectedIndex: tab,
                onDestinationSelected: (v) => setState(() => tab = v),
                destinations: const [
                  NavigationDestination(icon: Icon(Icons.home_outlined), label: '홈'),
                  NavigationDestination(icon: Icon(Icons.receipt_long), label: '내역'),
                  NavigationDestination(icon: Icon(Icons.add_circle_outline), label: '등록'),
                  NavigationDestination(icon: Icon(Icons.bar_chart), label: '통계'),
                  NavigationDestination(icon: Icon(Icons.settings_outlined), label: '설정'),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _dashboard() => FutureBuilder<List<Map<String, dynamic>>>(
    key: ValueKey('dashboard-${mode.name}-$_refreshTick'),
    future: load(),
    builder: (context, s) {
      final rows = s.data ?? [];
      final month = DateFormat('yyyy-MM').format(DateTime.now());
      final current = rows.where((r) => (r['used_on'] as String).startsWith(month)).toList();
      final total = current.fold<int>(0, (a, r) => a + ((r['amount'] as num?)?.toInt() ?? 0));
      return RefreshIndicator(
        onRefresh: () async => _refreshAll(),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('이번 달 ${mode.label} 지출', style: Theme.of(context).textTheme.titleMedium),
            Text('₩${money.format(total)}', style: Theme.of(context).textTheme.headlineLarge),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _stat('이번 달 건수', '${current.length}건', Icons.receipt)),
              ],
            ),
            const SizedBox(height: 24),
            const Text('최근 지출', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ...current.take(5).map(
              (r) => ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: () => _openDetail(r),
                leading: Icon(mode == AppMode.company ? Icons.business : Icons.person),
                title: Text(purposeDisplayText(r['purpose']?.toString())),
                subtitle: Text('${r['used_on']} · ${categoryDisplayLabel(r['category']?.toString(), r['purpose']?.toString())}'),
                trailing: Text('₩${money.format((r['amount'] as num?)?.toInt() ?? 0)}'),
              ),
            ),
            if (s.hasError)
              _ErrorView(
                message: _localizeGeneralError(s.error, fallback: '지출 내역을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.'),
                onRetry: _refreshAll,
              ),
          ],
        ),
      );
    },
  );

  Widget _stat(String title, String value, IconData icon) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon),
          Text(title),
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        ],
      ),
    ),
  );
}

class ReceiptEntryPage extends StatefulWidget {
  const ReceiptEntryPage({super.key, required this.mode, this.pickImageOverride});
  final AppMode mode;

  /// 위젯 테스트에서 카메라/갤러리 플러그인 없이 사진 선택을 흉내 낼 때 사용한다.
  final Future<XFile?> Function(ImageSource source)? pickImageOverride;

  @override
  State<ReceiptEntryPage> createState() => _ReceiptEntryPageState();
}

class _ReceiptEntryPageState extends State<ReceiptEntryPage> {
  final picker = ImagePicker();
  final usedOn = TextEditingController(text: DateFormat('yyyy-MM-dd').format(DateTime.now()));
  final amount = TextEditingController();
  final merchant = TextEditingController();
  final purpose = TextEditingController();
  final directCategory = TextEditingController();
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

  @override
  void dispose() {
    usedOn.dispose();
    amount.dispose();
    merchant.dispose();
    purpose.dispose();
    directCategory.dispose();
    place.dispose();
    memo.dispose();
    super.dispose();
  }

  /// 금액 입력칸의 현재 숫자 값. 쉼표나 공백이 섞여 있어도 숫자만 읽는다.
  int get amountValue => int.tryParse(amount.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  Future<void> choose(ImageSource source) async {
    final loaded = await _loadImage(source);
    if (!loaded) return;
    // 사진을 선택/촬영하면 기존처럼 온디바이스 무료 빠른 판독을 즉시 자동 실행한다.
    await _runFastScan();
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
      debugPrint('사진 선택 오류: $e');
      if (mounted) {
        _showSnack(
          context,
          _localizeGeneralError(
            e,
            fallback: source == ImageSource.camera
                ? '카메라를 열지 못했습니다. 잠시 후 다시 시도해 주세요.'
                : '사진을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.',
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
    return showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('영수증 사진 가져오기', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: const Text('영수증 촬영'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo),
              title: const Text('사진 불러오기'),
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
    if (busy || aiBusy) return;
    final source = await _pickImageSourceFromSheet();
    if (source == null || !mounted) return;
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
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => FullScreenImageViewer(
          image: Image.file(
            file,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => const Center(
              child: Text('사진을 표시하지 못했습니다.', style: TextStyle(color: Colors.white)),
            ),
          ),
        ),
      ),
    );
  }

  /// 온디바이스 ML Kit 무료 빠른 판독을 실행해 규칙 기반으로 칸을 채운다.
  Future<void> _runFastScan() async {
    final file = image;
    if (file == null || busy || aiBusy) return;
    setState(() {
      busy = true;
      scanned = false;
      aiFilled = false;
    });
    TextRecognizer? recognizer;
    try {
      recognizer = TextRecognizer(script: TextRecognitionScript.korean);
      final result = await recognizer.processImage(InputImage.fromFilePath(file.path));
      if (!mounted) return;
      // ML Kit이 2단 레이아웃 영수증을 블록 단위로 나누어 읽어도 좌표로 같은 가로줄을 복원한다.
      final boxes = <OcrLineBox>[];
      for (final block in result.blocks) {
        for (final line in block.lines) {
          final box = line.boundingBox;
          boxes.add(OcrLineBox(line.text, box.left, box.top, box.right, box.bottom));
        }
      }
      final reconstructed = reconstructReceiptText(boxes);
      final recognizedText = reconstructed.trim().isNotEmpty ? reconstructed : result.text;
      directCategory.clear();
      _parse(recognizedText);
      setState(() {
        ocrText = recognizedText;
        scanned = true;
      });
      if (recognizedText.trim().isEmpty) {
        _showSnack(context, '영수증에서 글자를 찾지 못했습니다. 내용을 직접 입력해 주세요.');
      }
    } catch (e) {
      debugPrint('영수증 글자 인식 오류: $e');
      if (mounted) {
        _showSnack(
          context,
          _localizeGeneralError(e, fallback: '영수증 글자를 읽지 못했습니다. 사진을 다시 찍거나 직접 입력해 주세요.'),
        );
      }
    } finally {
      try {
        await recognizer?.close();
      } catch (e) {
        debugPrint('영수증 글자 인식 정리 오류: $e');
      }
      if (mounted) setState(() => busy = false);
    }
  }

  /// 보상형 광고를 시청하면 압축한 영수증 사진을 Gemini 정밀 판독 Edge Function으로 보내
  /// 사용 월/일·금액·상호명·지출 종류·직접 분류·사용 용도를 자동으로 채운다.
  Future<void> runAiScan() async {
    final file = image;
    if (file == null) {
      _showSnack(context, '먼저 영수증 사진을 촬영하거나 불러와 주세요.');
      return;
    }
    if (busy || aiBusy) return;
    setState(() => aiBusy = true);
    try {
      final adResult = await AdService.instance.showRewardedAd();
      if (!mounted) return;
      if (adResult == RewardedAdResult.dismissed) {
        _showSnack(context, '광고를 끝까지 시청해야 AI 정밀 판독을 사용할 수 있습니다.');
        return;
      }
      if (adResult != RewardedAdResult.rewarded) {
        _showSnack(context, '광고를 불러오지 못해 AI 정밀 판독을 지금 사용할 수 없습니다. 잠시 후 다시 시도하거나 무료 빠른 판독을 이용해 주세요.');
        return;
      }
      // 광고 시청 완료(onUserEarnedReward) 후 최대 1600px JPEG로 압축해 Edge Function으로 보낸다.
      final result = await ReceiptAiService.analyzeFile(
        file,
        invoke: (body) async {
          final response = await db.functions.invoke('analyze-receipt', body: body);
          return response.data;
        },
      );
      if (!mounted) return;
      setState(() {
        _applyAiResult(result);
        aiFilled = true;
      });
      _showSnack(context, 'AI 정밀 판독 결과를 채웠습니다. 저장 전에 내용을 확인해 주세요.');
    } on ReceiptAiException catch (e) {
      if (mounted) _showSnack(context, e.message);
    } catch (e) {
      debugPrint('AI 정밀 판독 오류: $e');
      if (mounted) {
        _showSnack(context, _localizeGeneralError(e, fallback: 'AI 정밀 판독에 실패했습니다. 잠시 후 다시 시도해 주세요.'));
      }
    } finally {
      if (mounted) setState(() => aiBusy = false);
    }
  }

  /// AI 정밀 판독 결과를 입력칸에 반영한다. 판독하지 못한 값은 기존 입력을 유지한다.
  void _applyAiResult(ReceiptAiResult result) {
    if (result.usedOn.isNotEmpty) usedOn.text = result.usedOn;
    if (result.amount > 0) amount.text = money.format(result.amount);
    if (result.merchantName.isNotEmpty) merchant.text = result.merchantName;
    final mapping = mapAiCategoryToApp(
      aiCategory: result.category,
      customCategory: result.customCategory,
      purpose: result.purpose,
    );
    category = mapping.category;
    directCategory.text = mapping.directCategory;
    if (result.purpose.isNotEmpty) purpose.text = result.purpose;
  }

  void _parse(String text) {
    final parsedDate = parseUsedOn(text);
    if (parsedDate != null) usedOn.text = parsedDate;

    final parsedAmount = parseAmount(text);
    amount.text = parsedAmount == null ? '' : money.format(parsedAmount);

    category = suggestCategory(text);
    merchant.text = parseMerchant(text) ?? '';
  }

  Future<void> save() async {
    if (!_isValidDate(usedOn.text.trim())) {
      _showSnack(context, '사용 날짜를 정확히 입력해 주세요. (예: 2026-12-18)');
      return;
    }
    final amountToSave = amountValue;
    if (amountToSave <= 0) {
      _showSnack(context, '금액을 확인해 주세요.');
      return;
    }
    if (purpose.text.trim().isEmpty) {
      _showSnack(context, '사용 용도를 입력해 주세요.');
      return;
    }
    if (expenseType == 'company' && place.text.trim().isEmpty) {
      _showSnack(context, '회사 지출의 사용 장소를 입력해 주세요.');
      return;
    }
    final directCategoryText = category == 'other' ? directCategory.text.trim() : '';
    final storedPurpose = buildStoredPurpose(purpose.text.trim(), directCategory: directCategoryText);
    setState(() => busy = true);
    try {
      var user = db.auth.currentUser;
      if (user == null) {
        // 앱 시작 시 익명 로그인이 끝나지 않았거나 세션이 만료된 경우 저장 직전에 한 번 더 시도한다.
        try {
          await db.auth.signInAnonymously();
        } catch (e) {
          debugPrint('저장 전 기기 자동 연결 재시도 오류: $e');
        }
        user = db.auth.currentUser;
      }
      if (user == null) {
        if (mounted) {
          _showSnack(context, '기기 자동 연결이 되어 있지 않아 저장할 수 없습니다. 잠시 후 다시 시도해 주세요.');
        }
        return;
      }
      final id = const Uuid().v4();
      String? imagePath;
      if (image != null) {
        final bytes = await image!.readAsBytes();
        if (bytes.isEmpty) {
          if (mounted) {
            _showSnack(context, '영수증 사진 파일이 비어 있어 업로드하지 않았습니다. 사진을 다시 찍거나 다시 불러와 주세요.');
          }
          return;
        }
        imagePath = '${user.id}/$id.jpg';
        await db.storage.from('receipts').uploadBinary(
          imagePath,
          bytes,
          fileOptions: const FileOptions(upsert: true, contentType: 'image/jpeg'),
        );
      }
      final receipt = await db
          .from('receipts')
          .insert({
            'id': id,
            'user_id': user.id,
            'image_path': imagePath,
            'receipt_type': 'paper_or_card',
            'ocr_text': ocrText,
            'ocr_status': aiFilled ? 'ai_gemini' : (scanned ? 'local_ocr' : 'manual'),
          })
          .select('id')
          .single();
      await db.from('expenses').insert({
        'user_id': user.id,
        'receipt_id': receipt['id'],
        'expense_type': expenseType,
        'used_on': usedOn.text.trim(),
        'amount': amountToSave,
        'merchant_name': merchant.text.trim(),
        'purpose': storedPurpose,
        'place': expenseType == 'company' ? place.text.trim() : null,
        'memo': expenseType == 'company' ? memo.text.trim() : null,
        'category': category,
        'category_source': aiFilled ? 'ai_gemini' : (scanned ? 'ocr_rule_suggestion' : 'manual'),
        'is_confirmed': true,
      });
      if (!mounted) return;
      _showSnack(context, '영수증과 지출 정보가 저장되었습니다.');
      setState(() {
        image = null;
        ocrText = '';
        scanned = false;
        aiFilled = false;
        usedOn.text = DateFormat('yyyy-MM-dd').format(DateTime.now());
        amount.clear();
        merchant.clear();
        purpose.clear();
        directCategory.clear();
        place.clear();
        memo.clear();
      });
    } catch (e) {
      debugPrint('저장 오류: $e');
      if (mounted) _showSnack(context, _localizeGeneralError(e, fallback: '저장에 실패했습니다. 잠시 후 다시 시도해 주세요.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text('${widget.mode.label} 지출 등록', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: (busy || aiBusy) ? null : () => choose(ImageSource.camera),
              icon: const Icon(Icons.camera_alt),
              label: const Text('영수증 촬영'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: (busy || aiBusy) ? null : () => choose(ImageSource.gallery),
              icon: const Icon(Icons.photo),
              label: const Text('사진 불러오기'),
            ),
          ),
        ],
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
                      errorBuilder: (context, error, stackTrace) => const SizedBox(
                        height: 150,
                        child: Center(child: Text('사진을 표시하지 못했습니다.')),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: fullScreenHintBadge(),
                  ),
                ],
              ),
            ),
          ),
        )
      else
        const SizedBox(height: 12),
      // 사진 미리보기 바로 아래(사진이 없으면 촬영/불러오기 버튼 바로 아래)에
      // 무료 빠른 판독 / 광고 시청 AI 정밀 판독 버튼을 항상 나란히 둔다.
      ReceiptScanButtons(
        busy: busy,
        aiBusy: aiBusy,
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
        const Text('✨ AI 정밀 판독 완료 · 저장 전 내용을 확인하고 수정하세요.', style: TextStyle(color: Colors.green))
      else if (scanned)
        const Text('⚡ 빠른 판독 완료 · 저장 전 내용을 확인하고 수정하세요.', style: TextStyle(color: Colors.green)),
      _field('사용 월 / 일 (AI 판독 · 수정 가능)', usedOn, hint: '예: 2026-12-18'),
      _field('금액 (AI 판독 · 수정 가능)', amount, numeric: true),
      _field('영수증 상호명 (AI 판독)', merchant),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        // 자동 판독 종류가 바뀌면 키가 바뀌어 새 추천값이 화면에 바로 반영된다.
        key: ValueKey('category-$category'),
        initialValue: category,
        decoration: const InputDecoration(labelText: '지출 종류 (AI 판독 · 수정 가능)', border: OutlineInputBorder()),
        items: _categoryMenuItems,
        onChanged: (v) => setState(() => category = v ?? 'other'),
      ),
      if (category == 'other') _field('기타 지출 종류 (직접 입력)', directCategory, hint: '예: 세탁, 약국, 통신비'),
      _field('사용 용도 (직접 입력)', purpose, hint: '예: 점심 식사, 현장 소모품 구입'),
      if (expenseType == 'company') ...[
        _field('사용 장소 (직접 입력)', place, hint: '예: OO공장 전기실 / OO거래처'),
        _field('비고 (직접 입력)', memo, hint: '선택 입력'),
      ],
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: (busy || aiBusy) ? null : save,
        icon: const Icon(Icons.cloud_upload),
        label: Text(busy ? '저장 중...' : '확인하고 클라우드 저장'),
      ),
      const SizedBox(height: 8),
      const Text('지출 종류는 영수증 문구를 바탕으로 한 1차 판독입니다. 최종 분류는 저장 전에 직접 확인할 수 있습니다.', style: TextStyle(fontSize: 12, color: Colors.grey)),
    ],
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

/// 영수증 사진 미리보기 아래(사진이 없으면 촬영/불러오기 버튼 바로 아래)에 나란히 표시되는 두 판독 버튼.
/// 1) 빠른 판독 — 온디바이스 ML Kit 재판독 (무료 기본 스캐너)
/// 2) AI 정밀 판독 — 보상형 광고 시청 후 Gemini 정밀 판독
class ReceiptScanButtons extends StatelessWidget {
  const ReceiptScanButtons({
    super.key,
    required this.onFastScan,
    required this.onAiScan,
    this.busy = false,
    this.aiBusy = false,
  });

  final VoidCallback? onFastScan;
  final VoidCallback? onAiScan;
  final bool busy;
  final bool aiBusy;

  @override
  Widget build(BuildContext context) {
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
                label: const Text(
                  '빠른 판독',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '무료 기본 스캐너',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: Colors.grey),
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
                label: const Text(
                  'AI 정밀 판독',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '광고 보고 99% 정확 판독',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 영수증 사진 미리보기 위에 올려 두는 작은 '전체 보기' 힌트 배지.
Widget fullScreenHintBadge() => Container(
  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
  decoration: BoxDecoration(
    color: Colors.black54,
    borderRadius: BorderRadius.circular(12),
  ),
  child: const Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.zoom_in, size: 14, color: Colors.white),
      SizedBox(width: 4),
      Text('전체 보기', style: TextStyle(fontSize: 11, color: Colors.white)),
    ],
  ),
);

/// 영수증 이미지를 검은 배경의 전체 화면에서 확대·축소(핀치 줌)해 볼 수 있는 뷰어.
/// 우상단 X 버튼(또는 시스템 뒤로 가기)으로 닫는다.
class FullScreenImageViewer extends StatelessWidget {
  const FullScreenImageViewer({super.key, required this.image});

  final Widget image;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: const Text('영수증 사진'),
        actions: [
          IconButton(
            tooltip: '닫기',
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

enum _ExpensePeriod { thisMonth, lastMonth, custom }

class ExpensesPage extends StatefulWidget {
  const ExpensesPage({super.key, required this.mode, this.onChanged});
  final AppMode mode;
  final VoidCallback? onChanged;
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

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  (DateTime, DateTime) get _range {
    final now = DateTime.now();
    switch (period) {
      case _ExpensePeriod.thisMonth:
        return (DateTime(now.year, now.month, 1), DateTime(now.year, now.month + 1, 0));
      case _ExpensePeriod.lastMonth:
        return (DateTime(now.year, now.month - 1, 1), DateTime(now.year, now.month, 0));
      case _ExpensePeriod.custom:
        final start = customStart ?? DateTime(now.year, now.month, 1);
        final end = customEnd ?? _today;
        return start.isAfter(end) ? (end, start) : (start, end);
    }
  }

  String _dateText(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

  Future<List<Map<String, dynamic>>> _load() async {
    final (start, end) = _range;
    final rows = await db
        .from('expenses')
        .select()
        .eq('expense_type', widget.mode.expenseType)
        .gte('used_on', _dateText(start))
        .lte('used_on', _dateText(end))
        .order('used_on', ascending: !newestFirst)
        .order('created_at', ascending: !newestFirst);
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
    final initialStart = customStart ?? DateTime(now.year, now.month, 1);
    final start = await showDatePicker(
      context: context,
      locale: const Locale('ko', 'KR'),
      initialDate: initialStart,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: '조회 시작일 선택',
      cancelText: '취소',
      confirmText: '다음',
    );
    if (start == null || !mounted) return;
    final initialEnd = (customEnd != null && !customEnd!.isBefore(start)) ? customEnd! : start;
    final end = await showDatePicker(
      context: context,
      locale: const Locale('ko', 'KR'),
      initialDate: initialEnd,
      firstDate: start,
      lastDate: DateTime(2100),
      helpText: '조회 종료일 선택',
      cancelText: '취소',
      confirmText: '확인',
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
    setState(() => exporting = true);
    try {
      final rows = await _future;
      if (!mounted) return;
      if (rows.isEmpty) {
        _showSnack(context, '선택한 기간에 내보낼 지출 내역이 없습니다.');
        return;
      }
      final bytes = buildExpensesWorkbook(rows);
      final dir = await getTemporaryDirectory();
      final (start, end) = _range;
      final file = File('${dir.path}/지출내역_${_dateText(start)}_${_dateText(end)}.xlsx');
      await file.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: '지출 내역 엑셀 파일',
          title: '지출 내역 공유',
        ),
      );
      if (!mounted) return;
      _showSnack(context, '엑셀 파일을 만들었습니다. 공유 화면에서 저장하거나 보낼 수 있습니다.');
    } catch (e) {
      debugPrint('엑셀 내보내기 오류: $e');
      if (!mounted) return;
      _showSnack(context, _localizeGeneralError(e, fallback: '엑셀 파일을 만들지 못했습니다. 잠시 후 다시 시도해 주세요.'));
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (start, end) = _range;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<_ExpensePeriod>(
                segments: const [
                  ButtonSegment(value: _ExpensePeriod.thisMonth, label: Text('이번 달')),
                  ButtonSegment(value: _ExpensePeriod.lastMonth, label: Text('지난달')),
                  ButtonSegment(value: _ExpensePeriod.custom, label: Text('직접 선택')),
                ],
                selected: {period},
                onSelectionChanged: (v) => _selectPeriod(v.first),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Text('${widget.mode.label} · 조회 기간: ${_dateText(start)} ~ ${_dateText(end)}')),
                  TextButton.icon(
                    onPressed: _reload,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('새로고침'),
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
                      label: Text(newestFirst ? '정렬: 최신순' : '정렬: 오래된순'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: exporting ? null : _exportExcel,
                      icon: const Icon(Icons.table_view, size: 18),
                      label: Text(exporting ? '엑셀 만드는 중...' : '엑셀(.xlsx) 내보내기'),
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
            builder: (context, s) {
              if (s.hasError) {
                return _ErrorView(
                  message: _localizeGeneralError(s.error, fallback: '지출 내역을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.'),
                  onRetry: _reload,
                );
              }
              if (!s.hasData) return const Center(child: CircularProgressIndicator());
              final rows = s.data!;
              if (rows.isEmpty) {
                return const Center(child: Text('선택한 기간에 지출 내역이 없습니다.'));
              }
              final total = rows.fold<int>(0, (a, r) => a + ((r['amount'] as num?)?.toInt() ?? 0));
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView(
                  children: [
                    ...rows.map(
                      (r) => ListTile(
                        onTap: () => _openDetail(r),
                        leading: Icon(r['expense_type'] == 'company' ? Icons.business : Icons.person),
                        title: Text(purposeDisplayText(r['purpose']?.toString())),
                        subtitle: Text(
                          '${r['used_on']} · ${r['merchant_name'] ?? ''} · ${categoryDisplayLabel(r['category']?.toString(), r['purpose']?.toString())}${r['place'] == null ? '' : '\n사용 장소: ${r['place']}'}',
                        ),
                        isThreeLine: r['place'] != null,
                        trailing: Text('₩${money.format((r['amount'] as num?)?.toInt() ?? 0)}'),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      child: Text(
                        '합계: ₩${money.format(total)} · ${rows.length}건',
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
    );
  }
}

/// 지출 내역 하나의 상세 화면. 영수증 사진 미리보기와 수정·삭제를 제공한다.
class ExpenseDetailPage extends StatefulWidget {
  const ExpenseDetailPage({super.key, required this.expense, required this.mode});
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
  late final TextEditingController directCategory;
  late final TextEditingController place;
  late final TextEditingController memo;
  late String category;
  bool busy = false;
  bool imageLoading = true;
  String? imageUrl;
  String? imageMessage;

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
    directCategory = TextEditingController(text: parsedPurpose.directCategory ?? '');
    final savedCategory = e['category']?.toString();
    category = const ['meal', 'snack', 'fuel', 'parking', 'other'].contains(savedCategory) ? savedCategory! : 'other';
    place = TextEditingController(text: e['place']?.toString() ?? '');
    memo = TextEditingController(text: e['memo']?.toString() ?? '');
    _loadReceiptImage();
  }

  @override
  void dispose() {
    usedOn.dispose();
    amount.dispose();
    merchant.dispose();
    purpose.dispose();
    directCategory.dispose();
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
      imageMessage = '연결된 영수증 사진이 없습니다.';
      return;
    }
    try {
      final receipt = await db.from('receipts').select('image_path').eq('id', receiptId).maybeSingle();
      final imagePath = receipt?['image_path']?.toString();
      if (imagePath == null || imagePath.isEmpty) {
        if (!mounted) return;
        setState(() {
          imageLoading = false;
          imageMessage = '연결된 영수증 사진이 없습니다.';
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
      debugPrint('영수증 사진 불러오기 오류: $e');
      if (!mounted) return;
      setState(() {
        imageLoading = false;
        imageMessage = '영수증 사진을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.';
      });
    }
  }

  Future<void> _save() async {
    final usedOnText = usedOn.text.trim();
    if (!_isValidDate(usedOnText)) {
      _showSnack(context, '사용 날짜를 정확히 입력해 주세요. (예: 2026-12-18)');
      return;
    }
    final amountToSave = amountValue;
    if (amountToSave <= 0) {
      _showSnack(context, '금액을 확인해 주세요.');
      return;
    }
    if (purpose.text.trim().isEmpty) {
      _showSnack(context, '사용 용도를 입력해 주세요.');
      return;
    }
    if (isCompany && place.text.trim().isEmpty) {
      _showSnack(context, '회사 지출의 사용 장소를 입력해 주세요.');
      return;
    }
    final directCategoryText = category == 'other' ? directCategory.text.trim() : '';
    final storedPurpose = buildStoredPurpose(purpose.text.trim(), directCategory: directCategoryText);
    setState(() => busy = true);
    try {
      await db
          .from('expenses')
          .update({
            'used_on': usedOnText,
            'amount': amountToSave,
            'merchant_name': merchant.text.trim(),
            'category': category,
            'purpose': storedPurpose,
            'place': isCompany ? place.text.trim() : null,
            'memo': isCompany ? memo.text.trim() : null,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', widget.expense['id']);
      if (!mounted) return;
      _showSnack(context, '지출 내역을 수정했습니다.');
      Navigator.of(context).pop(true);
    } catch (e) {
      debugPrint('지출 수정 오류: $e');
      if (mounted) {
        _showSnack(context, _localizeGeneralError(e, fallback: '지출 내역을 수정하지 못했습니다. 잠시 후 다시 시도해 주세요.'));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('지출 내역 삭제'),
        content: const Text('이 지출 내역과 영수증을 삭제할까요?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('삭제')),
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
          debugPrint('영수증 사진 삭제 오류: $e');
        }
      }
      // 2) 지출 내역 → 3) 영수증 기록 순서로 삭제한다.
      await db.from('expenses').delete().eq('id', expenseId);
      if (receiptId != null && receiptId.isNotEmpty) {
        try {
          await db.from('receipts').delete().eq('id', receiptId);
        } catch (e) {
          debugPrint('영수증 기록 삭제 오류: $e');
          receiptCleanupFailed = true;
        }
      }
      if (!mounted) return;
      _showSnack(
        context,
        receiptCleanupFailed ? '지출 내역을 삭제했습니다. 연결된 영수증 기록은 정리하지 못했습니다.' : '지출 내역과 영수증을 삭제했습니다.',
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      debugPrint('지출 삭제 오류: $e');
      if (mounted) {
        _showSnack(context, _localizeGeneralError(e, fallback: '지출 내역을 삭제하지 못했습니다. 잠시 후 다시 시도해 주세요.'));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _openFullScreenImage(String url) {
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
            errorBuilder: (context, error, stackTrace) => const Center(
              child: Text('영수증 사진을 불러오지 못했습니다.', style: TextStyle(color: Colors.white)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _receiptPreview() {
    final Widget child;
    if (imageLoading) {
      child = const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 8),
          Text('영수증 사진을 불러오는 중입니다...'),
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
                    : const SizedBox(
                        height: 220,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 8),
                            Text('영수증 사진을 불러오는 중입니다...'),
                          ],
                        ),
                      ),
                errorBuilder: (context, error, stackTrace) => const SizedBox(
                  height: 120,
                  child: Center(child: Text('영수증 사진을 불러오지 못했습니다.')),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: fullScreenHintBadge(),
              ),
            ],
          ),
        ),
      );
    } else {
      child = SizedBox(
        height: 120,
        child: Center(child: Text(imageMessage ?? '연결된 영수증 사진이 없습니다.')),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(width: double.infinity, child: Center(child: child)),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('지출 상세')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('영수증 사진', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          _receiptPreview(),
          const SizedBox(height: 16),
          _field('사용 월 / 일', usedOn, hint: '예: 2026-12-18'),
          _field('금액', amount, numeric: true),
          _field('영수증 상호명', merchant),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            key: ValueKey('detail-category-$category'),
            initialValue: category,
            decoration: const InputDecoration(labelText: '지출 종류', border: OutlineInputBorder()),
            items: _categoryMenuItems,
            onChanged: busy ? null : (v) => setState(() => category = v ?? 'other'),
          ),
          if (category == 'other') _field('기타 지출 종류 (직접 입력)', directCategory, hint: '예: 세탁, 약국, 통신비'),
          _field('사용 용도', purpose, hint: '예: 점심 식사, 현장 소모품 구입'),
          if (isCompany) ...[
            _field('사용 장소', place, hint: '예: OO공장 전기실 / OO거래처'),
            _field('비고', memo, hint: '선택 입력'),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: busy ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: Text(busy ? '처리 중...' : '수정 저장'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: busy ? null : _delete,
            icon: const Icon(Icons.delete_outline),
            label: const Text('삭제'),
            style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
          ),
        ],
      ),
    ),
  );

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
    builder: (context, s) {
      if (s.hasError) {
        return _ErrorView(
          message: _localizeGeneralError(s.error, fallback: '지출 통계를 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.'),
          onRetry: _reload,
        );
      }
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      final rows = s.data!;
      final dataYears = rows
          .map((r) => int.tryParse((r['used_on']?.toString() ?? '').split('-').first))
          .whereType<int>()
          .toSet();
      final years = {...dataYears, DateTime.now().year, year}.toList()..sort((a, b) => b.compareTo(a));
      final filtered = rows.where((r) => matchesYearMonth(r['used_on']?.toString(), year, month)).toList();
      int sumOf(Iterable<Map<String, dynamic>> list) =>
          list.fold<int>(0, (a, r) => a + ((r['amount'] as num?)?.toInt() ?? 0));
      final total = sumOf(filtered);
      const categories = ['meal', 'snack', 'fuel', 'parking', 'other'];
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('지출 통계', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text('${widget.mode.label} 지출만 집계됩니다.', style: const TextStyle(fontSize: 12, color: Colors.grey)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  key: ValueKey('stat-year-${years.join(',')}-$year'),
                  initialValue: year,
                  decoration: const InputDecoration(labelText: '연도', border: OutlineInputBorder()),
                  items: years.map((y) => DropdownMenuItem(value: y, child: Text('$y년'))).toList(),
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
                  decoration: const InputDecoration(labelText: '월', border: OutlineInputBorder()),
                  items: [
                    const DropdownMenuItem(value: 0, child: Text('전체')),
                    ...List.generate(12, (i) => DropdownMenuItem(value: i + 1, child: Text('${i + 1}월'))),
                  ],
                  onChanged: (v) => setState(() => month = v ?? 0),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('$year년 ${month == 0 ? '전체' : '$month월'} 총지출', style: Theme.of(context).textTheme.titleMedium),
          Text('₩${money.format(total)}', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(widget.mode == AppMode.personal ? Icons.person : Icons.business),
            title: Text('${widget.mode.label} 지출'),
            trailing: Text('₩${money.format(total)}'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.receipt_long),
            title: const Text('내역 건수'),
            trailing: Text('${filtered.length}건'),
          ),
          const Divider(),
          const Text('지출 종류별', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ...categories.map((c) {
            final value = sumOf(filtered.where((r) => r['category'] == c));
            return ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(categoryLabel(c)),
              trailing: Text('₩${money.format(value)}'),
            );
          }),
        ],
      );
    },
  );
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Center(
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
            OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('다시 시도')),
          ],
        ],
      ),
    ),
  );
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

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool busy = false;

  Future<_Credentials?> _askCredentials({
    required String title,
    required String description,
    required String actionLabel,
  }) => showDialog<_Credentials>(
    context: context,
    builder: (_) => _AccountDialog(title: title, description: description, actionLabel: actionLabel),
  );

  Future<void> _linkEmail() async {
    final creds = await _askCredentials(
      title: '이메일 연결하기',
      description: '지금 사용하는 기기 내역을 이메일 계정에 연결합니다. 이메일과 비밀번호(6자 이상)를 입력해 주세요.',
      actionLabel: '연결하기',
    );
    if (creds == null || !mounted) return;
    setState(() => busy = true);
    try {
      final res = await db.auth.updateUser(UserAttributes(email: creds.email, password: creds.password));
      if (!mounted) return;
      final user = res.user;
      final needsConfirm = user?.emailConfirmedAt == null && user?.isAnonymous == true;
      _showSnack(
        context,
        needsConfirm
            ? '이메일 연결 요청을 보냈습니다. 메일함에서 인증 링크를 눌러 주세요.'
            : '이메일 연결이 완료되었습니다. 이제 다른 기기에서도 로그인해 내역을 불러올 수 있습니다.',
      );
    } on AuthException catch (e) {
      debugPrint('이메일 연결 오류: ${e.message}');
      if (mounted) _showSnack(context, _localizeAuthError(e.message));
    } catch (e) {
      debugPrint('이메일 연결 오류: $e');
      if (mounted) _showSnack(context, _localizeGeneralError(e, fallback: '이메일을 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _loadExistingAccount() async {
    final creds = await _askCredentials(
      title: '기존 계정 불러오기',
      description: '이전에 사용하던 이메일 계정으로 로그인하면 그 계정에 저장된 내역을 불러옵니다.',
      actionLabel: '불러오기',
    );
    if (creds == null || !mounted) return;
    setState(() => busy = true);
    try {
      await db.auth.signInWithPassword(email: creds.email, password: creds.password);
      if (!mounted) return;
      _showSnack(context, '기존 계정으로 연결되었습니다. 저장된 내역을 불러옵니다.');
    } on AuthException catch (e) {
      debugPrint('기존 계정 연결 오류: ${e.message}');
      if (mounted) _showSnack(context, _localizeAuthError(e.message));
    } catch (e) {
      debugPrint('기존 계정 연결 오류: $e');
      if (mounted) _showSnack(context, _localizeGeneralError(e, fallback: '기존 계정을 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: db.auth.onAuthStateChange,
    builder: (context, _) {
      final user = db.auth.currentUser;
      final isAnonymous = user?.isAnonymous ?? true;
      final email = user?.email;
      final hasEmail = email != null && email.isNotEmpty;
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('설정', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          const Text('클라우드 백업 (계정 연결)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (isAnonymous) ...[
            const Text('현재 기기 자동 연결 중 (선택 사항: 이메일을 연결하면 폰을 바꿔도 복원할 수 있습니다)'),
            if (hasEmail) ...[
              const SizedBox(height: 8),
              Text('연결 확인 중인 이메일: $email'),
              const Text('메일함에서 인증 링크를 누르면 이메일 연결이 완료됩니다.', style: TextStyle(fontSize: 12, color: Colors.grey)),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: busy ? null : _linkEmail,
              icon: const Icon(Icons.mark_email_read_outlined),
              label: const Text('이메일 연결하기'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: busy ? null : _loadExistingAccount,
              icon: const Icon(Icons.login),
              label: const Text('기존 계정 불러오기'),
            ),
          ] else ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.verified_user_outlined),
              title: const Text('이메일 연결됨'),
              subtitle: Text(email ?? '이메일 정보 없음'),
            ),
          ],
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(),
            ),
          const Divider(height: 32),
          const ListTile(leading: Icon(Icons.cloud_done), title: Text('클라우드 저장'), subtitle: Text('내 계정에만 저장되고 로그인하면 어느 기기에서든 불러옵니다')),
          const ListTile(leading: Icon(Icons.lock), title: Text('계정 데이터 보호'), subtitle: Text('계정마다 따로 보관되어 다른 사람은 내 데이터를 볼 수 없습니다')),
          const ListTile(leading: Icon(Icons.info_outline), title: Text('앱 버전'), subtitle: Text('개발용 0.1.0')),
        ],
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
    final emailText = email.text.trim();
    final passwordText = password.text;
    if (emailText.isEmpty || !RegExp(r'^[^@\s]+@[^@\s]+$').hasMatch(emailText)) {
      setState(() => error = '이메일 주소를 정확히 입력해 주세요. (예: name@naver.com)');
      return;
    }
    if (passwordText.length < 6) {
      setState(() => error = '비밀번호는 6자 이상으로 입력해 주세요.');
      return;
    }
    Navigator.of(context).pop(_Credentials(emailText, passwordText));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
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
            decoration: const InputDecoration(labelText: '이메일', hintText: '예: name@naver.com'),
          ),
          TextField(
            controller: password,
            obscureText: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(labelText: '비밀번호', helperText: '6자 이상 입력'),
          ),
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('취소')),
      FilledButton(onPressed: _submit, child: Text(widget.actionLabel)),
    ],
  );
}
