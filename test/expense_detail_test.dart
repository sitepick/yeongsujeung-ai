// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/main.dart';
import 'package:receipt_ai/personal_budget.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _expense({
  String expenseType = 'personal',
  String? category = 'other',
  String? purpose = '[직접분류] 약국 | 감기약',
  String? place,
  String? memo,
  String? receiptId,
}) => {
  'id': '11111111-1111-1111-1111-111111111111',
  'receipt_id': receiptId,
  'expense_type': expenseType,
  'used_on': '2026-12-18',
  'amount': 12000,
  'merchant_name': 'OO약국',
  'category': category,
  'purpose': purpose,
  'place': place,
  'memo': memo,
};

/// 상세 화면을 밀어 열고, 저장 후 돌아온 결과(true/false)를 돌려받도록 감싼다.
Future<bool? Function()> _pushDetail(
  WidgetTester tester, {
  required Map<String, dynamic> expense,
  required AppMode mode,
}) async {
  bool? result;
  var finished = false;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                result = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => ExpenseDetailPage(expense: expense, mode: mode),
                  ),
                );
                finished = true;
              },
              child: const Text('상세 열기'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('상세 열기'));
  await tester.pumpAndSettle();
  return () {
    expect(finished, isTrue, reason: '상세 화면이 저장 후 닫혀야 한다');
    return result;
  };
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    ExpenseDetailPage.updateOverride = null;
  });

  testWidgets('개인 지출 상세 화면에는 사진 없음 안내와 저장된 내용, 수정·삭제 버튼이 보인다', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(home: ExpenseDetailPage(expense: _expense(), mode: AppMode.personal)),
    );

    expect(find.text('지출 상세'), findsOneWidget);
    expect(find.text('연결된 영수증 사진이 없습니다.'), findsOneWidget);
    expect(find.text('12,000'), findsOneWidget);
    expect(find.text('OO약국'), findsOneWidget);
    expect(find.text('감기약'), findsOneWidget);
    // 옛 직접 분류 접두어([직접분류] 약국 | 감기약)는 품목 '감기약'만 남고 분류 UI는 고정 8종 칩이다.
    expect(find.text('약국'), findsNothing);
    expect(find.textContaining('기타 지출 종류 (직접 입력)'), findsNothing);
    expect(find.byType(ChoiceChip), findsNWidgets(8));
    expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('category-chip-other'))).selected, isTrue);
    expect(find.textContaining('사용 장소'), findsNothing);
    expect(find.textContaining('비고'), findsNothing);
    expect(find.text('수정 저장'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '삭제'), findsOneWidget);
  });

  testWidgets('회사 지출 상세 화면에는 사용 장소와 비고 입력이 있다', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: ExpenseDetailPage(
          expense: _expense(
            expenseType: 'company',
            category: 'meal',
            purpose: '현장 점심 식사',
            place: '부산 사상구',
            memo: '현장 대응',
          ),
          mode: AppMode.company,
        ),
      ),
    );

    expect(find.textContaining('사용 장소'), findsOneWidget);
    expect(find.textContaining('비고'), findsOneWidget);
    expect(find.text('부산 사상구'), findsOneWidget);
    expect(find.text('현장 대응'), findsOneWidget);
    expect(find.textContaining('기타 지출 종류 (직접 입력)'), findsNothing);
    expect(find.byType(ChoiceChip), findsNWidgets(8));
    expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('category-chip-food'))).selected, isTrue);
  });

  testWidgets('삭제 버튼은 한국어 확인 대화상자를 열고 취소하면 닫힌다', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(home: ExpenseDetailPage(expense: _expense(), mode: AppMode.personal)),
    );

    await tester.tap(find.widgetWithText(OutlinedButton, '삭제'));
    await tester.pumpAndSettle();
    expect(find.text('이 지출 내역과 영수증을 삭제할까요?'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '취소'));
    await tester.pumpAndSettle();
    expect(find.text('이 지출 내역과 영수증을 삭제할까요?'), findsNothing);
    expect(find.text('지출 상세'), findsOneWidget);
  });

  testWidgets('개인 지출: 사용 용도를 비워도 수정 저장할 수 있고 빈 용도는 빈 문자열, 장소·비고는 null로 보낸다', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final updates = <Map<String, dynamic>>[];
    ExpenseDetailPage.updateOverride = (id, values) async {
      updates.add({'id': id, ...values});
    };

    final result = await _pushDetail(
      tester,
      expense: _expense(category: 'meal', purpose: ''),
      mode: AppMode.personal,
    );

    await tester.tap(find.widgetWithText(FilledButton, '수정 저장'));
    await tester.pumpAndSettle();

    expect(find.textContaining('사용 용도를 입력해 주세요.'), findsNothing);
    expect(updates.length, 1);
    expect(updates.single['id'], '11111111-1111-1111-1111-111111111111');
    expect(updates.single['purpose'], '');
    expect(updates.single['place'], isNull);
    expect(updates.single['memo'], isNull);
    expect(result(), isTrue);
    expect(find.text('지출 상세'), findsNothing);
  });

  testWidgets('회사 지출: 사용 용도·사용 장소를 비워도 수정 저장할 수 있고 빈 값은 빈 문자열·null로 보낸다', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final updates = <Map<String, dynamic>>[];
    ExpenseDetailPage.updateOverride = (id, values) async {
      updates.add({'id': id, ...values});
    };

    final result = await _pushDetail(
      tester,
      expense: _expense(expenseType: 'company', category: 'meal', purpose: '', place: '', memo: ''),
      mode: AppMode.company,
    );

    await tester.tap(find.widgetWithText(FilledButton, '수정 저장'));
    await tester.pumpAndSettle();

    expect(find.textContaining('사용 용도를 입력해 주세요.'), findsNothing);
    expect(find.textContaining('사용 장소를 입력해 주세요.'), findsNothing);
    expect(updates.length, 1);
    expect(updates.single['purpose'], '');
    expect(updates.single['place'], isNull);
    expect(updates.single['memo'], isNull);
    expect(result(), isTrue);
  });

  testWidgets('목록 항목 오른쪽에는 금액과 눌러서 수정·삭제 아이콘·툴팁이 보인다', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ListTile(
            title: Text('점심 식사'),
            trailing: ExpenseTrailing(amount: 12000),
          ),
        ),
      ),
    );

    expect(find.text('₩12,000'), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    expect(find.byTooltip('눌러서 수정·삭제'), findsOneWidget);
  });

  testWidgets('내역 화면 기간 필터에는 이번 달·지난달·전체·직접 선택이 있고 엑셀 버튼은 한 줄 라벨이다', (tester) async {
    // 일반 휴대폰 폭(360dp)에서도 필터 4개와 버튼 라벨이 깨지거나 넘치지 않는지 본다.
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Supabase를 초기화하지 않아 목록 조회는 오류 상태가 되지만, 상단 기간 필터와 버튼은 그대로 그려진다.
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ExpensesPage(mode: AppMode.personal))));
    await tester.pump();

    expect(find.text('이번 달'), findsOneWidget);
    expect(find.text('지난달'), findsOneWidget);
    expect(find.text('전체'), findsOneWidget);
    expect(find.text('직접 선택'), findsOneWidget);
    expect(find.text('엑셀 저장'), findsOneWidget);
    expect(find.textContaining('엑셀(.xlsx)'), findsNothing);
    final excelLabel = tester.widget<Text>(find.text('엑셀 저장'));
    expect(excelLabel.maxLines, 1);

    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  group('개인 모드 전용 용돈 체크박스', () {
    const expenseId = '11111111-1111-1111-1111-111111111111';

    testWidgets('개인 상세 화면의 품목 아래에 용돈 체크박스가 있고 저장된 상태를 복원한다', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 이 지출은 용돈 체크를 해제해 둔 상태다.
      await PersonalBudgetStore.instance.setAllowance(expenseId, false);

      await tester.pumpWidget(
        MaterialApp(home: ExpenseDetailPage(expense: _expense(), mode: AppMode.personal)),
      );
      await tester.pumpAndSettle();

      final checkbox = find.byKey(const ValueKey('allowance-checkbox-detail'));
      expect(checkbox, findsOneWidget);
      expect(find.text('용돈'), findsOneWidget);
      expect(
        tester.getTopLeft(checkbox).dy,
        greaterThan(tester.getTopLeft(find.widgetWithText(TextFormField, '품목')).dy),
      );
      expect(
        tester.widget<Checkbox>(find.descendant(of: checkbox, matching: find.byType(Checkbox))).value,
        isFalse,
      );

      // 체크를 다시 켜고 수정 저장하면 용돈 제외 목록에서 빠진다.
      ExpenseDetailPage.updateOverride = (_, __) async {};
      await tester.tap(checkbox);
      await tester.pump();
      expect(
        tester.widget<Checkbox>(find.descendant(of: checkbox, matching: find.byType(Checkbox))).value,
        isTrue,
      );
      await tester.ensureVisible(find.widgetWithText(FilledButton, '수정 저장'));
      await tester.tap(find.widgetWithText(FilledButton, '수정 저장'));
      await tester.pumpAndSettle();
      expect(await PersonalBudgetStore.instance.loadNonAllowanceIds(), isEmpty);
    });

    testWidgets('체크를 풀고 수정 저장하면 그 지출 ID가 용돈 제외 목록에 저장된다', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ExpenseDetailPage.updateOverride = (_, __) async {};
      final result = await _pushDetail(
        tester,
        expense: _expense(category: 'meal'),
        mode: AppMode.personal,
      );

      final checkbox = find.byKey(const ValueKey('allowance-checkbox-detail'));
      expect(
        tester.widget<Checkbox>(find.descendant(of: checkbox, matching: find.byType(Checkbox))).value,
        isTrue,
      );
      await tester.tap(checkbox);
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '수정 저장'));
      await tester.pumpAndSettle();

      expect(result(), isTrue);
      expect(await PersonalBudgetStore.instance.loadNonAllowanceIds(), {expenseId});
    });

    testWidgets('회사 상세 화면에는 용돈 체크박스가 보이지 않는다', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: ExpenseDetailPage(
            expense: _expense(expenseType: 'company', category: 'meal'),
            mode: AppMode.company,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('allowance-checkbox-detail')), findsNothing);
      expect(find.text('용돈'), findsNothing);
    });
  });
}
