import 'dart:io';
// Flutter 3.47+ 기본 템플릿은 package:material_ui를 쓰지만, 구버전 Flutter(3.24+) 호환을 위해
// 기존 material.dart를 유지한다.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'receipt_parser.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
final money = NumberFormat('#,##0', 'ko_KR');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseAnonKey);
  }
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
    theme: ThemeData(colorSchemeSeed: const Color(0xff176b55), useMaterial3: true),
    home: cloudReady ? const AuthGate() : const SetupNotice(),
  );
}

class SetupNotice extends StatelessWidget {
  const SetupNotice({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('영수증 AI')),
    body: const Padding(
      padding: EdgeInsets.all(24),
      child: Text('클라우드 연결 설정이 필요합니다.\n\nREADME.md의 Supabase 설정 후 아래 명령으로 실행하세요.\n\nflutter run --dart-define=SUPABASE_URL=프로젝트URL --dart-define=SUPABASE_ANON_KEY=공개키'),
    ),
  );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: db.auth.onAuthStateChange,
    builder: (context, snapshot) => db.auth.currentUser == null ? const LoginPage() : const HomePage(),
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
    setState(() => busy = true);
    try {
      if (signup) {
        await db.auth.signUp(email: email.text.trim(), password: password.text);
      } else {
        await db.auth.signInWithPassword(email: email.text.trim(), password: password.text);
      }
    } on AuthException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('영수증 AI')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(Icons.receipt_long, size: 64, color: Color(0xff176b55)),
        Text(signup ? '회원가입' : '로그인', style: Theme.of(context).textTheme.headlineMedium),
        TextField(controller: email, decoration: const InputDecoration(labelText: '이메일')),
        TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: '비밀번호')),
        const SizedBox(height: 20),
        FilledButton(onPressed: busy ? null : submit, child: Text(busy ? '처리 중...' : signup ? '가입하기' : '로그인')),
        TextButton(onPressed: () => setState(() => signup = !signup), child: Text(signup ? '로그인으로 돌아가기' : '회원가입')),
      ],
    ),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  int _refreshTick = 0;

  Future<List<Map<String, dynamic>>> load() async {
    final rows = await db.from('expenses').select().order('used_on', ascending: false);
    return List<Map<String, dynamic>>.from(rows);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _dashboard(),
      ExpensesPage(key: ValueKey('list-$_refreshTick')),
      const ReceiptEntryPage(),
      StatisticsPage(key: ValueKey('stats-$_refreshTick')),
      const SettingsPage(),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('영수증 AI'), actions: [IconButton(onPressed: () => db.auth.signOut(), icon: const Icon(Icons.logout))]),
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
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
    );
  }

  Widget _dashboard() => FutureBuilder<List<Map<String, dynamic>>>(
    key: ValueKey('dashboard-$_refreshTick'),
    future: load(),
    builder: (context, s) {
      final rows = s.data ?? [];
      final month = DateFormat('yyyy-MM').format(DateTime.now());
      final current = rows.where((r) => (r['used_on'] as String).startsWith(month)).toList();
      final total = current.fold<int>(0, (a, r) => a + ((r['amount'] as num?)?.toInt() ?? 0));
      final company = current.where((r) => r['expense_type'] == 'company').fold<int>(0, (a, r) => a + ((r['amount'] as num?)?.toInt() ?? 0));
      return RefreshIndicator(
        onRefresh: () async => setState(() => _refreshTick++),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('이번 달 총지출', style: Theme.of(context).textTheme.titleMedium),
            Text('₩${money.format(total)}', style: Theme.of(context).textTheme.headlineLarge),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _stat('영수증', '${current.length}건', Icons.receipt)),
                const SizedBox(width: 12),
                Expanded(child: _stat('회사 지출', '₩${money.format(company)}', Icons.business)),
              ],
            ),
            const SizedBox(height: 24),
            const Text('최근 지출', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ...current.take(5).map(
              (r) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(r['expense_type'] == 'company' ? Icons.business : Icons.person),
                title: Text((r['purpose'] ?? '용도 미입력').toString()),
                subtitle: Text('${r['used_on']} · ${categoryLabel(r['category'])}'),
                trailing: Text('₩${money.format((r['amount'] as num?)?.toInt() ?? 0)}'),
              ),
            ),
            if (s.hasError) Text('불러오기 오류: ${s.error}'),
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

