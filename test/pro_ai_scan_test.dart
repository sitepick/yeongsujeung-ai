// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:receipt_ai/ad_service.dart';
import 'package:receipt_ai/main.dart';
import 'package:receipt_ai/pro_subscription.dart';
import 'package:receipt_ai/receipt_ai.dart';
import 'package:receipt_ai/receipt_ai_service.dart';
import 'package:receipt_ai/receipt_save.dart';
import 'package:shared_preferences/shared_preferences.dart';

const MethodChannel _mlkitChannel = MethodChannel('google_mlkit_text_recognizer');

ReceiptAiResult _aiResult() => const ReceiptAiResult(
  usedOn: '2026-12-18',
  amount: 18000,
  merchantName: '알콩달콩순두부',
  category: 'meal',
  customCategory: '',
  purpose: '점심 식사 (순두부)',
);

Future<void> _openEntry(WidgetTester tester, {int photos = 1}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ReceiptEntryPage(
          mode: AppMode.personal,
          pickImageOverride: (_) async => XFile('/tmp/pro-ai-test-receipt.jpg'),
          pickImagesOverride: () async => [
            for (var i = 1; i <= photos; i++) XFile('/tmp/pro-ai-test-receipt-$i.jpg'),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 사진 1장을 골라 단일 등록 폼에 사진을 올린다(자동 빠른 판독 포함).
Future<void> _loadOnePhoto(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(OutlinedButton, '사진 불러오기'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ProAccessController.instance.resetForTest();
    AdService.resetInterstitialForTest();
    ReceiptSaveService.userIdOverride = 'test-user-id';
    ReceiptSaveService.resetOverrideIdCounterForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _mlkitChannel,
      (call) async {
        if (call.method == 'vision#startTextRecognizer') {
          return {'text': '빠른판독매장\n2026-12-01\n9,000원', 'blocks': <dynamic>[]};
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
    AdService.resetInterstitialForTest();
    ReceiptAiService.analyzeOverride = null;
    ReceiptSaveService.saveOverride = null;
    ReceiptSaveService.userIdOverride = null;
    ProAccessController.instance.resetForTest();
  });

  testWidgets('Pro 이면 AI 정밀 판독이 광고·확인 창 없이 바로 실행되고 라벨도 광고 문구가 없다', (tester) async {
    ProAccessController.instance.resetForTest(isPro: true);
    var adCalls = 0;
    AdService.showRewardedAdOverride = () async {
      adCalls++;
      return RewardedAdResult.rewarded;
    };
    var analyzeCalls = 0;
    ReceiptAiService.analyzeOverride = () async {
      analyzeCalls++;
      return _aiResult();
    };

    await _openEntry(tester);
    await _loadOnePhoto(tester);
    expect(find.text('광고 없이 바로 판독'), findsOneWidget);
    expect(find.text('광고 보고 최대 5장 판독'), findsNothing);

    await tester.tap(find.text('AI 정밀 판독'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(adCalls, 0);
    expect(analyzeCalls, 1);
    expect(find.text('18,000'), findsOneWidget);
    expect(find.textContaining('AI 정밀 판독 결과를 채웠습니다.'), findsOneWidget);
  });

  testWidgets('Pro 이면 일괄(2장) AI 정밀 판독도 광고 없이 카드마다 실행된다', (tester) async {
    ProAccessController.instance.resetForTest(isVip: true);
    var adCalls = 0;
    AdService.showRewardedAdOverride = () async {
      adCalls++;
      return RewardedAdResult.rewarded;
    };
    var analyzeCalls = 0;
    ReceiptAiService.analyzeOverride = () async {
      analyzeCalls++;
      return _aiResult();
    };

    await _openEntry(tester, photos: 2);
    await tester.tap(find.widgetWithText(OutlinedButton, '사진 불러오기'));
    await tester.pumpAndSettle();
    expect(find.text('광고 없이 바로 판독'), findsOneWidget);

    await tester.tap(find.text('AI 정밀 판독'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(adCalls, 0);
    expect(analyzeCalls, 2);
  });

  testWidgets('Pro 가 아니면 기존처럼 광고 확인 창을 먼저 띄운다', (tester) async {
    var adCalls = 0;
    AdService.showRewardedAdOverride = () async {
      adCalls++;
      return RewardedAdResult.rewarded;
    };
    ReceiptAiService.analyzeOverride = () async => _aiResult();

    await _openEntry(tester);
    await _loadOnePhoto(tester);
    expect(find.text('광고 보고 최대 5장 판독'), findsOneWidget);

    await tester.tap(find.text('AI 정밀 판독'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(adCalls, 0);
    await tester.tap(find.text('광고 보고 판독하기'));
    await tester.pumpAndSettle();
    expect(adCalls, 1);
  });
}
