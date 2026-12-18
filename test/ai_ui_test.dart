// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:receipt_ai/ad_service.dart';
import 'package:receipt_ai/main.dart';
import 'package:receipt_ai/receipt_ai.dart';
import 'package:receipt_ai/receipt_ai_service.dart';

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

Future<void> _openEntryWithPhoto(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ReceiptEntryPage(
          mode: AppMode.personal,
          // 테스트에서는 카메라/갤러리 플러그인 대신 가짜 사진 경로를 돌려준다.
          pickImageOverride: (_) async => XFile('/tmp/receipt-ai-test-receipt.jpg'),
        ),
      ),
    ),
  );
  await tester.tap(find.widgetWithText(OutlinedButton, '사진 불러오기'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    _recognizeCalls = 0;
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
  });

  group('ReceiptScanButtons', () {
    testWidgets('무료 빠른 판독과 AI 정밀 판독 버튼, 광고 안내 문구가 나란히 보인다', (tester) async {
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
      expect(find.text('⚡ 빠른 판독 (무료)'), findsOneWidget);
      expect(find.text('✨ AI 정밀 판독'), findsOneWidget);
      expect(find.text('광고 보고 99% 정확 판독'), findsOneWidget);

      await tester.tap(find.text('⚡ 빠른 판독 (무료)'));
      await tester.tap(find.text('✨ AI 정밀 판독'));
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
      expect(find.text('⚡ 빠른 판독 (무료)'), findsOneWidget);
      expect(find.text('✨ AI 정밀 판독'), findsOneWidget);
      expect(find.text('광고 보고 99% 정확 판독'), findsOneWidget);
    });

    testWidgets('AI 정밀 판독: 광고 시청 완료 후 판독 결과로 모든 칸이 채워진다', (tester) async {
      await _openEntryWithPhoto(tester);

      AdService.showRewardedAdOverride = () async => RewardedAdResult.rewarded;
      ReceiptAiService.analyzeOverride = () async => _aiResult();

      await tester.tap(find.text('✨ AI 정밀 판독'));
      await tester.pumpAndSettle();

      expect(find.text('2026-12-18'), findsOneWidget);
      expect(find.text('18,000'), findsOneWidget);
      expect(find.text('알콩달콩순두부'), findsOneWidget);
      expect(find.text('식대'), findsOneWidget);
      expect(find.text('점심 식사 (순두부)'), findsOneWidget);
      expect(
        find.text('AI 정밀 판독 결과를 채웠습니다. 저장 전에 내용을 확인해 주세요.'),
        findsOneWidget,
      );
    });

    testWidgets('AI 정밀 판독: 기타 분류면 직접 분류 칸도 채워진다', (tester) async {
      await _openEntryWithPhoto(tester);

      AdService.showRewardedAdOverride = () async => RewardedAdResult.rewarded;
      ReceiptAiService.analyzeOverride = () async => _aiResult(
        amount: 8000,
        merchantName: 'OO약국',
        category: 'other',
        customCategory: '약국',
        purpose: '감기약',
      );

      await tester.tap(find.text('✨ AI 정밀 판독'));
      await tester.pumpAndSettle();

      expect(find.text('8,000'), findsOneWidget);
      expect(find.text('OO약국'), findsOneWidget);
      expect(find.text('기타'), findsWidgets);
      expect(find.text('기타 지출 종류 (직접 입력)'), findsOneWidget);
      expect(find.text('약국'), findsOneWidget);
      expect(find.text('감기약'), findsOneWidget);
    });

    testWidgets('광고를 끝까지 보지 않으면 안내만 하고 칸을 채우지 않는다', (tester) async {
      await _openEntryWithPhoto(tester);

      AdService.showRewardedAdOverride = () async => RewardedAdResult.dismissed;
      ReceiptAiService.analyzeOverride = () async => _aiResult();

      await tester.tap(find.text('✨ AI 정밀 판독'));
      await tester.pumpAndSettle();

      expect(find.text('광고를 끝까지 시청해야 AI 정밀 판독을 사용할 수 있습니다.'), findsOneWidget);
      expect(find.text('18,000'), findsNothing);
      expect(find.text('알콩달콩순두부'), findsNothing);
      // 무료 빠른 판독으로 채워진 값은 그대로 남는다.
      expect(find.text('9,000'), findsOneWidget);
    });

    testWidgets('광고를 불러오지 못하면 멈추지 않고 무료 판독을 안내한다', (tester) async {
      await _openEntryWithPhoto(tester);

      AdService.showRewardedAdOverride = () async => RewardedAdResult.unavailable;

      await tester.tap(find.text('✨ AI 정밀 판독'));
      await tester.pumpAndSettle();

      expect(
        find.text('광고를 불러오지 못해 AI 정밀 판독을 지금 사용할 수 없습니다. 잠시 후 다시 시도하거나 무료 빠른 판독을 이용해 주세요.'),
        findsOneWidget,
      );
      // 실패 후에도 버튼은 다시 누를 수 있는 상태로 돌아온다.
      final button = tester.widget<FilledButton>(
        find.ancestor(of: find.text('✨ AI 정밀 판독'), matching: find.byType(FilledButton)),
      );
      expect(button.onPressed, isNotNull);
    });

    testWidgets('AI 서버 오류는 한국어 안내로 보여 주고 다시 시도할 수 있다', (tester) async {
      await _openEntryWithPhoto(tester);

      AdService.showRewardedAdOverride = () async => RewardedAdResult.rewarded;
      ReceiptAiService.analyzeOverride = () async =>
          throw const ReceiptAiException('AI 정밀 판독 서버에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.');

      await tester.tap(find.text('✨ AI 정밀 판독'));
      await tester.pumpAndSettle();

      expect(
        find.text('AI 정밀 판독 서버에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.'),
        findsOneWidget,
      );
      final button = tester.widget<FilledButton>(
        find.ancestor(of: find.text('✨ AI 정밀 판독'), matching: find.byType(FilledButton)),
      );
      expect(button.onPressed, isNotNull);
    });

    testWidgets('무료 빠른 판독 버튼을 누르면 온디바이스 판독을 다시 실행한다', (tester) async {
      await _openEntryWithPhoto(tester);
      expect(_recognizeCalls, 1);
      await tester.tap(find.text('⚡ 빠른 판독 (무료)'));
      await tester.pumpAndSettle();
      expect(_recognizeCalls, 2);
      expect(find.text('빠른판독매장'), findsOneWidget);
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