String categoryLabel(String? c) => switch (c) {
  'meal' => '식대',
  'snack' => '간식',
  'fuel' => '차량 유지비 · 주유',
  'parking' => '차량 유지비 · 주차',
  'other' => '기타',
  _ => '미분류',
};

class ReceiptEntryPage extends StatefulWidget {
  const ReceiptEntryPage({super.key});
  @override
  State<ReceiptEntryPage> createState() => _ReceiptEntryPageState();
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
  String expenseType = 'personal';
  String category = 'other';
  String ocrText = '';
  bool busy = false;
  bool scanned = false;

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

  Future<void> choose(ImageSource source) async {
    final x = await picker.pickImage(source: source, imageQuality: 85);
    if (x == null || !mounted) return;
    setState(() {
      image = File(x.path);
      busy = true;
      scanned = false;
    });
    final recognizer = TextRecognizer(script: TextRecognitionScript.korean);
    try {
      final result = await recognizer.processImage(InputImage.fromFilePath(x.path));
      if (!mounted) return;
      _parse(result.text);
      setState(() {
        ocrText = result.text;
        scanned = true;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('문자 인식 실패: $e')));
      }
    } finally {
      await recognizer.close();
      if (mounted) setState(() => busy = false);
    }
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
    final amountToSave = amountValue;
    if (amountToSave <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('금액을 확인해 주세요.')));
      return;
    }
    if (purpose.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('사용 용도를 입력해 주세요.')));
      return;
    }
    if (expenseType == 'company' && place.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('회사 지출의 사용 장소를 입력해 주세요.')));
      return;
    }
    setState(() => busy = true);
    try {
      final user = db.auth.currentUser!;
      final id = const Uuid().v4();
      String? imagePath;
      if (image != null) {
        imagePath = '${user.id}/$id.jpg';
        await db.storage.from('receipts').upload(imagePath, image!, fileOptions: const FileOptions(upsert: true, contentType: 'image/jpeg'));
      }
      final receipt = await db
          .from('receipts')
          .insert({
            'id': id,
            'user_id': user.id,
            'image_path': imagePath,
            'receipt_type': 'paper_or_card',
            'ocr_text': ocrText,
            'ocr_status': scanned ? 'local_ocr' : 'manual',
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
        'purpose': purpose.text.trim(),
        'place': expenseType == 'company' ? place.text.trim() : null,
        'memo': expenseType == 'company' ? memo.text.trim() : null,
        'category': category,
        'category_source': scanned ? 'ocr_rule_suggestion' : 'manual',
        'is_confirmed': true,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('영수증과 지출 정보가 저장되었습니다.')));
      setState(() {
        image = null;
        ocrText = '';
        scanned = false;
        usedOn.text = DateFormat('yyyy-MM-dd').format(DateTime.now());
        amount.clear();
        merchant.clear();
        purpose.clear();
        place.clear();
        memo.clear();
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('저장 실패: $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      const Text('영수증 등록', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'personal', label: Text('개인 지출'), icon: Icon(Icons.person)),
          ButtonSegment(value: 'company', label: Text('회사 지출'), icon: Icon(Icons.business)),
        ],
        selected: {expenseType},
        onSelectionChanged: (v) => setState(() => expenseType = v.first),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: busy ? null : () => choose(ImageSource.camera),
              icon: const Icon(Icons.camera_alt),
              label: const Text('영수증 촬영'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: busy ? null : () => choose(ImageSource.gallery),
              icon: const Icon(Icons.photo),
              label: const Text('사진 불러오기'),
            ),
          ),
        ],
      ),
      if (image != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(image!, height: 150, fit: BoxFit.cover)),
        ),
      if (busy) const LinearProgressIndicator(),
      if (scanned) const Text('OCR 판독 완료 · 저장 전 내용을 확인하고 수정하세요.', style: TextStyle(color: Colors.green)),
      _field('사용 월 / 일 (AI 판독 후 수정 가능)', usedOn, hint: 'YYYY-MM-DD'),
      _field('금액 (AI 판독 후 수정 가능)', amount, numeric: true),
      _field('영수증 상호명 (AI 판독)', merchant),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        // OCR로 추천 종류가 바뀌면 키가 바뀌어 새 추천값이 화면에 바로 반영된다.
        key: ValueKey('category-$category'),
        initialValue: category,
        decoration: const InputDecoration(labelText: '지출 종류 (AI 추천 · 수정 가능)', border: OutlineInputBorder()),
        items: const [
          DropdownMenuItem(value: 'meal', child: Text('식대')),
          DropdownMenuItem(value: 'snack', child: Text('간식')),
          DropdownMenuItem(value: 'fuel', child: Text('차량 유지비 - 주유')),
          DropdownMenuItem(value: 'parking', child: Text('차량 유지비 - 주차')),
          DropdownMenuItem(value: 'other', child: Text('기타')),
        ],
        onChanged: (v) => setState(() => category = v ?? 'other'),
      ),
      _field('사용 용도 (직접 입력)', purpose, hint: '예: 점심 식사, 현장 소모품 구입'),
      if (expenseType == 'company') ...[
        _field('사용 장소 (직접 입력)', place, hint: '예: OO공장 전기실 / OO거래처'),
        _field('비고 (직접 입력)', memo, hint: '선택 입력'),
      ],
      const SizedBox(height: 16),
      FilledButton.icon(onPressed: busy ? null : save, icon: const Icon(Icons.cloud_upload), label: Text(busy ? '저장 중...' : '확인하고 클라우드 저장')),
      const SizedBox(height: 8),
      const Text('AI 분류는 영수증 문구를 바탕으로 한 1차 추천입니다. 최종 분류는 저장 전에 직접 확인할 수 있습니다.', style: TextStyle(fontSize: 12, color: Colors.grey)),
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

