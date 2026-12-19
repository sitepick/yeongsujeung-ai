// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:receipt_ai/ad_service.dart';
import 'package:receipt_ai/main.dart';
import 'package:receipt_ai/personal_budget.dart';
import 'package:receipt_ai/receipt_ai.dart';
import 'package:receipt_ai/receipt_ai_service.dart';
import 'package:receipt_ai/receipt_save.dart';
import 'package:shared_preferences/shared_preferences.dart';

ReceiptAiResult _aiResult({
  String usedOn = '2026-12-18',
  int amount = 18000,
  String merchantName = '알콩달콩순두부',
  String category = 'meal',
  String customCategory = '',
  String purpose = '점심 식사 (순두부)',
}) => ReceiptAiResult(
  usedOn: usedOn,
  amount: amount,
  merchantName: merchantName,
  category: category,
  customCategory: customCategory,
  purpose: purpose,
);

const MethodChannel _mlkitChannel = MethodChannel('google_mlkit_text_recognizer');
int _recognizeCalls = 0;

Future<void> _openEntry(
  WidgetTester tester, {
  AppMode mode = AppMode.personal,
  Future<XFile?> Function(ImageSource source)? pickImageOverride,
  Future<List<XFile>> Function()? pickImagesOverride,
}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ReceiptEntryPage(
          mode: mode,
          // 테스트에서는 카메라/갤러리 플러그인 대신 가짜 사진 경로를 돌려준다.
          pickImageOverride: pickImageOverride ?? (_) async => XFile('/tmp/receipt-ai-test-receipt.jpg'),
          pickImagesOverride: pickImagesOverride,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openEntryWithPhoto(WidgetTester tester, {AppMode mode = AppMode.personal}) async {
  await _openEntry(tester, mode: mode);
  await tester.tap(find.widgetWithText(OutlinedButton, '사진 불러오기'));
  await tester.pumpAndSettle();
}

/// AI 정밀 판독 확인 창(AlertDialog) 안의 제목·내용을 찾는다.
Finder _inDialog(Finder matching) => find.descendant(of: find.byType(AlertDialog), matching: matching);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    _recognizeCalls = 0;
    ReceiptSaveService.userIdOverride = 'test-user-id';
    ReceiptSaveService.resetOverrideIdCounterForTest();
    SharedPreferences.setMockInitialValues({});
    AdService.resetInterstitialForTest();
    // 테스트 환경에는 ML Kit 플러그인이 없으므로 가짜 OCR 응답을 돌려줘
    // 무료 빠른 판독이 실제 기기처럼 완료되도록 한다.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _mlkitChannel,
      (call) async {
        if (call.method == 'vision#startTextRecognizer') {
          _recognizeCalls++;
          return {
            'text': '빠른판독매장\n2026-12-01\n9,000원',
            'blocks': <dynamic>[],
          };
        }
        return null;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _mlkitChannel,
      null,
    );
    AdService.showRewardedAdOverride = null;
    ReceiptAiService.analyzeOverride = null;
    ReceiptAiService.invokeOverride = null;
    ReceiptSaveService.saveOverride = null;
    ReceiptSaveService.userIdOverride = null;
    AdService.resetInterstitialForTest();
  });

  group('ReceiptScanButtons', () {
    testWidgets('빠른 판독·AI 정밀 판독 버튼과 보조 문구가 나란히 보이고 이모지 없이 아이콘만 쓴다', (tester) async {
      var fast = 0;
      var ai = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiptScanButtons(
              onFastScan: () => fast++,
              onAiScan: () => ai++,
            ),
          ),
        ),
      );
      expect(find.text('빠른 판독'), findsOneWidget);
      expect(find.text('AI 정밀 판독'), findsOneWidget);
      expect(find.text('무료 기본 스캐너'), findsOneWidget);
      // 5회 충전·남은 횟수 개념 없이 광고 1회로 최대 5장을 판독한다고 안내한다.
      expect(find.text('광고 보고 최대 5장 판독'), findsOneWidget);
      expect(find.textContaining('남은 정밀 판독'), findsNothing);
      expect(find.textContaining('5회 충전'), findsNothing);
      // 이모지는 텍스트에서 빠지고 아이콘만 남는다.
      expect(find.textContaining('⚡'), findsNothing);
      expect(find.textContaining('✨'), findsNothing);
      expect(find.byIcon(Icons.bolt), findsOneWidget);
      expect(find.byIcon(Icons.auto_awesome), findsOneWidget);
      // 두 버튼 라벨은 한 줄로 고정한다.
      expect(tester.widget<Text>(find.text('빠른 판독')).maxLines, 1);
      expect(tester.widget<Text>(find.text('AI 정밀 판독')).maxLines, 1);

      await tester.tap(find.text('빠른 판독'));
      await tester.tap(find.text('AI 정밀 판독'));
      expect(fast, 1);
      expect(ai, 1);
    });
  });

  group('등록 화면 판독 버튼', () {
    testWidgets('사진을 고르면 무료 빠른 판독이 자동 실행되고 미리보기 아래에 두 판독 버튼이 나타난다', (tester) async {
      await _openEntryWithPhoto(tester);
      expect(_recognizeCalls, 1);
      expect(find.text('빠른판독매장'), findsOneWidget);
      expect(find.text('9,000'), findsOneWidget);
      expect(find.text('빠른 판독'), findsOneWidget);
      expect(find.text('AI 정밀 판독'), findsOneWidget);
      expect(find.text('광고 보고 최대 5장 판독'), findsOneWidget);
    });

    testWidgets('AI 정밀 판독: 확인 창에서 광고를 끝까지 보면 선택한 1장을 바로 판독한다', (tester) async {
      await _openEntryWithPhoto(tester);

      var adCalls = 0;
      var analyzed = 0;
      AdService.showRewardedAdOverride = () async {
        adCalls++;
        return RewardedAdResult.rewarded;
      };
      ReceiptAiService.analyzeOverride = () async {
        analyzed++;
        return _aiResult();
      };

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();

      // 버튼을 누르면 광고가 아니라 확인 창을 먼저 보여 준다.
      expect(_inDialog(find.text('AI 정밀 판독')), findsOneWidget);
      expect(_inDialog(find.text('짧은 광고를 끝까지 보면 선택한 1장을 AI가 정밀 판독합니다.')), findsOneWidget);
      expect(_inDialog(find.widgetWithText(TextButton, '취소')), findsOneWidget);
      expect(_inDialog(find.widgetWithText(FilledButton, '광고 보고 판독하기')), findsOneWidget);
      expect(adCalls, 0);
      expect(analyzed, 0);

      await tester.tap(find.text('광고 보고 판독하기'));
      await tester.pumpAndSettle();

      expect(adCalls, 1);
      expect(analyzed, 1);
      expect(find.text('2026-12-18'), findsOneWidget);
      expect(find.text('18,000'), findsOneWidget);
      expect(find.text('알콩달콩순두부'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('category-chip-food'))).selected, isTrue);
      expect(find.text('점심 식사 (순두부)'), findsOneWidget);
      expect(find.textContaining('AI 정밀 판독 결과를 채웠습니다.'), findsOneWidget);
      // 충전·차감·남은 횟수 문구는 더 이상 없다.
      expect(find.textContaining('남은 정밀 판독'), findsNothing);
      expect(find.textContaining('남은 횟수'), findsNothing);
    });

    testWidgets('AI 정밀 판독: 기타 분류면 기타 칩이 선택되고 직접 입력 칸 없이 품목만 채워진다', (tester) async {
      await _openEntryWithPhoto(tester);
      AdService.showRewardedAdOverride = () async => RewardedAdResult.rewarded;
      ReceiptAiService.analyzeOverride = () async => _aiResult(
        amount: 8000,
        merchantName: 'OO약국',
        category: 'other',
        customCategory: '약국',
        purpose: '감기약',
      );

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('광고 보고 판독하기'));
      await tester.pumpAndSettle();

      expect(find.text('8,000'), findsOneWidget);
      expect(find.text('OO약국'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('category-chip-other'))).selected, isTrue);
      expect(find.textContaining('기타 지출 종류 (직접 입력)'), findsNothing);
      expect(find.text('약국'), findsNothing);
      expect(find.text('감기약'), findsOneWidget);
    });

    testWidgets('광고를 끝까지 보지 않으면 판독하지 않고 안내한다', (tester) async {
      await _openEntryWithPhoto(tester);

      var analyzed = 0;
      AdService.showRewardedAdOverride = () async => RewardedAdResult.dismissed;
      ReceiptAiService.analyzeOverride = () async {
        analyzed++;
        return _aiResult();
      };

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('광고 보고 판독하기'));
      await tester.pumpAndSettle();

      expect(analyzed, 0);
      expect(find.text('광고를 끝까지 시청해야 AI 정밀 판독이 진행됩니다.'), findsOneWidget);
      expect(find.text('18,000'), findsNothing);
      expect(find.text('알콩달콩순두부'), findsNothing);
      // 무료 빠른 판독으로 채워진 값은 그대로 남는다.
      expect(find.text('9,000'), findsOneWidget);
    });

    testWidgets('확인 창에서 취소하면 광고도 판독도 하지 않는다', (tester) async {
      await _openEntryWithPhoto(tester);

      var adCalls = 0;
      var analyzed = 0;
      AdService.showRewardedAdOverride = () async {
        adCalls++;
        return RewardedAdResult.rewarded;
      };
      ReceiptAiService.analyzeOverride = () async {
        analyzed++;
        return _aiResult();
      };

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();
      await tester.tap(_inDialog(find.text('취소')));
      await tester.pumpAndSettle();

      expect(adCalls, 0);
      expect(analyzed, 0);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('18,000'), findsNothing);
      expect(find.text('9,000'), findsOneWidget);
    });

    testWidgets('광고를 불러오지 못하면 멈추지 않고 무료 빠른 판독을 안내한다', (tester) async {
      await _openEntryWithPhoto(tester);

      AdService.showRewardedAdOverride = () async => RewardedAdResult.unavailable;

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('광고 보고 판독하기'));
      await tester.pumpAndSettle();

      expect(
        find.text('광고를 불러오지 못해 지금 AI 정밀 판독을 할 수 없습니다. 잠시 후 다시 시도하거나 무료 빠른 판독을 이용해 주세요.'),
        findsOneWidget,
      );
      // 실패 후에도 버튼은 다시 누를 수 있는 상태로 돌아온다.
      final button = tester.widget<FilledButton>(
        find.ancestor(of: find.text('AI 정밀 판독'), matching: find.byType(FilledButton)),
      );
      expect(button.onPressed, isNotNull);
    });

    testWidgets('AI 서버 오류는 한국어 안내로 보여 주고 다시 시도할 수 있다', (tester) async {
      await _openEntryWithPhoto(tester);
      AdService.showRewardedAdOverride = () async => RewardedAdResult.rewarded;

      ReceiptAiService.analyzeOverride = () async =>
          throw const ReceiptAiException('AI 정밀 판독 서버에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.');

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('광고 보고 판독하기'));
      await tester.pumpAndSettle();

      expect(
        find.text('AI 정밀 판독 서버에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.'),
        findsOneWidget,
      );
      final button = tester.widget<FilledButton>(
        find.ancestor(of: find.text('AI 정밀 판독'), matching: find.byType(FilledButton)),
      );
      expect(button.onPressed, isNotNull);
    });

    testWidgets('무료 빠른 판독 버튼을 누르면 온디바이스 판독을 다시 실행한다', (tester) async {
      await _openEntryWithPhoto(tester);
      expect(_recognizeCalls, 1);
      await tester.tap(find.text('빠른 판독'));
      await tester.pumpAndSettle();
      expect(_recognizeCalls, 2);
      expect(find.text('빠른판독매장'), findsOneWidget);
      // 사진이 이미 있으면 선택 시트 없이 바로 재판독한다.
      expect(find.text('영수증 사진 가져오기'), findsNothing);
    });

    testWidgets('미리보기 사진을 탭하면 전체 화면 뷰어에서 확대·축소할 수 있고 닫기 X로 돌아온다', (tester) async {
      await _openEntryWithPhoto(tester);
      expect(find.text('전체 보기'), findsOneWidget);

      await tester.tap(find.text('전체 보기'));
      await tester.pumpAndSettle();

      expect(find.byType(FullScreenImageViewer), findsOneWidget);
      final viewer = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
      expect(viewer.minScale, 0.8);
      expect(viewer.maxScale, 4.0);
      expect(find.byIcon(Icons.close), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenImageViewer), findsNothing);
      expect(find.text('빠른 판독'), findsOneWidget);
    });

    testWidgets('FullScreenImageViewer는 검은 배경에 InteractiveViewer(0.8~4.0)와 닫기 버튼을 보여 준다', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const FullScreenImageViewer(image: ColoredBox(color: Colors.white)),
                    ),
                  ),
                  child: const Text('열기'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
      expect(scaffold.backgroundColor, Colors.black);
      final viewer = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
      expect(viewer.minScale, 0.8);
      expect(viewer.maxScale, 4.0);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenImageViewer), findsNothing);
    });
  });

  group('단일 등록 저장', () {
    testWidgets('빠른 판독으로 채운 값을 한 건만 저장하고 저장 뒤 화면을 비운다', (tester) async {
      await _openEntryWithPhoto(tester);
      await tester.enterText(
        find.widgetWithText(TextFormField, '품목 (직접 입력)'),
        '점심 식사',
      );

      final saved = <ReceiptSavePayload>[];
      ReceiptSaveService.saveOverride = (payload) async => saved.add(payload);

      await tester.ensureVisible(find.text('저장'));
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(saved.length, 1);
      final payload = saved.single;
      expect(payload.expenseType, 'personal');
      expect(payload.usedOn, '2026-12-01');
      expect(payload.amount, 9000);
      expect(payload.merchantName, '빠른판독매장');
      expect(payload.purpose, '점심 식사');
      expect(payload.ocrStatus, 'local_ocr');
      expect(payload.categorySource, 'ocr_rule_suggestion');
      expect(payload.image, isNotNull);
      // 이번 달(테스트 실행일 기준 2026-12) 날짜라 안내 문구 없이 기본 저장 문구만 보여 준다.
      expect(find.text('영수증과 지출 정보가 저장되었습니다.'), findsOneWidget);
      // 저장 뒤에는 입력값이 비워진다.
      expect(find.text('9,000'), findsNothing);
    });

    testWidgets('사용 용도를 비워도 저장할 수 있고 빈 용도는 빈 문자열로 넘긴다', (tester) async {
      await _openEntryWithPhoto(tester);

      final saved = <ReceiptSavePayload>[];
      ReceiptSaveService.saveOverride = (payload) async => saved.add(payload);

      await tester.ensureVisible(find.text('저장'));
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(find.textContaining('사용 용도를 입력해 주세요.'), findsNothing);
      expect(saved.length, 1);
      expect(saved.single.purpose, '');
      expect(saved.single.place, '');
      expect(find.text('영수증과 지출 정보가 저장되었습니다.'), findsOneWidget);
    });

    testWidgets('회사 모드에서 사용 장소를 비워도 저장된다', (tester) async {
      await _openEntry(tester, mode: AppMode.company);
      await tester.enterText(find.widgetWithText(TextFormField, '사용 월 / 일 (AI 판독 · 수정 가능)'), '2026-12-18');
      await tester.enterText(find.widgetWithText(TextFormField, '금액 (AI 판독 · 수정 가능)'), '12000');

      final saved = <ReceiptSavePayload>[];
      ReceiptSaveService.saveOverride = (payload) async => saved.add(payload);

      await tester.ensureVisible(find.text('저장'));
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(find.textContaining('사용 장소를 입력해 주세요.'), findsNothing);
      expect(saved.length, 1);
      expect(saved.single.expenseType, 'company');
      expect(saved.single.place, '');
      expect(saved.single.purpose, '');
    });

    testWidgets('이번 달이 아닌 날짜로 저장하면 내역 탭 전체/해당 월에서 확인하라고 안내한다', (tester) async {
      await _openEntryWithPhoto(tester);
      await tester.enterText(
        find.widgetWithText(TextFormField, '사용 월 / 일 (AI 판독 · 수정 가능)'),
        '2024-01-07',
      );

      ReceiptSaveService.saveOverride = (_) async {};

      await tester.ensureVisible(find.text('저장'));
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining("내역 탭 → '전체' 또는 해당 월에서 확인할 수 있습니다."),
        findsOneWidget,
      );
    });
  });

  group('사진 없을 때 판독 버튼', () {
    testWidgets('사진이 없어도 촬영/불러오기 버튼 아래에 두 판독 버튼이 항상 보인다', (tester) async {
      await _openEntry(tester);
      expect(find.text('영수증 촬영'), findsOneWidget);
      expect(find.text('사진 불러오기'), findsOneWidget);
      expect(find.text('빠른 판독'), findsOneWidget);
      expect(find.text('AI 정밀 판독'), findsOneWidget);
      expect(find.text('무료 기본 스캐너'), findsOneWidget);
      expect(find.text('광고 보고 최대 5장 판독'), findsOneWidget);
      // 미리보기 사진이 없으니 촬영/불러오기 버튼 바로 아래에 놓인다.
      expect(
        tester.getTopLeft(find.text('빠른 판독')).dy,
        greaterThan(tester.getBottomLeft(find.text('사진 불러오기')).dy),
      );
    });

    testWidgets('사진 없이 무료 빠른 판독을 누르면 선택 시트가 뜨고, 사진 불러오기를 고르면 바로 빠른 판독한다', (tester) async {
      final sources = <ImageSource>[];
      await _openEntry(tester, pickImageOverride: (source) async {
        sources.add(source);
        return XFile('/tmp/receipt-ai-test-receipt.jpg');
      });
      expect(_recognizeCalls, 0);

      await tester.tap(find.text('빠른 판독'));
      await tester.pumpAndSettle();

      expect(find.text('영수증 사진 가져오기'), findsOneWidget);
      expect(find.widgetWithText(ListTile, '영수증 촬영'), findsOneWidget);
      expect(find.widgetWithText(ListTile, '사진 불러오기'), findsOneWidget);

      await tester.tap(find.widgetWithText(ListTile, '사진 불러오기'));
      await tester.pumpAndSettle();

      expect(sources, [ImageSource.gallery]);
      expect(_recognizeCalls, 1);
      expect(find.text('영수증 사진 가져오기'), findsNothing);
      expect(find.text('빠른판독매장'), findsOneWidget);
      expect(find.text('9,000'), findsOneWidget);
      expect(find.text('빠른 판독'), findsOneWidget);
      expect(find.text('AI 정밀 판독'), findsOneWidget);
    });

    testWidgets('사진 없이 무료 빠른 판독에서 영수증 촬영을 고르면 카메라로 가져와 빠른 판독한다', (tester) async {
      final sources = <ImageSource>[];
      await _openEntry(tester, pickImageOverride: (source) async {
        sources.add(source);
        return XFile('/tmp/receipt-ai-test-receipt.jpg');
      });

      await tester.tap(find.text('빠른 판독'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, '영수증 촬영'));
      await tester.pumpAndSettle();

      expect(sources, [ImageSource.camera]);
      expect(_recognizeCalls, 1);
      expect(find.text('빠른판독매장'), findsOneWidget);
    });

    testWidgets('사진 없이 AI 정밀 판독을 누르면 선택 시트가 뜨고, 사진을 가져온 뒤 확인 창에서 광고를 보면 AI 판독을 실행한다', (tester) async {
      final sources = <ImageSource>[];
      await _openEntry(tester, pickImageOverride: (source) async {
        sources.add(source);
        return XFile('/tmp/receipt-ai-test-receipt.jpg');
      });
      var adCalls = 0;
      AdService.showRewardedAdOverride = () async {
        adCalls++;
        return RewardedAdResult.rewarded;
      };
      ReceiptAiService.analyzeOverride = () async => _aiResult();
      expect(_recognizeCalls, 0);

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();

      expect(find.text('영수증 사진 가져오기'), findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, '사진 불러오기'));
      await tester.pumpAndSettle();

      expect(sources, [ImageSource.gallery]);
      // 사진이 없을 때 AI 정밀 판독은 무료 빠른 판독을 거치지 않고 바로 확인 창을 띄운다.
      expect(_recognizeCalls, 0);
      expect(find.text('영수증 사진 가져오기'), findsNothing);
      expect(_inDialog(find.text('짧은 광고를 끝까지 보면 선택한 1장을 AI가 정밀 판독합니다.')), findsOneWidget);
      expect(adCalls, 0);

      await tester.tap(find.text('광고 보고 판독하기'));
      await tester.pumpAndSettle();

      expect(adCalls, 1);
      expect(find.text('2026-12-18'), findsOneWidget);
      expect(find.text('18,000'), findsOneWidget);
      expect(find.text('알콩달콩순두부'), findsOneWidget);
      expect(find.textContaining('AI 정밀 판독 결과를 채웠습니다.'), findsOneWidget);
    });

    testWidgets('사진 없이 AI 정밀 판독 시트에서 닫으면 아무것도 실행하지 않는다', (tester) async {
      final sources = <ImageSource>[];
      await _openEntry(tester, pickImageOverride: (source) async {
        sources.add(source);
        return XFile('/tmp/receipt-ai-test-receipt.jpg');
      });
      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();
      expect(find.text('영수증 사진 가져오기'), findsOneWidget);
      // 시트 바깥을 눌러 닫는다.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('영수증 사진 가져오기'), findsNothing);
      expect(sources, isEmpty);
      expect(_recognizeCalls, 0);
    });
  });

  group('개인 모드 전용 용돈 체크박스', () {
    testWidgets('개인 모드 단건 등록의 품목 바로 아래에 용돈 체크박스가 기본 체크로 보인다', (tester) async {
      await _openEntry(tester, mode: AppMode.personal);
      final checkbox = find.byKey(const ValueKey('allowance-checkbox-single'));
      expect(checkbox, findsOneWidget);
      expect(find.text('용돈'), findsOneWidget);
      expect(
        tester.getTopLeft(checkbox).dy,
        greaterThan(tester.getTopLeft(find.widgetWithText(TextFormField, '품목 (직접 입력)')).dy),
      );
      final check = tester.widget<Checkbox>(
        find.descendant(of: checkbox, matching: find.byType(Checkbox)),
      );
      expect(check.value, isTrue);

      // 체크를 풀면 용돈 제외 상태가 된다.
      await tester.tap(checkbox);
      await tester.pump();
      expect(
        tester.widget<Checkbox>(find.descendant(of: checkbox, matching: find.byType(Checkbox))).value,
        isFalse,
      );
    });

    testWidgets('회사 모드 등록 화면에는 용돈 체크박스가 절대 보이지 않는다', (tester) async {
      await _openEntry(tester, mode: AppMode.company);
      expect(find.byKey(const ValueKey('allowance-checkbox-single')), findsNothing);
      expect(find.text('용돈'), findsNothing);
    });

    testWidgets('용돈을 체크 해제하고 저장하면 지출 ID가 용돈 제외 목록에 저장되고 다음 입력은 다시 체크 상태다', (tester) async {
      await _openEntryWithPhoto(tester);
      final saved = <ReceiptSavePayload>[];
      ReceiptSaveService.saveOverride = (payload) async => saved.add(payload);

      await tester.tap(find.byKey(const ValueKey('allowance-checkbox-single')));
      await tester.pump();
      await tester.ensureVisible(find.text('저장'));
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(saved.length, 1);
      final ids = await PersonalBudgetStore.instance.loadNonAllowanceIds();
      expect(ids, {'test-expense-id-0'});
      // 저장 후 입력폼이 비워지면서 체크박스는 기본값(체크)으로 돌아온다.
      final check = tester.widget<Checkbox>(
        find.descendant(
          of: find.byKey(const ValueKey('allowance-checkbox-single')),
          matching: find.byType(Checkbox),
        ),
      );
      expect(check.value, isTrue);
    });

    testWidgets('기본 체크 상태로 저장하면 용돈 제외 목록에 추가하지 않는다', (tester) async {
      await _openEntryWithPhoto(tester);
      ReceiptSaveService.saveOverride = (_) async {};

      await tester.ensureVisible(find.text('저장'));
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(await PersonalBudgetStore.instance.loadNonAllowanceIds(), isEmpty);
    });

    testWidgets('영수증을 저장해도 전면 광고를 호출하지 않는다', (tester) async {
      await _openEntryWithPhoto(tester);
      ReceiptSaveService.saveOverride = (_) async {};
      var interstitialCalls = 0;
      AdService.showInterstitialOverride = () async {
        interstitialCalls++;
        return true;
      };

      await tester.ensureVisible(find.text('저장'));
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(interstitialCalls, 0);
      expect(find.text('영수증과 지출 정보가 저장되었습니다.'), findsOneWidget);
    });
  });

  group('AdService / AdBannerWidget', () {
    testWidgets('위젯 테스트 환경에서는 광고 호출을 건너뛰고 안전하게 미지원을 돌려준다', (tester) async {
      expect(AdService.instance.adsAvailable, isFalse);
      expect(await AdService.instance.showRewardedAd(), RewardedAdResult.unavailable);
      // 초기화도 플러그인 호출 없이 조용히 끝난다.
      await AdService.instance.initialize();
    });

    testWidgets('배너 위젯은 광고가 없을 때 공간을 차지하지 않는다', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            bottomNavigationBar: SafeArea(top: false, child: AdBannerWidget()),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(AdBannerWidget), findsOneWidget);
      // 높이 0이라 내비게이션 바 레이아웃을 밀어 올리지 않는다.
      expect(tester.getSize(find.byType(AdBannerWidget)).height, 0);
    });
  });
}
