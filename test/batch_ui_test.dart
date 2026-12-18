import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:receipt_ai/ad_service.dart';
import 'package:receipt_ai/ai_credit_store.dart';
import 'package:receipt_ai/main.dart';
import 'package:receipt_ai/receipt_ai.dart';
import 'package:receipt_ai/receipt_ai_service.dart';
import 'package:receipt_ai/receipt_save.dart';

const MethodChannel _mlkitChannel = MethodChannel('google_mlkit_text_recognizer');
int _recognizeCalls = 0;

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

List<XFile> _xfiles(int count) => [for (var i = 1; i <= count; i++) XFile('/tmp/receipt-batch-$i.jpg')];

/// 일괄 등록 화면을 연다. 카메라는 1장, 갤러리는 테스트가 준 장수를 돌려준다.
Future<void> _openEntry(
  WidgetTester tester, {
  AppMode mode = AppMode.personal,
  required List<XFile> Function() images,
}) async {
  tester.view.physicalSize = const Size(1200, 8000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ReceiptEntryPage(
          mode: mode,
          pickImageOverride: (_) async => XFile('/tmp/receipt-batch-camera.jpg'),
          pickImagesOverride: () async => images(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapLoadPhotos(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(OutlinedButton, '사진 불러오기'));
  await tester.pumpAndSettle();
}

/// 충전 안내 창처럼 사용자 입력을 기다리는 동안에는 진행 표시(무한 애니메이션)가 계속 돌아
/// pumpAndSettle이 끝나지 않으므로, 정해진 만큼만 프레임을 진행시킨다.
Future<void> _pumpDialog(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Finder _batchCard(int number) => find.byKey(ValueKey('batch-card-$number'));

Finder _fieldIn(int number, String label) =>
    find.descendant(of: _batchCard(number), matching: find.widgetWithText(TextFormField, label));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    _recognizeCalls = 0;
    AiCreditStore.installForTesting(AiCreditStore(storage: InMemoryAiCreditStorage()));
    ReceiptSaveService.userIdOverride = 'test-user-id';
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
    AiCreditStore.installForTesting(null);
  });

  group('1~5장 선택', () {
    testWidgets('1장을 고르면 기존 단일 입력 폼 그대로이고 자동 무료 판독이 실행된다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(1));
      await _tapLoadPhotos(tester);

      expect(_recognizeCalls, 1);
      expect(find.text('개인 지출 등록'), findsOneWidget);
      expect(find.text('확인하고 클라우드 저장'), findsOneWidget);
      expect(find.text('1번 사진'), findsNothing);
      expect(find.text('총 1장 선택됨'), findsNothing);
      expect(find.text('빠른판독매장'), findsOneWidget);
    });

    testWidgets('3장을 고르면 카드 3개가 생기고 3장 모두 무료 빠른 판독된다(횟수 차감 없음)', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);

      expect(find.text('개인 지출 일괄 등록'), findsOneWidget);
      expect(find.text('총 3장 선택됨'), findsOneWidget);
      for (final number in [1, 2, 3]) {
        expect(_batchCard(number), findsOneWidget);
        expect(find.text('$number번 사진'), findsOneWidget);
      }
      expect(find.text('3건 전체 저장'), findsOneWidget);

      // 사진마다 온디바이스 판독이 한 번씩 돌고 상태가 '성공'이 된다.
      expect(_recognizeCalls, 3);
      expect(find.text('성공'), findsNWidgets(3));
      expect(find.text('빠른판독매장'), findsNWidgets(3));
      expect(find.text('9,000'), findsNWidgets(3));

      // 무료 빠른 판독은 광고·횟수를 쓰지 않는다.
      expect(AiCreditStore.current.credits, 0);
      expect(find.text('광고 보고 5회 충전'), findsOneWidget);
      expect(find.text('남은 정밀 판독 0회'), findsNothing);
    });

    testWidgets('5장을 고르면 카드 5개가 생긴다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(5));
      await _tapLoadPhotos(tester);

      expect(find.text('총 5장 선택됨'), findsOneWidget);
      expect(_batchCard(5), findsOneWidget);
      expect(find.text('5건 전체 저장'), findsOneWidget);
      expect(_recognizeCalls, 5);
    });

    testWidgets('7장을 고르면 앞 5장만 남기고 안내 문구를 보여 준다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(7));
      await _tapLoadPhotos(tester);

      expect(find.text('총 5장 선택됨'), findsOneWidget);
      expect(_batchCard(5), findsOneWidget);
      expect(find.text('6번 사진'), findsNothing);
      expect(find.text('한 번에 최대 5장까지 처리합니다. 앞 5장만 불러왔습니다.'), findsOneWidget);
      expect(_recognizeCalls, 5);
    });

    testWidgets('빠른 판독 버튼을 다시 누르면 3장을 무료로 다시 판독한다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);
      expect(_recognizeCalls, 3);

      await tester.tap(find.text('빠른 판독'));
      await tester.pumpAndSettle();

      expect(_recognizeCalls, 6);
      expect(AiCreditStore.current.credits, 0);
    });

    testWidgets('취소를 누르면 일괄 목록이 비워지고 단일 폼으로 돌아간다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);

      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();

      expect(find.text('개인 지출 일괄 등록'), findsNothing);
      expect(find.text('개인 지출 등록'), findsOneWidget);
      expect(_batchCard(1), findsNothing);
    });
  });

  group('일괄 카드 조작', () {
    testWidgets('X 버튼으로 카드를 빼면 장수와 번호가 다시 매겨진다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);

      await tester.tap(
        find.descendant(of: _batchCard(1), matching: find.byIcon(Icons.close)),
      );
      await tester.pumpAndSettle();

      expect(find.text('총 2장 선택됨'), findsOneWidget);
      expect(_batchCard(3), findsNothing);
      expect(find.text('2건 전체 저장'), findsOneWidget);
      // 남은 카드의 번호가 1, 2로 다시 매겨진다.
      expect(find.text('1번 사진'), findsOneWidget);
      expect(find.text('2번 사진'), findsOneWidget);
    });

    testWidgets('카드 썸네일을 탭하면 전체 화면 뷰어로 확대해 볼 수 있다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(2));
      await _tapLoadPhotos(tester);

      await tester.tap(
        find.descendant(of: _batchCard(1), matching: find.byType(Image)).first,
      );
      await tester.pumpAndSettle();

      expect(find.byType(FullScreenImageViewer), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close).last);
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenImageViewer), findsNothing);
    });

    testWidgets('회사 모드 카드에는 사용 장소·비고 입력이 있다', (tester) async {
      await _openEntry(tester, mode: AppMode.company, images: () => _xfiles(2));
      await _tapLoadPhotos(tester);

      expect(find.text('회사 지출 일괄 등록'), findsOneWidget);
      expect(_fieldIn(1, '사용 장소'), findsOneWidget);
      expect(_fieldIn(1, '비고'), findsOneWidget);
      expect(_fieldIn(2, '사용 장소'), findsOneWidget);
    });
  });

  group('일괄 AI 정밀 판독', () {
    testWidgets('잔여 횟수가 모자라면 광고로 5회 충전 후 3장 판독하고 2회가 남는다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);

      var adCalls = 0;
      var analyzed = 0;
      AdService.showRewardedAdOverride = () async {
        adCalls++;
        return RewardedAdResult.rewarded;
      };
      ReceiptAiService.analyzeOverride = () async {
        analyzed++;
        return _aiResult(amount: 10000 + analyzed);
      };

      await tester.tap(find.text('AI 정밀 판독'));
      await _pumpDialog(tester);

      // 잔여 0회에서는 바로 광고를 틀지 않고 충전 안내를 먼저 보여 준다.
      expect(find.text('AI 정밀 판독 횟수 충전'), findsOneWidget);
      expect(adCalls, 0);
      expect(analyzed, 0);

      await tester.tap(find.text('광고 보고 충전하기'));
      await tester.pumpAndSettle();

      expect(adCalls, 1);
      expect(analyzed, 3);
      // 5회 충전 - 성공 3장 = 2회
      expect(AiCreditStore.current.credits, 2);
      expect(find.text('남은 정밀 판독 2회'), findsOneWidget);
      expect(find.text('성공'), findsNWidgets(3));
      expect(find.text('10,001'), findsOneWidget);
      expect(find.text('10,002'), findsOneWidget);
      expect(find.text('10,003'), findsOneWidget);
    });

    testWidgets('광고를 중간에 닫으면 횟수를 충전하지 않고 판독하지 않는다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);

      var analyzed = 0;
      AdService.showRewardedAdOverride = () async => RewardedAdResult.dismissed;
      ReceiptAiService.analyzeOverride = () async {
        analyzed++;
        return _aiResult();
      };

      await tester.tap(find.text('AI 정밀 판독'));
      await _pumpDialog(tester);
      await tester.tap(find.text('광고 보고 충전하기'));
      await tester.pumpAndSettle();

      expect(analyzed, 0);
      expect(AiCreditStore.current.credits, 0);
      expect(find.text('광고를 끝까지 시청해야 5회가 충전됩니다.'), findsOneWidget);
      // 빠른 판독으로 채운 값은 그대로 남는다.
      expect(find.text('빠른판독매장'), findsNWidgets(3));
    });

    testWidgets('잔여 횟수가 충분하면 광고 없이 바로 판독하고 성공한 장수만큼 차감한다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);
      await AiCreditStore.current.add(5);

      var adCalls = 0;
      AdService.showRewardedAdOverride = () async {
        adCalls++;
        return RewardedAdResult.rewarded;
      };
      ReceiptAiService.analyzeOverride = () async => _aiResult();

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();

      expect(find.text('AI 정밀 판독 횟수 충전'), findsNothing);
      expect(adCalls, 0);
      expect(AiCreditStore.current.credits, 2);
      expect(find.text('남은 정밀 판독 2회'), findsOneWidget);
      expect(find.text('알콩달콩순두부'), findsNWidgets(3));
    });

    testWidgets('판독 진행 중에 AI 정밀 판독 중... (2 / 3)처럼 현재 진행 상태를 보여 준다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);
      await AiCreditStore.current.add(3);

      final gate = Completer<void>();
      var calls = 0;
      ReceiptAiService.analyzeOverride = () async {
        calls++;
        if (calls == 2) await gate.future;
        return _aiResult();
      };

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('AI 정밀 판독 중... (2 / 3)'), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();

      expect(calls, 3);
      expect(AiCreditStore.current.credits, 0);
      expect(find.text('AI 정밀 판독 중... (2 / 3)'), findsNothing);
    });

    testWidgets('AI 판독에 실패한 사진은 횟수를 차감하지 않고 실패 배지로 남긴다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);
      await AiCreditStore.current.add(5);

      var calls = 0;
      ReceiptAiService.analyzeOverride = () async {
        calls++;
        if (calls == 2) {
          throw const ReceiptAiException('AI 판독 결과를 읽지 못했습니다. 잠시 후 다시 시도해 주세요.');
        }
        return _aiResult();
      };

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();

      expect(calls, 3);
      // 성공 2장만 차감: 5 - 2 = 3회
      expect(AiCreditStore.current.credits, 3);
      expect(find.text('실패'), findsOneWidget);
      expect(find.text('AI 판독 결과를 읽지 못했습니다. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(find.textContaining('실패한 사진은 횟수를 차감하지 않았습니다'), findsOneWidget);
    });
  });

  group('일괄 저장', () {
    testWidgets('사용 용도가 빈 카드가 있으면 카드 번호를 알려 주고 저장하지 않는다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);

      final saved = <ReceiptSavePayload>[];
      ReceiptSaveService.saveOverride = (payload) async => saved.add(payload);

      await tester.ensureVisible(find.text('3건 전체 저장'));
      await tester.tap(find.text('3건 전체 저장'));
      await tester.pumpAndSettle();

      expect(saved, isEmpty);
      expect(find.textContaining('1번 사진: 사용 용도를 입력해 주세요.'), findsOneWidget);
      expect(find.textContaining('2번 사진: 사용 용도를 입력해 주세요.'), findsOneWidget);
      expect(find.textContaining('3번 사진: 사용 용도를 입력해 주세요.'), findsOneWidget);
      // 값은 그대로 남아 있다.
      expect(find.text('빠른판독매장'), findsNWidgets(3));
    });

    testWidgets('한 카드만 값이 비어 있어도 나머지 카드를 지우지 않고 그 카드만 알려 준다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);

      // 1·3번 카드만 사용 용도를 채운다.
      await tester.enterText(_fieldIn(1, '사용 용도'), '점심 식사');
      await tester.enterText(_fieldIn(3, '사용 용도'), '현장 소모품');

      final saved = <ReceiptSavePayload>[];
      ReceiptSaveService.saveOverride = (payload) async => saved.add(payload);

      await tester.ensureVisible(find.text('3건 전체 저장'));
      await tester.tap(find.text('3건 전체 저장'));
      await tester.pumpAndSettle();

      expect(saved, isEmpty);
      expect(find.textContaining('2번 사진: 사용 용도를 입력해 주세요.'), findsOneWidget);
      expect(find.textContaining('1번 사진:'), findsNothing);
      expect(find.text('점심 식사'), findsOneWidget);
      expect(find.text('현장 소모품'), findsOneWidget);
    });

    testWidgets('값을 모두 채우면 3건 전체 저장 후 안내 문구를 보여 주고 목록을 비운다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);
      for (final number in [1, 2, 3]) {
        await tester.enterText(_fieldIn(number, '사용 용도'), '$number번 점심');
      }

      final saved = <ReceiptSavePayload>[];
      ReceiptSaveService.saveOverride = (payload) async => saved.add(payload);

      await tester.tap(find.text('3건 전체 저장'));
      await tester.pumpAndSettle();

      expect(saved.length, 3);
      expect(saved.every((p) => p.expenseType == 'personal'), isTrue);
      expect(saved.every((p) => p.amount == 9000), isTrue);
      expect(saved.every((p) => p.usedOn == '2026-12-01'), isTrue);
      expect(saved.every((p) => p.merchantName == '빠른판독매장'), isTrue);
      expect(saved.every((p) => p.ocrStatus == 'local_ocr'), isTrue);
      expect(saved.every((p) => p.categorySource == 'ocr_rule_suggestion'), isTrue);
      expect(saved.map((p) => p.purpose).toList(), ['1번 점심', '2번 점심', '3번 점심']);
      expect(saved.every((p) => p.image != null), isTrue);

      expect(find.text('3건의 지출 내역을 저장했습니다.'), findsOneWidget);
      expect(find.text('개인 지출 일괄 등록'), findsNothing);
      expect(find.text('개인 지출 등록'), findsOneWidget);
    });
  });
}