class ExpensesPage extends StatelessWidget {
  const ExpensesPage({super.key});
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: db.from('expenses').select().order('used_on', ascending: false),
    builder: (context, s) {
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      final rows = List<Map<String, dynamic>>.from(s.data as List);
      return ListView(
        children: rows.map((r) => ListTile(
          leading: Icon(r['expense_type'] == 'company' ? Icons.business : Icons.person),
          title: Text((r['purpose'] ?? '용도 미입력').toString()),
          subtitle: Text(
            '${r['used_on']} · ${r['merchant_name'] ?? ''} · ${categoryLabel(r['category'])}${r['place'] == null ? '' : '\n사용 장소: ${r['place']}'}',
          ),
          isThreeLine: r['place'] != null,
          trailing: Text('₩${money.format((r['amount'] as num?)?.toInt() ?? 0)}'),
        )).toList(),
      );
    },
  );
}

class StatisticsPage extends StatelessWidget {
  const StatisticsPage({super.key});
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: db.from('expenses').select('expense_type,category,amount'),
    builder: (context, s) {
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      final rows = List<Map<String, dynamic>>.from(s.data as List);
      int sum(String type) => rows.where((r) => r['expense_type'] == type).fold<int>(0, (a, r) => a + ((r['amount'] as num?)?.toInt() ?? 0));
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('지출 통계', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          ListTile(title: const Text('개인 지출'), trailing: Text('₩${money.format(sum('personal'))}')),
          ListTile(title: const Text('회사 지출'), trailing: Text('₩${money.format(sum('company'))}')),
          const Divider(),
          ...['meal', 'snack', 'fuel', 'parking', 'other'].map((c) {
            final v = rows.where((r) => r['category'] == c).fold<int>(0, (a, r) => a + ((r['amount'] as num?)?.toInt() ?? 0));
            return ListTile(title: Text(categoryLabel(c)), trailing: Text('₩${money.format(v)}'));
          }),
        ],
      );
    },
  );
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: const [
      Text('설정', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      ListTile(leading: Icon(Icons.cloud_done), title: Text('클라우드 저장'), subtitle: Text('Supabase 계정별 저장')),
      ListTile(leading: Icon(Icons.lock), title: Text('계정 데이터 보호'), subtitle: Text('사용자별 접근 정책(RLS) 적용')),
      ListTile(leading: Icon(Icons.info_outline), title: Text('앱 버전'), subtitle: Text('개발용 0.1.0')),
    ],
  );
}
