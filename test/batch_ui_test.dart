import 'dart:async';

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

Finder _batchCard(int number) => find.byKey(ValueKey('batch-card-$number'));

Finder _fieldIn(int number, String label) =>
    find.descendant(of: _batchCard(number), matching: find.widgetWithText(TextFormField, label));

Finder _inDialog(Finder matching) => find.descendant(of: find.byType(AlertDialog), matching: matching);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    _recognizeCalls = 0;
    ReceiptSaveService.userIdOverride = 'test-user-id';
    ReceiptSaveService.resetOverrideIdCounterForTest();
    SharedPreferences.setMockInitialValues({});
    AdService.resetInterstitialForTest();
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

  group('1~5장 선택', () {
    testWidgets('1장을 고르면 기존 단일 입력 폼 그대로이고 자동 무료 판독이 실행된다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(1));
      await _tapLoadPhotos(tester);

      expect(_recognizeCalls, 1);
      expect(find.text('개인 지출 등록'), findsOneWidget);
      expect(find.text('저장'), findsOneWidget);
      expect(find.text('1번 사진'), findsNothing);
      expect(find.text('총 1장 선택됨'), findsNothing);
      expect(find.text('빠른판독매장'), findsOneWidget);
    });

    testWidgets('3장을 고르면 카드 3개가 생기고 3장 모두 무료 빠른 판독된다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);

      expect(find.text('개인 지출 일괄 등록'), findsOneWidget);
      expect(find.text('총 3장 선택됨'), findsOneWidget);
      for (final number in [1, 2, 3]) {
        expect(_batchCard(number), findsOneWidget);
        expect(find.text('$number번 사진'), findsOneWidget);
      }
      expect(find.text('3건 저장'), findsOneWidget);

      // 사진마다 온디바이스 판독이 한 번씩 돌고 상태가 '성공'이 된다.
      expect(_recognizeCalls, 3);
      expect(find.text('성공'), findsNWidgets(3));
      expect(find.text('빠른판독매장'), findsNWidgets(3));
      expect(find.text('9,000'), findsNWidgets(3));

      // 무료 빠른 판독은 광고 없이 돈다. AI 판독 안내는 광고 1회로 최대 5장이라는 문구로 바뀌었다.
      expect(find.text('광고 보고 최대 5장 판독'), findsOneWidget);
      expect(find.textContaining('5회 충전'), findsNothing);
      expect(find.textContaining('남은 정밀 판독'), findsNothing);
    });

    testWidgets('5장을 고르면 카드 5개가 생긴다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(5));
      await _tapLoadPhotos(tester);

      expect(find.text('총 5장 선택됨'), findsOneWidget);
      expect(_batchCard(5), findsOneWidget);
      expect(find.text('5건 저장'), findsOneWidget);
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
      expect(find.text('2건 저장'), findsOneWidget);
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
    testWidgets('3장을 고르고 AI 정밀 판독을 누르면 확인 창에서 선택한 3장을 안내하고, 광고를 끝까지 보면 3장을 바로 판독한다', (tester) async {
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
      await tester.pumpAndSettle();

      expect(_inDialog(find.text('AI 정밀 판독')), findsOneWidget);
      expect(
        _inDialog(find.text('짧은 광고를 끝까지 보면 선택한 3장(최대 5장)을 AI가 정밀 판독합니다.')),
        findsOneWidget,
      );
      expect(_inDialog(find.widgetWithText(TextButton, '취소')), findsOneWidget);
      expect(_inDialog(find.widgetWithText(FilledButton, '광고 보고 판독하기')), findsOneWidget);
      expect(adCalls, 0);
      expect(analyzed, 0);

      await tester.tap(find.text('광고 보고 판독하기'));
      await tester.pumpAndSettle();

      expect(adCalls, 1);
      expect(analyzed, 3);
      expect(find.text('성공'), findsNWidgets(3));
      expect(find.text('10,001'), findsOneWidget);
      expect(find.text('10,002'), findsOneWidget);
      expect(find.text('10,003'), findsOneWidget);
      expect(find.textContaining('남은 정밀 판독'), findsNothing);
      expect(find.text('AI 정밀 판독 완료 · 3장을 판독했습니다.'), findsOneWidget);
    });

    testWidgets('광고를 중간에 닫으면 판독하지 않고 안내한다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);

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
      // 빠른 판독으로 채운 값은 그대로 남는다.
      expect(find.text('빠른판독매장'), findsNWidgets(3));
    });

    testWidgets('확인 창에서 취소하면 광고도 판독도 하지 않는다', (tester) async {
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
        return _aiResult();
      };

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();
      await tester.tap(_inDialog(find.text('취소')));
      await tester.pumpAndSettle();

      expect(adCalls, 0);
      expect(analyzed, 0);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('판독 진행 중에 AI 정밀 판독 중... (2 / 3)처럼 현재 진행 상태를 보여 준다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);

      final gate = Completer<void>();
      var calls = 0;
      AdService.showRewardedAdOverride = () async => RewardedAdResult.rewarded;
      ReceiptAiService.analyzeOverride = () async {
        calls++;
        if (calls == 2) await gate.future;
        return _aiResult();
      };

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('광고 보고 판독하기'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('AI 정밀 판독 중... (2 / 3)'), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();

      expect(calls, 3);
      expect(find.text('AI 정밀 판독 중... (2 / 3)'), findsNothing);
    });

    testWidgets('AI 판독에 실패한 사진은 실패 배지로 남기고 성공·실패 장수를 알려 준다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);

      var calls = 0;
      AdService.showRewardedAdOverride = () async => RewardedAdResult.rewarded;
      ReceiptAiService.analyzeOverride = () async {
        calls++;
        if (calls == 2) {
          throw const ReceiptAiException('AI 판독 결과를 읽지 못했습니다. 잠시 후 다시 시도해 주세요.');
        }
        return _aiResult();
      };

      await tester.tap(find.text('AI 정밀 판독'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('광고 보고 판독하기'));
      await tester.pumpAndSettle();

      expect(calls, 3);
      expect(find.text('실패'), findsOneWidget);
      expect(find.text('AI 판독 결과를 읽지 못했습니다. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(find.textContaining('AI 정밀 판독 2장 성공 · 1장 실패'), findsOneWidget);
      expect(find.textContaining('실패한 사진은 다시 시도할 수 있습니다'), findsOneWidget);
    });
  });

  group('일괄 저장', () {
    testWidgets('사용 용도가 비어 있어도 3건 저장된다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);

      final saved = <ReceiptSavePayload>[];
      ReceiptSaveService.saveOverride = (payload) async => saved.add(payload);

      await tester.ensureVisible(find.text('3건 저장'));
      await tester.tap(find.text('3건 저장'));
      await tester.pumpAndSettle();

      expect(find.textContaining('사용 용도를 입력해 주세요.'), findsNothing);
      expect(saved.length, 3);
      expect(saved.every((p) => p.purpose == ''), isTrue);
      expect(saved.every((p) => p.place == ''), isTrue);
      expect(saved.every((p) => p.amount == 9000), isTrue);
      expect(saved.every((p) => p.usedOn == '2026-12-01'), isTrue);
      expect(saved.every((p) => p.merchantName == '빠른판독매장'), isTrue);
      expect(saved.every((p) => p.ocrStatus == 'local_ocr'), isTrue);
      expect(saved.every((p) => p.categorySource == 'ocr_rule_suggestion'), isTrue);
      expect(saved.every((p) => p.image != null), isTrue);

      expect(find.text('3건의 지출 내역을 저장했습니다.'), findsOneWidget);
      expect(find.text('개인 지출 일괄 등록'), findsNothing);
      expect(find.text('개인 지출 등록'), findsOneWidget);
    });

    testWidgets('회사 모드에서 사용 장소를 비워도 전체 저장된다', (tester) async {
      await _openEntry(tester, mode: AppMode.company, images: () => _xfiles(2));
      await _tapLoadPhotos(tester);

      final saved = <ReceiptSavePayload>[];
      ReceiptSaveService.saveOverride = (payload) async => saved.add(payload);

      await tester.ensureVisible(find.text('2건 저장'));
      await tester.tap(find.text('2건 저장'));
      await tester.pumpAndSettle();

      expect(find.textContaining('사용 장소를 입력해 주세요.'), findsNothing);
      expect(saved.length, 2);
      expect(saved.every((p) => p.expenseType == 'company'), isTrue);
      expect(saved.every((p) => p.place == ''), isTrue);
      expect(saved.every((p) => p.purpose == ''), isTrue);
      expect(find.text('2건의 지출 내역을 저장했습니다.'), findsOneWidget);
    });

    testWidgets('날짜가 잘못된 카드가 있으면 번호를 알려 주고 저장하지 않는다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);
      await tester.enterText(_fieldIn(2, '사용 월 / 일'), '2026-02-30');

      final saved = <ReceiptSavePayload>[];
      ReceiptSaveService.saveOverride = (payload) async => saved.add(payload);

      await tester.ensureVisible(find.text('3건 저장'));
      await tester.tap(find.text('3건 저장'));
      await tester.pumpAndSettle();

      expect(saved, isEmpty);
      expect(find.textContaining('2번 사진: 사용 날짜를 정확히 입력해 주세요. (예: 2026-12-18)'), findsOneWidget);
      expect(find.textContaining('1번 사진:'), findsNothing);
      expect(find.textContaining('3번 사진:'), findsNothing);
    });

    testWidgets('입력한 값을 그대로 저장하고 이번 달이 아닌 날짜가 섞이면 확인 안내를 덧붙인다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);
      for (final number in [1, 2, 3]) {
        await tester.enterText(_fieldIn(number, '품목'), '$number번 점심');
      }
      // 3번 카드만 이번 달(2026-12)이 아닌 날짜로 바꾼다.
      await tester.enterText(_fieldIn(3, '사용 월 / 일'), '2025-10-03');

      final saved = <ReceiptSavePayload>[];
      ReceiptSaveService.saveOverride = (payload) async => saved.add(payload);

      await tester.tap(find.text('3건 저장'));
      await tester.pumpAndSettle();

      expect(saved.length, 3);
      expect(saved.map((p) => p.purpose).toList(), ['1번 점심', '2번 점심', '3번 점심']);
      expect(saved[2].usedOn, '2025-10-03');
      expect(find.textContaining('3건의 지출 내역을 저장했습니다.'), findsOneWidget);
      expect(find.textContaining("내역 탭 → '전체' 또는 해당 월에서 확인할 수 있습니다."), findsOneWidget);
    });
  });

  group('일괄 등록 용돈 체크박스', () {
    testWidgets('개인 모드 카드마다 품목 아래 용돈 체크박스가 기본 체크로 보이고 카드별로 해제된다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);

      for (final number in [1, 2, 3]) {
        final checkbox = find.byKey(ValueKey('allowance-checkbox-$number'));
        expect(checkbox, findsOneWidget);
        expect(
          tester.widget<Checkbox>(find.descendant(of: checkbox, matching: find.byType(Checkbox))).value,
          isTrue,
        );
        // 품목 입력칸 바로 아래에 있다.
        expect(
          tester.getTopLeft(checkbox).dy,
          greaterThan(tester.getTopLeft(_fieldIn(number, '품목')).dy),
        );
      }
      expect(find.text('용돈'), findsNWidgets(3));

      await tester.tap(find.byKey(const ValueKey('allowance-checkbox-2')));
      await tester.pump();
      expect(
        tester.widget<Checkbox>(
          find.descendant(of: find.byKey(const ValueKey('allowance-checkbox-2')), matching: find.byType(Checkbox)),
        ).value,
        isFalse,
      );
      expect(
        tester.widget<Checkbox>(
          find.descendant(of: find.byKey(const ValueKey('allowance-checkbox-1')), matching: find.byType(Checkbox)),
        ).value,
        isTrue,
      );
    });

    testWidgets('2번 카드만 체크 해제해 일괄 저장하면 그 지출 ID만 용돈 제외 목록에 저장된다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);
      final saved = <ReceiptSavePayload>[];
      ReceiptSaveService.saveOverride = (payload) async => saved.add(payload);

      await tester.tap(find.byKey(const ValueKey('allowance-checkbox-2')));
      await tester.pump();
      await tester.ensureVisible(find.text('3건 저장'));
      await tester.tap(find.text('3건 저장'));
      await tester.pumpAndSettle();

      expect(saved.length, 3);
      expect(await PersonalBudgetStore.instance.loadNonAllowanceIds(), {'test-expense-id-1'});
    });

    testWidgets('회사 모드 일괄 카드에는 용돈 체크박스가 보이지 않는다', (tester) async {
      await _openEntry(tester, mode: AppMode.company, images: () => _xfiles(2));
      await _tapLoadPhotos(tester);
      expect(find.byKey(const ValueKey('allowance-checkbox-1')), findsNothing);
      expect(find.byKey(const ValueKey('allowance-checkbox-2')), findsNothing);
      expect(find.text('용돈'), findsNothing);
    });

    testWidgets('일괄 저장은 전면 광고를 호출하지 않는다', (tester) async {
      await _openEntry(tester, images: () => _xfiles(3));
      await _tapLoadPhotos(tester);
      ReceiptSaveService.saveOverride = (_) async {};
      var interstitialCalls = 0;
      AdService.showInterstitialOverride = () async {
        interstitialCalls++;
        return true;
      };

      await tester.ensureVisible(find.text('3건 저장'));
      await tester.tap(find.text('3건 저장'));
      await tester.pumpAndSettle();

      expect(interstitialCalls, 0);
      expect(find.text('3건의 지출 내역을 저장했습니다.'), findsOneWidget);
    });
  });
}
