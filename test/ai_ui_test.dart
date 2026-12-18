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

Future<void> _openEntry(
  WidgetTester tester, {
  Future<XFile?> Function(ImageSource source)? pickImageOverride,
}) async {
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
          pickImageOverride: pickImageOverride ?? (_) async => XFile('/tmp/receipt-ai-test-receipt.jpg'),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openEntryWithPhoto(WidgetTester tester) async {
  await _openEntry(tester);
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
      expect(find.text('광고 보고 99% 정확 판독'), findsOneWidget);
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
      expect(find.text('광고 보고 99% 정확 판독'), findsOneWidget);
    });

    testWidgets('AI 정밀 판독: 광고 시청 완료 후 판독 결과로 모든 칸이 채워진다', (tester) async {
      await _openEntryWithPhoto(tester);

      AdService.showRewardedAdOverride = () async => RewardedAdResult.rewarded;
      ReceiptAiService.analyzeOverride = () async => _aiResult();

      await tester.tap(find.text('AI 정밀 판독'));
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

      await tester.tap(find.text('AI 정밀 판독'));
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

      await tester.tap(find.text('AI 정밀 판독'));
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

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();

      expect(
        find.text('광고를 불러오지 못해 AI 정밀 판독을 지금 사용할 수 없습니다. 잠시 후 다시 시도하거나 무료 빠른 판독을 이용해 주세요.'),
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

  group('사진 없을 때 판독 버튼', () {
    testWidgets('사진이 없어도 촬영/불러오기 버튼 아래에 두 판독 버튼이 항상 보인다', (tester) async {
      await _openEntry(tester);
      expect(find.text('영수증 촬영'), findsOneWidget);
      expect(find.text('사진 불러오기'), findsOneWidget);
      expect(find.text('빠른 판독'), findsOneWidget);
      expect(find.text('AI 정밀 판독'), findsOneWidget);
      expect(find.text('무료 기본 스캐너'), findsOneWidget);
      expect(find.text('광고 보고 99% 정확 판독'), findsOneWidget);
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

    testWidgets('사진 없이 AI 정밀 판독을 누르면 선택 시트가 뜨고, 사진을 가져온 뒤 광고 시청 후 AI 판독을 실행한다', (tester) async {
      final sources = <ImageSource>[];
      await _openEntry(tester, pickImageOverride: (source) async {
        sources.add(source);
        return XFile('/tmp/receipt-ai-test-receipt.jpg');
      });
      AdService.showRewardedAdOverride = () async => RewardedAdResult.rewarded;
      ReceiptAiService.analyzeOverride = () async => _aiResult();
      expect(_recognizeCalls, 0);

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();

      expect(find.text('영수증 사진 가져오기'), findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, '사진 불러오기'));
      await tester.pumpAndSettle();

      expect(sources, [ImageSource.gallery]);
      // 사진이 없을 때 AI 정밀 판독은 무료 빠른 판독을 거치지 않고 바로 실행된다.
      expect(_recognizeCalls, 0);
      expect(find.text('영수증 사진 가져오기'), findsNothing);
      expect(find.text('2026-12-18'), findsOneWidget);
      expect(find.text('18,000'), findsOneWidget);
      expect(find.text('알콩달콩순두부'), findsOneWidget);
      expect(find.text('AI 정밀 판독 결과를 채웠습니다. 저장 전에 내용을 확인해 주세요.'), findsOneWidget);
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
