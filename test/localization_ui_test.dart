// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:receipt_ai/ad_service.dart';
import 'package:receipt_ai/app_strings.dart';
import 'package:receipt_ai/main.dart';
import 'package:receipt_ai/receipt_ai.dart';
import 'package:receipt_ai/receipt_ai_service.dart';
import 'package:receipt_ai/receipt_save.dart';
import 'package:shared_preferences/shared_preferences.dart';

const MethodChannel _mlkitChannel = MethodChannel('google_mlkit_text_recognizer');

/// 앱과 같은 3개 언어 Scope + Locale 구조로 감싼다.
Widget _wrap(Widget home, {AppLanguage language = AppLanguage.ko}) {
  final controller = AppLanguageController.instance;
  controller.resetForTest(language: language);
  return ValueListenableBuilder<AppLanguage>(
    valueListenable: controller,
    builder: (context, lang, _) => AppLanguageScope(
      notifier: controller,
      child: MaterialApp(
        locale: lang.locale,
        supportedLocales: AppLanguage.supportedLocales,
        // ignore: deprecated_member_use
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: home,
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLanguageController.instance.resetForTest();
  });

  tearDown(() {
    AppLanguageController.instance.resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _mlkitChannel,
      null,
    );
    AdService.showRewardedAdOverride = null;
    ReceiptAiService.analyzeOverride = null;
    ReceiptSaveService.userIdOverride = null;
  });

  group('설정 언어 선택기 (세로 목록 바텀시트)', () {
    testWidgets('언어 / Language 항목을 누르면 한국어→English→日本語 순서의 세로 목록이 열리고 현재 언어에 체크가 보인다', (tester) async {
      await tester.pumpWidget(_wrap(const Scaffold(body: LanguageSettingTile())));
      expect(find.text('언어 / Language'), findsOneWidget);
      expect(find.text('한국어'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('language-setting-tile')));
      await tester.pumpAndSettle();

      final ko = find.byKey(const ValueKey('language-option-ko'));
      final en = find.byKey(const ValueKey('language-option-en'));
      final ja = find.byKey(const ValueKey('language-option-ja'));
      expect(ko, findsOneWidget);
      expect(en, findsOneWidget);
      expect(ja, findsOneWidget);

      // 가로 칩/세그먼트가 아니라 세로로 차례차례 나열된다.
      final koTop = tester.getTopLeft(ko).dy;
      final enTop = tester.getTopLeft(en).dy;
      final jaTop = tester.getTopLeft(ja).dy;
      expect(koTop, lessThan(enTop));
      expect(enTop, lessThan(jaTop));
      expect(find.byType(SegmentedButton<Object>), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);

      // 순서 고정: 한국어, English, 日本語
      final texts = tester
          .widgetList<ListTile>(find.descendant(of: find.byType(BottomSheet), matching: find.byType(ListTile)))
          .map((tile) => (tile.title as Text).data)
          .toList();
      expect(texts, ['한국어', 'English', '日本語']);

      // 현재 선택된 한국어에만 체크 표시
      expect(find.descendant(of: ko, matching: find.byIcon(Icons.check)), findsOneWidget);
      expect(find.descendant(of: en, matching: find.byIcon(Icons.check)), findsNothing);
      expect(find.descendant(of: ja, matching: find.byIcon(Icons.check)), findsNothing);
    });

    testWidgets('English를 탭하면 시트가 닫히고 재시작 없이 즉시 전환·저장된다', (tester) async {
      await tester.pumpWidget(_wrap(const Scaffold(body: LanguageSettingTile())));
      await tester.tap(find.byKey(const ValueKey('language-setting-tile')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('language-option-en')));
      await tester.pumpAndSettle();

      // 시트가 닫히고 언어가 즉시 바뀐다.
      expect(find.byType(BottomSheet), findsNothing);
      expect(AppLanguageController.instance.value, AppLanguage.en);
      expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).locale, const Locale('en', 'US'));
      expect(find.text('English'), findsOneWidget);

      // shared_preferences에 저장된다.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(appLanguagePrefsKey), 'en');

      // 다시 열면 English에 체크가 있다.
      await tester.tap(find.byKey(const ValueKey('language-setting-tile')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byKey(const ValueKey('language-option-en')), matching: find.byIcon(Icons.check)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byKey(const ValueKey('language-option-ko')), matching: find.byIcon(Icons.check)),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('language-option-ja')));
      await tester.pumpAndSettle();
      expect(AppLanguageController.instance.value, AppLanguage.ja);
      expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).locale, const Locale('ja', 'JP'));
      expect(prefs.getString(appLanguagePrefsKey), 'ja');
    });
  });

  group('3개 언어 UI', () {
    testWidgets('English 등록 화면: 영문 라벨·8개 칩·English 상태 문구', (tester) async {
      tester.view.physicalSize = const Size(1200, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrap(
          const Scaffold(body: ReceiptEntryPage(mode: AppMode.personal)),
          language: AppLanguage.en,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Personal expense entry'), findsOneWidget);
      expect(find.text('Take a photo'), findsOneWidget);
      expect(find.text('Choose photos'), findsOneWidget);
      expect(find.text('Quick scan'), findsOneWidget);
      expect(find.text('AI detailed scan'), findsOneWidget);
      expect(find.text('Item (enter manually)'), findsOneWidget);
      expect(find.text('Category (AI scan · editable)'), findsOneWidget);
      final chipLabels = tester.widgetList<ChoiceChip>(find.byType(ChoiceChip)).map((chip) => (chip.label as Text).data).toList();
      expect(chipLabels, [
        'Food',
        'Snacks & Cafe',
        'Transport',
        'Living',
        'Health',
        'Housing & Utilities',
        'Work Supplies',
        'Other',
      ]);
    });

    testWidgets('日本語登録画面: 日本語ラベル・8個チップ', (tester) async {
      tester.view.physicalSize = const Size(1200, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrap(
          const Scaffold(body: ReceiptEntryPage(mode: AppMode.personal)),
          language: AppLanguage.ja,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('個人の支出登録'), findsOneWidget);
      expect(find.text('レシートを撮影'), findsOneWidget);
      expect(find.text('品目（手動入力）'), findsOneWidget);
      expect(find.text('食費'), findsOneWidget);
      expect(find.text('その他'), findsOneWidget);
    });

    testWidgets('English 화면에서 AI 판독 품목이 여러 개면 맨 앞 품목 + etc.로 채운다', (tester) async {
      tester.view.physicalSize = const Size(1200, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ReceiptSaveService.userIdOverride = 'test-user-id';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        _mlkitChannel,
        (call) async {
          if (call.method == 'vision#startTextRecognizer') {
            return {'text': '테스트매장\n2026-12-01\n9,000원', 'blocks': <dynamic>[]};
          }
          return null;
        },
      );
      AdService.showRewardedAdOverride = () async => RewardedAdResult.rewarded;
      ReceiptAiService.analyzeOverride = () async => const ReceiptAiResult(
        usedOn: '2026-12-18',
        amount: 8000,
        merchantName: '신촌마트',
        category: 'snack',
        purpose: '신쫄이사과, 티오피라떼',
      );

      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: ReceiptEntryPage(
              mode: AppMode.personal,
              pickImageOverride: (_) async => XFile('/tmp/receipt-l10n-test.jpg'),
              pickImagesOverride: () async => [XFile('/tmp/receipt-l10n-test.jpg')],
            ),
          ),
          language: AppLanguage.en,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Choose photos'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('AI detailed scan'));
      await tester.pumpAndSettle();
      expect(find.text('Watch ad and scan'), findsOneWidget);
      await tester.tap(find.text('Watch ad and scan'));
      await tester.pumpAndSettle();

      expect(find.text('신촌마트'), findsOneWidget);
      expect(find.text('신쫄이사과 etc.'), findsOneWidget);
      expect(find.text('신쫄이사과, 티오피라떼'), findsNothing);
      expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('category-chip-snack'))).selected, isTrue);
      expect(find.textContaining('Filled in the AI detailed scan results.'), findsOneWidget);
    });
  });
}
