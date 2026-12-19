import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/app_strings.dart';
import 'package:receipt_ai/expense_theme.dart';
import 'package:receipt_ai/main.dart';
import 'package:receipt_ai/personal_budget.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 앱과 같은 언어 Scope + Locale + 파스텔 캔디(B안) 테마로 감싼다.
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
        theme: buildPastelCandyTheme(),
        home: home,
      ),
    ),
  );
}

void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(420, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

String? _textOf(WidgetTester tester, Key key) {
  final finder = find.byKey(key);
  expect(finder, findsOneWidget);
  return tester.widget<Text>(finder).data;
}

Future<void> _pumpBudgetPage(
  WidgetTester tester, {
  required Future<int> Function() spentLoader,
  VoidCallback? onChanged,
}) async {
  await tester.pumpWidget(
    _wrap(
      PersonalBudgetPage(spentLoaderOverride: spentLoader, onChanged: onChanged),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _addSingleGroup(WidgetTester tester, {required String name, required String amount}) async {
  await tester.tap(find.byKey(const ValueKey('add-group-button')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('group-name-field')), name);
  await tester.enterText(find.byKey(const ValueKey('group-amount-field')), amount);
  await tester.tap(find.byKey(const ValueKey('group-save-button')));
  await tester.pumpAndSettle();
}

Future<void> _addDetailGroup(WidgetTester tester, {required String name}) async {
  await tester.tap(find.byKey(const ValueKey('add-group-button')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('group-name-field')), name);
  await tester.tap(find.text('세부 항목으로 나누기'));
  await tester.pump();
  expect(find.byKey(const ValueKey('group-amount-field')), findsNothing);
  await tester.tap(find.byKey(const ValueKey('group-save-button')));
  await tester.pumpAndSettle();
}

Future<void> _addSubItem(WidgetTester tester, {required String name, required String amount, String note = ''}) async {
  await tester.tap(find.text('세부 항목 추가').last);
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const ValueKey('item-name-field')), name);
  await tester.enterText(find.byKey(const ValueKey('item-amount-field')), amount);
  if (note.isNotEmpty) {
    await tester.enterText(find.byKey(const ValueKey('item-note-field')), note);
  }
  await tester.tap(find.byKey(const ValueKey('item-save-button')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLanguageController.instance.resetForTest();
  });

  tearDown(() {
    AppLanguageController.instance.resetForTest();
  });

  group('개인/회사 모드 노출 분리', () {
    final budget = PersonalBudget(
      monthlyAllowance: 300000,
      groups: [FixedExpenseGroup(id: 'g1', name: '관리비', amount: 150000)],
    );

    testWidgets('남은 용돈 패널은 개인 모드에서만 보이고 회사 모드에서는 전혀 보이지 않는다', (tester) async {
      _phoneView(tester);
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PersonalBudgetHeroSummary(
              mode: AppMode.company,
              budget: budget,
              spent: 120000,
              onTap: () {},
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('personal-budget-hero')), findsNothing);
      expect(find.text('남은 용돈'), findsNothing);
      expect(find.textContaining('₩'), findsNothing);

      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PersonalBudgetHeroSummary(
              mode: AppMode.personal,
              budget: budget,
              spent: 120000,
              onTap: () {},
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('personal-budget-hero')), findsOneWidget);
      expect(find.text('남은 용돈'), findsOneWidget);
    });

    testWidgets('설정 탭에는 「고정 지출 & 월 용돈」 진입 항목이 없고 진입은 홈 돼지 패널 하나로만 한다', (tester) async {
      // 설정 화면 소스에 예전 진입 타일·항목이 남아 있지 않다.
      final source = File('lib/main.dart').readAsStringSync();
      expect(source, isNot(contains('PersonalBudgetEntryTile')));
      expect(source, isNot(contains("s['budgetEntryTitle']")));
      expect(source, isNot(contains('personal-budget-entry')));
    });
  });

  group('홈 남은 용돈 요약 패널', () {
    testWidgets('월 용돈·이번 달 지출로 남은 용돈과 진행 바를 실시간 계산해 보여 준다', (tester) async {
      _phoneView(tester);
      final budget = PersonalBudget(monthlyAllowance: 300000);
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PersonalBudgetHeroSummary(
              mode: AppMode.personal,
              budget: budget,
              spent: 120000,
              onTap: () {},
            ),
          ),
        ),
      );
      expect(_textOf(tester, const ValueKey('home-remaining-allowance')), '₩180,000');
      final bar = tester.widget<LinearProgressIndicator>(find.byKey(const ValueKey('home-allowance-progress')));
      expect(bar.value, closeTo(0.4, 0.0001));
      expect(find.textContaining('사용률 40%'), findsOneWidget);
      // 월 수입을 비워 두면 여유 금액 줄은 숨김
      expect(find.text('남는 여유 금액'), findsNothing);
      expect(find.byKey(const ValueKey('home-monthly-balance')), findsNothing);

      // 지출 합계가 바뀌면 남은 용돈이 바로 다시 계산된다.
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PersonalBudgetHeroSummary(
              mode: AppMode.personal,
              budget: budget,
              spent: 250000,
              onTap: () {},
            ),
          ),
        ),
      );
      expect(_textOf(tester, const ValueKey('home-remaining-allowance')), '₩50,000');
    });

    testWidgets('지출이 월 용돈을 초과하면 코랄/레드 강조와 초과 금액을 표시한다', (tester) async {
      _phoneView(tester);
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PersonalBudgetHeroSummary(
              mode: AppMode.personal,
              budget: PersonalBudget(monthlyAllowance: 300000),
              spent: 350000,
              onTap: () {},
            ),
          ),
        ),
      );
      expect(find.text('초과 금액 ₩50,000'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(find.byKey(const ValueKey('home-allowance-progress')));
      expect(bar.value, 1.0);
      expect(bar.color, PastelCandy.danger);
      expect(_textOf(tester, const ValueKey('home-remaining-allowance')), '-₩50,000');
    });

    testWidgets('월 수입을 입력해 두면 월 수입 − 고정 지출 총액 − 월 용돈 = 남는 여유 금액을 보여 준다', (tester) async {
      _phoneView(tester);
      final budget = PersonalBudget(
        monthlyAllowance: 300000,
        monthlyIncome: 1000000,
        groups: [FixedExpenseGroup(id: 'g1', name: '관리비', amount: 200000)],
      );
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PersonalBudgetHeroSummary(
              mode: AppMode.personal,
              budget: budget,
              spent: 100000,
              onTap: () {},
            ),
          ),
        ),
      );
      expect(find.text('남는 여유 금액'), findsOneWidget);
      expect(_textOf(tester, const ValueKey('home-monthly-balance')), '₩500,000');
    });

    testWidgets('돼지 아이콘 줄 바로 위에 관리 라벨과 > 아이콘이 한 번만 보인다', (tester) async {
      _phoneView(tester);
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PersonalBudgetHeroSummary(
              mode: AppMode.personal,
              budget: PersonalBudget(monthlyAllowance: 300000),
              spent: 120000,
              onTap: () {},
            ),
          ),
        ),
      );
      final label = find.byKey(const ValueKey('personal-budget-manage-label'));
      expect(label, findsOneWidget);
      expect(tester.widget<Text>(label).data, '고정 지출 · 월 용돈 관리');
      expect(
        tester.getTopLeft(label).dy,
        lessThan(tester.getTopLeft(find.text('남은 용돈')).dy),
      );
      expect(
        tester.getTopLeft(label).dy,
        lessThan(tester.getTopLeft(find.byIcon(Icons.savings_rounded)).dy),
      );
      // 패널 안의 > 아이콘은 상단 라벨 줄 한 곳에만 둔다.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('personal-budget-hero')),
          matching: find.byIcon(Icons.chevron_right),
        ),
        findsOneWidget,
      );
    });

    testWidgets('월 용돈이 설정되지 않은 상태에서도 관리 라벨이 보이고 English·日本語로도 표시된다', (tester) async {
      _phoneView(tester);
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PersonalBudgetHeroSummary(
              mode: AppMode.personal,
              budget: PersonalBudget(),
              spent: 0,
              onTap: () {},
            ),
          ),
          language: AppLanguage.en,
        ),
      );
      expect(find.text('Fixed costs & allowance'), findsOneWidget);
      expect(find.textContaining('allowance'), findsWidgets);

      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PersonalBudgetHeroSummary(
              mode: AppMode.personal,
              budget: PersonalBudget(),
              spent: 0,
              onTap: () {},
            ),
          ),
          language: AppLanguage.ja,
        ),
      );
      expect(find.text('固定費・おこづかい管理'), findsOneWidget);
    });

    testWidgets('패널을 탭하면 고정 지출 & 월 용돈 관리 화면으로 이동한다', (tester) async {
      _phoneView(tester);
      var tapped = 0;
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PersonalBudgetHeroSummary(
              mode: AppMode.personal,
              budget: PersonalBudget(monthlyAllowance: 300000),
              spent: 10000,
              onTap: () => tapped++,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('personal-budget-hero')));
      await tester.pump();
      expect(tapped, 1);
    });
  });

  group('고정 지출 & 월 용돈 관리 화면', () {
    testWidgets('월 용돈을 입력하면 이번 달 지출이 자동 차감되고 초과 시 초과 금액이 보인다', (tester) async {
      _phoneView(tester);
      await _pumpBudgetPage(tester, spentLoader: () async => 120000);

      expect(find.text('고정 지출 & 월 용돈'), findsOneWidget);
      expect(find.textContaining('월 용돈을 설정하면'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('allowance-field')), '300,000');
      await tester.pump();
      expect(_textOf(tester, const ValueKey('remaining-allowance-amount')), '₩180,000');
      final bar = tester.widget<LinearProgressIndicator>(find.byKey(const ValueKey('allowance-progress')));
      expect(bar.value, closeTo(0.4, 0.0001));
      expect(find.byKey(const ValueKey('allowance-over-badge')), findsNothing);

      // 월 수입을 비워 두면 여유 금액 줄은 숨김
      expect(find.byKey(const ValueKey('monthly-balance-amount')), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('income-field')), '1,000,000');
      await tester.pump();
      expect(_textOf(tester, const ValueKey('monthly-balance-amount')), '₩700,000');
      expect(find.text('남는 여유 금액'), findsOneWidget);

      // 월 용돈을 지출보다 작게 바꾸면 초과 금액이 표시된다.
      await tester.enterText(find.byKey(const ValueKey('allowance-field')), '50,000');
      await tester.pump();
      expect(find.byKey(const ValueKey('allowance-over-badge')), findsOneWidget);
      expect(find.text('초과 금액 ₩70,000'), findsOneWidget);
      expect(_textOf(tester, const ValueKey('remaining-allowance-amount')), '-₩70,000');
    });

    testWidgets('단일 금액·세부 항목 고정 지출을 추가·수정·삭제하고 합계를 자동 계산한다', (tester) async {
      _phoneView(tester);
      var persistedChanges = 0;
      await _pumpBudgetPage(
        tester,
        spentLoader: () async => 120000,
        onChanged: () => persistedChanges++,
      );
      expect(find.textContaining('아직 등록된 고정 지출이 없습니다'), findsOneWidget);
      expect(_textOf(tester, const ValueKey('fixed-total-amount')), '₩0');

      await tester.enterText(find.byKey(const ValueKey('allowance-field')), '300,000');
      await tester.pump();

      // 1) 단일 금액 모드 큰 항목
      await _addSingleGroup(tester, name: '관리비', amount: '150,000');
      expect(find.text('관리비'), findsOneWidget);
      expect(_textOf(tester, const ValueKey('fixed-total-amount')), '₩150,000');
      expect(find.text('단일 금액'), findsWidgets);

      // 2) 세부 항목 모드 큰 항목 + 작은 항목 2개 → 큰 항목 합계 = 작은 항목들의 합
      await _addDetailGroup(tester, name: '통신비');
      expect(find.text('통신비'), findsOneWidget);
      expect(find.text('세부 항목 0개'), findsOneWidget);
      expect(_textOf(tester, const ValueKey('fixed-total-amount')), '₩150,000');

      await _addSubItem(tester, name: '휴대폰 요금', amount: '55,000', note: '카드 자동납부');
      expect(find.text('휴대폰 요금'), findsOneWidget);
      expect(find.text('카드 자동납부'), findsOneWidget);
      expect(find.text('세부 항목 1개'), findsOneWidget);

      await _addSubItem(tester, name: '인터넷', amount: '33,000', note: '계좌이체');
      expect(find.text('인터넷'), findsOneWidget);
      expect(find.text('세부 항목 2개'), findsOneWidget);
      // 통신비 합계 88,000 + 관리비 150,000 = 238,000
      expect(_textOf(tester, const ValueKey('fixed-total-amount')), '₩238,000');
      expect(find.text('₩88,000'), findsWidgets);

      // 3) 아코디언 접기/펼치기
      await tester.tap(find.text('통신비'));
      await tester.pumpAndSettle();
      expect(find.text('휴대폰 요금'), findsNothing);
      await tester.tap(find.text('통신비'));
      await tester.pumpAndSettle();
      expect(find.text('휴대폰 요금'), findsOneWidget);

      // 4) 작은 항목 수정 → 큰 항목 합계·전체 합계 자동 재계산
      await tester.tap(find.byIcon(Icons.edit_outlined).last);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(const ValueKey('item-amount-field'))).controller!.text, '33,000');
      await tester.enterText(find.byKey(const ValueKey('item-amount-field')), '40,000');
      await tester.tap(find.byKey(const ValueKey('item-save-button')));
      await tester.pumpAndSettle();
      // 150,000 + 55,000 + 40,000 = 245,000
      expect(_textOf(tester, const ValueKey('fixed-total-amount')), '₩245,000');

      // 5) 작은 항목 삭제 → 큰 항목 합계에서 빠짐
      await tester.tap(find.byIcon(Icons.delete_outline).last);
      await tester.pumpAndSettle();
      expect(find.text("'인터넷' 세부 항목을 삭제할까요?"), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '삭제'));
      await tester.pumpAndSettle();
      expect(find.text('인터넷'), findsNothing);
      // 150,000 + 55,000 = 205,000
      expect(_textOf(tester, const ValueKey('fixed-total-amount')), '₩205,000');

      // 6) 큰 항목 삭제
      await tester.tap(find.byIcon(Icons.delete_outline).first);
      await tester.pumpAndSettle();
      expect(find.text("'관리비' 항목을 삭제할까요?"), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '삭제'));
      await tester.pumpAndSettle();
      expect(find.text('관리비'), findsNothing);
      expect(_textOf(tester, const ValueKey('fixed-total-amount')), '₩55,000');

      // 7) 기기 로컬(shared_preferences JSON)에 실제로 저장됐다.
      expect(persistedChanges, greaterThan(0));
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(personalBudgetPrefsKey) ?? '';
      expect(saved, contains('통신비'));
      expect(saved, contains('휴대폰 요금'));
      expect(saved, contains('300000'));

      // 8) 화면을 다시 열어도 저장된 값이 그대로 복원된다.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(
        _wrap(const PersonalBudgetPage(spentLoaderOverride: _zeroSpent)),
      );
      await tester.pumpAndSettle();
      expect(find.text('통신비'), findsOneWidget);
      expect(find.text('세부 항목 1개'), findsOneWidget);
      // 다시 열면 접힌 상태로 시작하므로 펼치면 저장된 세부 항목이 보인다.
      expect(find.text('휴대폰 요금'), findsNothing);
      await tester.tap(find.text('통신비'));
      await tester.pumpAndSettle();
      expect(find.text('휴대폰 요금'), findsOneWidget);
      expect(_textOf(tester, const ValueKey('fixed-total-amount')), '₩55,000');
      expect(
        tester.widget<TextField>(find.byKey(const ValueKey('allowance-field'))).controller!.text,
        '300,000',
      );
    });

    testWidgets('이름·금액이 비어 있으면 저장하지 않고 안내 문구를 보여 준다', (tester) async {
      _phoneView(tester);
      await _pumpBudgetPage(tester, spentLoader: _zeroSpent);

      await tester.tap(find.byKey(const ValueKey('add-group-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('group-save-button')));
      await tester.pump();
      expect(find.text('항목 이름을 입력해 주세요.'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('group-name-field')), '주유비');
      await tester.tap(find.byKey(const ValueKey('group-save-button')));
      await tester.pump();
      expect(find.text('0보다 큰 금액을 입력해 주세요.'), findsOneWidget);

      // 다이얼로그가 열린 채로 유지된다.
      expect(find.byKey(const ValueKey('group-name-field')), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '취소'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('group-name-field')), findsNothing);
      expect(find.textContaining('아직 등록된 고정 지출이 없습니다'), findsOneWidget);
    });

    testWidgets('English 화면에서도 예산 화면 라벨이 영어로 보인다', (tester) async {
      _phoneView(tester);
      await tester.pumpWidget(
        _wrap(const PersonalBudgetPage(spentLoaderOverride: _zeroSpent), language: AppLanguage.en),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fixed costs & monthly allowance'), findsOneWidget);
      expect(find.text('Monthly allowance'), findsOneWidget);
      expect(find.text('Fixed costs'), findsOneWidget);
      expect(find.text('Add item'), findsOneWidget);
    });
  });

  group('월별 용돈 설정 · 기간 직접 지정', () {
    testWidgets('월별 설정: 달을 옮겨 달마다 용돈을 따로 저장하고 칩으로 이동·기본값 복귀한다', (tester) async {
      _phoneView(tester);
      await _pumpBudgetPage(tester, spentLoader: () async => 120000);
      final now = DateTime.now();
      final thisYm = yearMonthKey(now);
      final nextDate = DateTime(now.year, now.month + 1, 1);
      final nextYm = yearMonthKey(nextDate);
      final prevDate = DateTime(now.year, now.month - 1, 1);
      final prevYm = yearMonthKey(prevDate);

      expect(_textOf(tester, const ValueKey('selected-month-label')), '${now.year}년 ${now.month}월');

      // 기본 월 용돈을 먼저 정하면 아직 개별 설정이 없는 이번 달에 바로 적용된다.
      await tester.enterText(find.byKey(const ValueKey('default-allowance-field')), '250,000');
      await tester.pump();
      expect(_textOf(tester, const ValueKey('remaining-allowance-amount')), '₩130,000');
      expect(find.text('기본 월 용돈 사용 중'), findsOneWidget);

      // 이번 달 개별 설정
      await tester.enterText(find.byKey(const ValueKey('allowance-field')), '300,000');
      await tester.pump();
      expect(_textOf(tester, const ValueKey('remaining-allowance-amount')), '₩180,000');
      expect(find.text('이 달만 따로 설정'), findsOneWidget);
      expect(find.byKey(ValueKey('month-chip-$thisYm')), findsOneWidget);
      expect(find.text('$thisYm · ₩300,000'), findsOneWidget);

      // 다음 달로 이동 → 기본 월 용돈(250,000)이 보이고, 입력하면 그 달만 400,000으로 저장
      await tester.tap(find.byKey(const ValueKey('next-month-button')));
      await tester.pumpAndSettle();
      expect(
        _textOf(tester, const ValueKey('selected-month-label')),
        '${nextDate.year}년 ${nextDate.month}월',
      );
      expect(tester.widget<TextField>(find.byKey(const ValueKey('allowance-field'))).controller!.text, '250,000');
      expect(_textOf(tester, const ValueKey('remaining-allowance-amount')), '₩130,000');
      await tester.enterText(find.byKey(const ValueKey('allowance-field')), '400,000');
      await tester.pump();
      expect(_textOf(tester, const ValueKey('remaining-allowance-amount')), '₩280,000');
      expect(find.text('$nextYm · ₩400,000'), findsOneWidget);

      // 저장 확인
      final prefs = await SharedPreferences.getInstance();
      final saved = PersonalBudget.fromJsonString(prefs.getString(personalBudgetPrefsKey));
      expect(saved.monthlyAllowance, 250000);
      expect(saved.monthlyAllowanceByMonth, {thisYm: 300000, nextYm: 400000});

      // 이전 달로 돌아가면 그 달 설정(300,000)으로 계산되고, 칩을 탭해 다음 달로 바로 이동한다.
      await tester.tap(find.byKey(const ValueKey('prev-month-button')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(const ValueKey('allowance-field'))).controller!.text, '300,000');
      await tester.tap(find.byKey(ValueKey('month-chip-$nextYm')));
      await tester.pumpAndSettle();
      expect(
        _textOf(tester, const ValueKey('selected-month-label')),
        '${nextDate.year}년 ${nextDate.month}월',
      );
      expect(tester.widget<TextField>(find.byKey(const ValueKey('allowance-field'))).controller!.text, '400,000');

      // 기본값으로 복귀 → 개별 설정 삭제, 기본 월 용돈(250,000)으로 돌아감
      await tester.tap(find.byKey(const ValueKey('reset-month-allowance-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('month-chip-$nextYm')), findsNothing);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('allowance-field'))).controller!.text, '250,000');
      expect(_textOf(tester, const ValueKey('remaining-allowance-amount')), '₩130,000');
      final reloaded = await PersonalBudgetStore.instance.load(prefs: prefs);
      expect(reloaded.monthlyAllowanceByMonth.containsKey(nextYm), isFalse);
      expect(reloaded.monthlyAllowanceByMonth[thisYm], 300000);
      expect(reloaded.allowanceForMonth(prevYm), 250000);
    });

    testWidgets('월별 설정이 없는 달은 기본 월 용돈으로 폴백하고, 설정한 달은 그 금액을 쓴다', (tester) async {
      _phoneView(tester);
      final now = DateTime.now();
      final nextDate = DateTime(now.year, now.month + 1, 1);
      final nextYm = yearMonthKey(nextDate);
      final prefs = await SharedPreferences.getInstance();
      await PersonalBudgetStore.instance.save(
        PersonalBudget(
          monthlyAllowance: 300000,
          monthlyAllowanceByMonth: {nextYm: 500000},
        ),
        prefs: prefs,
      );
      await _pumpBudgetPage(tester, spentLoader: () async => 100000);
      // 이번 달은 설정하지 않았으므로 기본 월 용돈 300,000 사용
      expect(_textOf(tester, const ValueKey('remaining-allowance-amount')), '₩200,000');
      await tester.tap(find.byKey(const ValueKey('next-month-button')));
      await tester.pumpAndSettle();
      // 다음 달은 개별 설정 500,000 사용
      expect(_textOf(tester, const ValueKey('remaining-allowance-amount')), '₩400,000');
      expect(find.text('$nextYm · ₩500,000'), findsOneWidget);
    });

    testWidgets('기간 직접 지정: 시작일·종료일을 고르고 이 기간 용돈을 입력하면 범위와 남은 용돈이 실시간 반영된다', (tester) async {
      _phoneView(tester);
      await _pumpBudgetPage(tester, spentLoader: () async => 120000);
      final todayKey = dateOnlyKey(DateTime.now());
      final expectedLabel = formatCustomPeriodLabel(todayKey, todayKey);

      await tester.tap(find.byKey(const ValueKey('allowance-mode-custom')));
      await tester.pumpAndSettle();
      expect(find.text('시작일'), findsOneWidget);
      expect(find.text('종료일'), findsOneWidget);
      expect(find.text('날짜 선택'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('custom-period-incomplete')), findsOneWidget);
      expect(find.byKey(const ValueKey('allowance-field')), findsNothing);

      // 기간 용돈 입력(아직 날짜가 없어 남은 용돈은 계산되지 않음)
      await tester.enterText(find.byKey(const ValueKey('custom-allowance-field')), '500,000');
      await tester.pump();
      expect(find.byKey(const ValueKey('remaining-allowance-amount')), findsNothing);

      // 시작일 선택(DatePicker 열기 → 확인)
      await tester.tap(find.byKey(const ValueKey('custom-start-button')));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      expect(find.text('시작일'), findsWidgets);
      await tester.tap(find.text('확인').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('custom-period-incomplete')), findsOneWidget);

      // 종료일 선택
      await tester.tap(find.byKey(const ValueKey('custom-end-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('확인').last);
      await tester.pumpAndSettle();

      expect(_textOf(tester, const ValueKey('custom-period-range-label')), expectedLabel);
      expect(_textOf(tester, const ValueKey('remaining-allowance-amount')), '₩380,000');
      expect(find.textContaining('기간 용돈 지출'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(find.byKey(const ValueKey('allowance-progress')));
      expect(bar.value, closeTo(0.24, 0.001));

      // 저장 확인
      final prefs = await SharedPreferences.getInstance();
      final saved = PersonalBudget.fromJsonString(prefs.getString(personalBudgetPrefsKey));
      expect(saved.useCustomPeriod, isTrue);
      expect(saved.customStartDate, todayKey);
      expect(saved.customEndDate, todayKey);
      expect(saved.customPeriodAllowance, 500000);

      // 월별 설정으로 되돌리면 기간 설정값은 남아 있고 월별 화면이 다시 보인다.
      await tester.tap(find.byKey(const ValueKey('allowance-mode-monthly')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('allowance-field')), findsOneWidget);
      expect(find.byKey(const ValueKey('custom-allowance-field')), findsNothing);
      final savedAgain = PersonalBudget.fromJsonString(prefs.getString(personalBudgetPrefsKey));
      expect(savedAgain.useCustomPeriod, isFalse);
      expect(savedAgain.customPeriodAllowance, 500000);
    });

    testWidgets('종료일이 시작일보다 이전이면 검증 문구를 보여 주고 남은 용돈을 계산하지 않는다', (tester) async {
      _phoneView(tester);
      final prefs = await SharedPreferences.getInstance();
      await PersonalBudgetStore.instance.save(
        PersonalBudget(
          useCustomPeriod: true,
          customStartDate: '2027-01-24',
          customEndDate: '2026-12-25',
          customPeriodAllowance: 300000,
        ),
        prefs: prefs,
      );
      await _pumpBudgetPage(tester, spentLoader: () async => 100000);
      expect(find.byKey(const ValueKey('custom-period-error')), findsOneWidget);
      expect(find.text('종료일은 시작일 이후여야 합니다.'), findsOneWidget);
      expect(find.byKey(const ValueKey('remaining-allowance-amount')), findsNothing);
    });

    testWidgets('기간 용돈을 비워 두면 시작일이 속한 달의 용돈을 사용한다', (tester) async {
      _phoneView(tester);
      final prefs = await SharedPreferences.getInstance();
      await PersonalBudgetStore.instance.save(
        PersonalBudget(
          monthlyAllowance: 300000,
          monthlyAllowanceByMonth: {'2026-12': 400000},
          useCustomPeriod: true,
          customStartDate: '2026-12-25',
          customEndDate: '2027-01-24',
        ),
        prefs: prefs,
      );
      await _pumpBudgetPage(tester, spentLoader: () async => 120000);
      expect(_textOf(tester, const ValueKey('custom-period-range-label')), '2026.12.25 ~ 2027.01.24');
      expect(_textOf(tester, const ValueKey('summary-period-label')), '2026.12.25 ~ 2027.01.24');
      expect(_textOf(tester, const ValueKey('remaining-allowance-amount')), '₩280,000');

      // 기간 용돈을 입력하면 그 금액 기준으로 바로 바뀐다.
      await tester.enterText(find.byKey(const ValueKey('custom-allowance-field')), '200,000');
      await tester.pump();
      expect(_textOf(tester, const ValueKey('remaining-allowance-amount')), '₩80,000');
      await tester.enterText(find.byKey(const ValueKey('custom-allowance-field')), '50,000');
      await tester.pump();
      expect(find.text('초과 금액 ₩70,000'), findsOneWidget);
      expect(find.byKey(const ValueKey('allowance-over-badge')), findsOneWidget);
    });

    testWidgets('English·日本語 화면에서도 월별/기간 모드 라벨이 번역되어 보인다', (tester) async {
      _phoneView(tester);
      await tester.pumpWidget(
        _wrap(const PersonalBudgetPage(spentLoaderOverride: _zeroSpent), language: AppLanguage.en),
      );
      await tester.pumpAndSettle();
      expect(find.text('Allowance settings'), findsOneWidget);
      expect(find.text('Monthly'), findsOneWidget);
      expect(find.text('Custom period'), findsOneWidget);
      expect(find.text('Default monthly allowance'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('allowance-mode-custom')));
      await tester.pumpAndSettle();
      expect(find.text('Start date'), findsOneWidget);
      expect(find.text('End date'), findsOneWidget);
      expect(find.text('Allowance for this period'), findsOneWidget);
      expect(find.text('Select both a start date and an end date.'), findsOneWidget);

      await tester.pumpWidget(
        _wrap(const PersonalBudgetPage(spentLoaderOverride: _zeroSpent), language: AppLanguage.ja),
      );
      await tester.pumpAndSettle();
      expect(find.text('おこづかい設定'), findsOneWidget);
      expect(find.text('月別設定'), findsOneWidget);
      expect(find.text('期間を指定'), findsOneWidget);
    });
  });

  group('홈 남은 용돈 패널 · 기간/월별 기준', () {
    testWidgets('기간 직접 지정이 켜져 있으면 기간 라벨과 그 기간 기준 남은 용돈을 보여 준다', (tester) async {
      _phoneView(tester);
      final budget = PersonalBudget(
        monthlyAllowance: 300000,
        useCustomPeriod: true,
        customStartDate: '2026-12-25',
        customEndDate: '2027-01-24',
        customPeriodAllowance: 500000,
      );
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PersonalBudgetHeroSummary(
              mode: AppMode.personal,
              budget: budget,
              spent: 120000,
              onTap: () {},
            ),
          ),
        ),
      );
      expect(_textOf(tester, const ValueKey('home-allowance-period')), '2026.12.25 ~ 2027.01.24');
      expect(_textOf(tester, const ValueKey('home-remaining-allowance')), '₩380,000');
      expect(find.textContaining('사용률 24%'), findsOneWidget);
      expect(find.textContaining('기간 용돈 지출'), findsOneWidget);
    });

    testWidgets('월별 모드에서는 선택한 달의 월별 설정값, 없으면 기본 월 용돈을 쓴다', (tester) async {
      _phoneView(tester);
      final budget = PersonalBudget(
        monthlyAllowance: 300000,
        monthlyAllowanceByMonth: {'2027-01': 500000},
      );
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PersonalBudgetHeroSummary(
              mode: AppMode.personal,
              budget: budget,
              spent: 100000,
              yearMonth: '2027-01',
              onTap: () {},
            ),
          ),
        ),
      );
      expect(_textOf(tester, const ValueKey('home-remaining-allowance')), '₩400,000');
      expect(find.byKey(const ValueKey('home-allowance-period')), findsNothing);

      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PersonalBudgetHeroSummary(
              mode: AppMode.personal,
              budget: budget,
              spent: 100000,
              yearMonth: '2027-02',
              onTap: () {},
            ),
          ),
        ),
      );
      expect(_textOf(tester, const ValueKey('home-remaining-allowance')), '₩200,000');
    });

    testWidgets('기간 용돈이 비어 있으면 시작월 설정값으로 남은 용돈을 계산한다', (tester) async {
      _phoneView(tester);
      final budget = PersonalBudget(
        monthlyAllowance: 300000,
        monthlyAllowanceByMonth: {'2026-12': 400000},
        useCustomPeriod: true,
        customStartDate: '2026-12-25',
        customEndDate: '2027-01-24',
      );
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: PersonalBudgetHeroSummary(
              mode: AppMode.personal,
              budget: budget,
              spent: 120000,
              onTap: () {},
            ),
          ),
        ),
      );
      expect(_textOf(tester, const ValueKey('home-allowance-period')), '2026.12.25 ~ 2027.01.24');
      expect(_textOf(tester, const ValueKey('home-remaining-allowance')), '₩280,000');
    });
  });
}

Future<int> _zeroSpent() async => 0;
