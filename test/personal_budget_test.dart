import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/personal_budget.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('고정 지출 합계', () {
    test('단일 금액 모드 큰 항목은 해당 금액이 합계다', () {
      final group = FixedExpenseGroup(id: 'g1', name: '관리비', amount: 120000);
      expect(group.useItems, isFalse);
      expect(group.total, 120000);
    });

    test('세부 항목이 있으면 큰 항목 합계는 작은 항목들의 합이다', () {
      final group = FixedExpenseGroup(
        id: 'g2',
        name: '통신',
        useItems: true,
        items: [
          FixedExpenseItem(id: 'i1', name: '휴대폰 요금', amount: 55000, note: '카드 자동납부'),
          FixedExpenseItem(id: 'i2', name: '인터넷', amount: 33000, note: '계좌이체'),
        ],
      );
      expect(group.total, 88000);

      // 작은 항목을 추가하면 큰 항목 합계가 자동으로 다시 계산된다.
      group.items.add(FixedExpenseItem(id: 'i3', name: '추가', amount: 12000));
      expect(group.total, 100000);

      // 작은 항목 금액을 수정해도 바로 반영된다.
      group.items[0].amount = 5000;
      expect(group.total, 50000);

      // 작은 항목을 삭제하면 합계에서 빠진다.
      group.items.removeAt(1);
      expect(group.total, 17000);
    });

    test('작은 항목이 있으면 useItems가 false여도 작은 항목들의 합을 쓴다', () {
      final group = FixedExpenseGroup(
        id: 'g3',
        name: '보험',
        amount: 999,
        items: [FixedExpenseItem(id: 'i1', name: 'A', amount: 1000)],
      );
      expect(group.total, 1000);
    });

    test('세부 항목 모드인데 아직 항목이 없으면 0원이다', () {
      final group = FixedExpenseGroup(id: 'g4', name: '기타', useItems: true);
      expect(group.total, 0);
    });

    test('전체 고정 지출 총액은 모든 큰 항목 합계의 합이다', () {
      final budget = PersonalBudget(
        groups: [
          FixedExpenseGroup(id: 'g1', name: '관리비', amount: 120000),
          FixedExpenseGroup(
            id: 'g2',
            name: '통신',
            useItems: true,
            items: [
              FixedExpenseItem(id: 'i1', name: 'A', amount: 55000),
              FixedExpenseItem(id: 'i2', name: 'B', amount: 33000),
            ],
          ),
          FixedExpenseGroup(id: 'g3', name: '주유비', amount: 80000),
        ],
      );
      expect(budget.fixedExpenseTotal, 120000 + 88000 + 80000);
    });
  });

  group('월 용돈 · 남은 용돈 · 초과', () {
    test('남은 용돈 = 월 용돈 − 이번 달 지출 합계', () {
      final budget = PersonalBudget(monthlyAllowance: 300000);
      expect(budget.hasAllowance, isTrue);
      expect(budget.remainingAllowance(120000), 180000);
      expect(budget.allowanceUsageRatio(120000), closeTo(0.4, 0.0001));
      expect(budget.overspendAmount(120000), 0);
    });

    test('지출이 월 용돈을 넘으면 초과 금액을 계산하고 사용률은 100%로 막는다', () {
      final budget = PersonalBudget(monthlyAllowance: 300000);
      expect(budget.remainingAllowance(350000), -50000);
      expect(budget.overspendAmount(350000), 50000);
      expect(budget.allowanceUsageRatio(350000), 1.0);
    });

    test('사용률은 0~100% 범위를 유지한다', () {
      final budget = PersonalBudget(monthlyAllowance: 100000);
      expect(budget.allowanceUsageRatio(0), 0.0);
      expect(budget.allowanceUsageRatio(50000), 0.5);
      expect(budget.allowanceUsageRatio(100000), 1.0);
      expect(budget.allowanceUsageRatio(150000), 1.0);
    });

    test('월 용돈을 설정하지 않으면 hasAllowance가 false다', () {
      final budget = PersonalBudget();
      expect(budget.hasAllowance, isFalse);
      expect(budget.monthlyAllowance, 0);
      expect(budget.remainingAllowance(0), 0);
      expect(budget.allowanceUsageRatio(0), 0.0);
      expect(budget.allowanceUsageRatio(5000), 1.0);
    });
  });

  group('월 수입 대비 남는 여유 금액', () {
    test('월 수입 − 고정 지출 총액 − 월 용돈 = 남는 여유 금액', () {
      final budget = PersonalBudget(
        monthlyAllowance: 300000,
        monthlyIncome: 1000000,
        groups: [FixedExpenseGroup(id: 'g1', name: 'A', amount: 200000)],
      );
      expect(budget.monthlyBalance, 500000);
    });

    test('월 수입을 비워 두면 null(화면에서 숨김)', () {
      final budget = PersonalBudget(
        monthlyAllowance: 300000,
        groups: [FixedExpenseGroup(id: 'g1', name: 'A', amount: 10000)],
      );
      expect(budget.monthlyIncome, isNull);
      expect(budget.monthlyBalance, isNull);
    });

    test('고정 지출과 월 용돈이 수입보다 크면 음수로 계산된다', () {
      final budget = PersonalBudget(monthlyAllowance: 300000, monthlyIncome: 200000);
      expect(budget.monthlyBalance, -100000);
    });
  });

  group('JSON 직렬화', () {
    test('저장 후 그대로 복원된다(단일·세부 항목, 월 수입 포함)', () {
      final original = PersonalBudget(
        monthlyAllowance: 300000,
        monthlyIncome: 2500000,
        groups: [
          FixedExpenseGroup(id: 'g1', name: '관리비', amount: 150000, note: '자동이체'),
          FixedExpenseGroup(
            id: 'g2',
            name: '통신',
            useItems: true,
            items: [
              FixedExpenseItem(id: 'i1', name: '휴대폰 요금', amount: 55000, note: '카드 자동납부'),
              FixedExpenseItem(id: 'i2', name: '인터넷', amount: 33000),
            ],
          ),
        ],
      );

      final restored = PersonalBudget.fromJsonString(original.toJsonString());
      expect(restored.monthlyAllowance, 300000);
      expect(restored.monthlyIncome, 2500000);
      expect(restored.groups.length, 2);
      expect(restored.groups[0].name, '관리비');
      expect(restored.groups[0].note, '자동이체');
      expect(restored.groups[0].useItems, isFalse);
      expect(restored.groups[0].total, 150000);
      expect(restored.groups[1].useItems, isTrue);
      expect(restored.groups[1].items.length, 2);
      expect(restored.groups[1].items.first.name, '휴대폰 요금');
      expect(restored.groups[1].items.first.note, '카드 자동납부');
      expect(restored.groups[1].total, 88000);
      expect(restored.fixedExpenseTotal, 238000);
      expect(restored.monthlyBalance, 2500000 - 238000 - 300000);
    });

    test('빈 값·손상된 JSON은 빈 예산으로 안전하게 돌려준다', () {
      expect(PersonalBudget.fromJsonString(null).groups, isEmpty);
      expect(PersonalBudget.fromJsonString('').monthlyAllowance, 0);
      expect(PersonalBudget.fromJsonString('not-json').monthlyAllowance, 0);
      expect(PersonalBudget.fromJsonString('[]').groups, isEmpty);

      final parsed = PersonalBudget.fromJsonString(
        '{"monthlyAllowance":"300,000","monthlyIncome":"","groups":[{"name":"A","amount":"1,500"}]}',
      );
      expect(parsed.monthlyAllowance, 300000);
      expect(parsed.monthlyIncome, isNull);
      expect(parsed.groups.single.total, 1500);
    });

    test('세부 항목이 저장된 그룹은 useItems가 빠져 있어도 세부 항목 모드로 복원한다', () {
      final parsed = PersonalBudget.fromJsonString(
        '{"groups":[{"id":"g1","name":"통신","items":[{"id":"i1","name":"A","amount":1000}]}]}',
      );
      final group = parsed.groups.single;
      expect(group.useItems, isTrue);
      expect(group.total, 1000);
    });
  });

  group('이번 달 합계·일평균 도우미', () {
    final rows = <Map<String, dynamic>>[
      {'used_on': '2026-12-01', 'amount': 10000},
      {'used_on': '2026-12-19', 'amount': '20000'},
      {'used_on': '2026-11-30', 'amount': 99999},
      {'used_on': '2026-01-05', 'amount': 5000},
    ];

    test('YYYY-MM에 해당하는 지출만 합산한다', () {
      expect(sumMonthlySpent(rows, '2026-12'), 30000);
      expect(sumMonthlySpent(rows, '2026-11'), 99999);
      expect(sumMonthlySpent(rows, '2026-01'), 5000);
      expect(sumMonthlySpent(rows, '2027-01'), 0);
      expect(yearMonthKey(DateTime(2026, 3, 9)), '2026-03');
      expect(yearMonthKey(DateTime(2026, 12, 1)), '2026-12');
    });

    test('일평균은 경과 일수로 나눠 반올림한다', () {
      expect(dailyAverageSpent(30000, 19), 1579);
      expect(dailyAverageSpent(30000, 0), 0);
      expect(dailyAverageSpent(0, 19), 0);
    });
  });

  group('기기 로컬 저장(PersonalBudgetStore)', () {
    test('shared_preferences JSON으로 저장하고 다시 불러온다', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final empty = await PersonalBudgetStore.instance.load(prefs: prefs);
      expect(empty.groups, isEmpty);
      expect(empty.monthlyAllowance, 0);

      final budget = PersonalBudget(
        monthlyAllowance: 300000,
        groups: [FixedExpenseGroup(id: 'g1', name: '관리비', amount: 150000)],
      );
      await PersonalBudgetStore.instance.save(budget, prefs: prefs);
      expect(prefs.getString(personalBudgetPrefsKey), contains('monthlyAllowance'));

      final loaded = await PersonalBudgetStore.instance.load(prefs: prefs);
      expect(loaded.monthlyAllowance, 300000);
      expect(loaded.fixedExpenseTotal, 150000);
    });
  });

  group('용돈 체크(로컬 저장)', () {
    test('목록에 없는 지출은 기본값대로 용돈(true)이다', () {
      final budget = PersonalBudget(monthlyAllowance: 300000);
      expect(budget.isAllowanceExpense('exp-1'), isTrue);
      expect(budget.isAllowanceExpense(null), isTrue);
      expect(budget.isAllowanceExpense(''), isTrue);
      expect(PersonalBudget.fromJsonString('{"monthlyAllowance":1000}').nonAllowanceExpenseIds, isEmpty);
    });

    test('용돈 체크 해제한 ID는 isAllowance가 false이고 JSON으로 복원된다', () {
      final budget = PersonalBudget(
        monthlyAllowance: 300000,
        nonAllowanceExpenseIds: {'exp-2'},
      );
      expect(budget.isAllowanceExpense('exp-1'), isTrue);
      expect(budget.isAllowanceExpense('exp-2'), isFalse);

      final restored = PersonalBudget.fromJsonString(budget.toJsonString());
      expect(restored.nonAllowanceExpenseIds, {'exp-2'});
      expect(restored.isAllowanceExpense('exp-2'), isFalse);
      expect(restored.monthlyAllowance, 300000);
    });

    test('이번 달 용돈 합계는 용돈 체크된 지출만 더하고 ID 없는 옛 데이터는 포함한다', () {
      final rows = <Map<String, dynamic>>[
        {'id': 'exp-1', 'used_on': '2026-12-01', 'amount': 10000},
        {'id': 'exp-2', 'used_on': '2026-12-19', 'amount': 20000},
        {'id': 'exp-3', 'used_on': '2026-12-19', 'amount': 5000},
        {'used_on': '2026-12-20', 'amount': 7000},
        {'id': 'exp-4', 'used_on': '2026-11-30', 'amount': 99999},
      ];
      // exp-2(대리결제 등)만 용돈 체크 해제
      expect(sumMonthlyAllowanceSpent(rows, '2026-12', {'exp-2'}), 10000 + 5000 + 7000);
      // 전체 지출 합계(sumMonthlySpent)는 기존처럼 전체 합산을 유지한다.
      expect(sumMonthlySpent(rows, '2026-12'), 10000 + 20000 + 5000 + 7000);
      expect(sumMonthlyAllowanceSpent(rows, '2026-11', {'exp-2'}), 99999);
      expect(sumMonthlyAllowanceSpent(rows, '2027-01', {'exp-2'}), 0);
    });

    test('setAllowance·removeExpense로 체크 해제 목록을 저장·정리하고 기존 예산은 유지한다', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final budget = PersonalBudget(
        monthlyAllowance: 300000,
        groups: [FixedExpenseGroup(id: 'g1', name: '관리비', amount: 150000)],
      );
      await PersonalBudgetStore.instance.save(budget, prefs: prefs);

      await PersonalBudgetStore.instance.setAllowance('exp-1', false, prefs: prefs);
      await PersonalBudgetStore.instance.setAllowance('exp-2', false, prefs: prefs);
      expect(await PersonalBudgetStore.instance.loadNonAllowanceIds(prefs: prefs), {'exp-1', 'exp-2'});

      // 체크를 다시 켜면 목록에서 빠진다.
      await PersonalBudgetStore.instance.setAllowance('exp-1', true, prefs: prefs);
      expect(await PersonalBudgetStore.instance.loadNonAllowanceIds(prefs: prefs), {'exp-2'});

      // 지출 삭제 시 해당 ID를 정리한다.
      await PersonalBudgetStore.instance.removeExpense('exp-2', prefs: prefs);
      expect(await PersonalBudgetStore.instance.loadNonAllowanceIds(prefs: prefs), isEmpty);

      // 빈 ID는 무시한다.
      await PersonalBudgetStore.instance.setAllowance('  ', false, prefs: prefs);
      expect(await PersonalBudgetStore.instance.loadNonAllowanceIds(prefs: prefs), isEmpty);

      final loaded = await PersonalBudgetStore.instance.load(prefs: prefs);
      expect(loaded.monthlyAllowance, 300000);
      expect(loaded.fixedExpenseTotal, 150000);
    });
  });

  group('월별 용돈 설정(monthlyAllowanceByMonth)', () {
    test('설정한 달은 그 달의 용돈을 쓰고, 설정하지 않은 달은 기본 월 용돈으로 폴백한다', () {
      final budget = PersonalBudget(
        monthlyAllowance: 300000,
        monthlyAllowanceByMonth: {'2026-12': 400000, '2027-01': 500000},
      );
      expect(budget.allowanceForMonth('2026-12'), 400000);
      expect(budget.allowanceForMonth('2027-01'), 500000);
      expect(budget.allowanceForMonth('2027-02'), 300000);
      expect(budget.allowanceForMonth('2026-11'), 300000);
      expect(budget.hasAllowanceForMonth('2026-12'), isTrue);
    });

    test('월별 용돈을 비워 둔 예산도 기본 월 용돈으로 동작한다', () {
      final budget = PersonalBudget(monthlyAllowance: 300000);
      expect(budget.monthlyAllowanceByMonth, isEmpty);
      expect(budget.allowanceForMonth('2026-12'), 300000);
      expect(PersonalBudget().hasAllowanceForMonth('2026-12'), isFalse);
      expect(PersonalBudget(monthlyAllowanceByMonth: {'2026-12': 200000}).hasAllowanceForMonth('2026-12'), isTrue);
      expect(PersonalBudget(monthlyAllowanceByMonth: {'2026-12': 200000}).allowanceForMonth('2027-01'), 0);
    });

    test('선택한 달 기준 남은 용돈·사용률·초과 금액·남는 여유 금액을 계산한다', () {
      final budget = PersonalBudget(
        monthlyAllowance: 300000,
        monthlyAllowanceByMonth: {'2026-12': 400000},
        monthlyIncome: 1000000,
        groups: [FixedExpenseGroup(id: 'g1', name: '관리비', amount: 200000)],
      );
      expect(budget.remainingAllowanceFor(100000, yearMonth: '2026-12'), 300000);
      expect(budget.allowanceUsageRatioFor(200000, yearMonth: '2026-12'), closeTo(0.5, 0.0001));
      expect(budget.overspendAmountFor(450000, yearMonth: '2026-12'), 50000);
      expect(budget.balanceForMonth('2026-12'), 1000000 - 200000 - 400000);
      // 설정하지 않은 달은 기본 월 용돈(300,000)으로 계산한다.
      expect(budget.remainingAllowanceFor(100000, yearMonth: '2027-01'), 200000);
      expect(budget.balanceForMonth('2027-01'), 1000000 - 200000 - 300000);
    });

    test('잘못된 달 키·0원 이하는 저장하지 않는다', () {
      final budget = PersonalBudget(
        monthlyAllowance: 100000,
        monthlyAllowanceByMonth: {
          '2026-13': 50000,
          '2026-00': 50000,
          'bad': 1000,
          '2026-12': 0,
          ' 2026-11 ': 200000,
        },
      );
      expect(budget.monthlyAllowanceByMonth, {'2026-11': 200000});
      final parsed = PersonalBudget.fromJsonString(
        '{"monthlyAllowance":100000,"monthlyAllowanceByMonth":{"2027-01":"450,000","bad":10,"2027-02":0}}',
      );
      expect(parsed.monthlyAllowanceByMonth, {'2027-01': 450000});
    });
  });

  group('기간 직접 지정(custom period)', () {
    final rows = <Map<String, dynamic>>[
      {'id': 'a', 'expense_type': 'personal', 'used_on': '2026-12-24', 'amount': 10000},
      {'id': 'b', 'expense_type': 'personal', 'used_on': '2026-12-25', 'amount': 10000},
      {'id': 'c', 'expense_type': 'personal', 'used_on': '2027-01-10', 'amount': 20000},
      {'id': 'd', 'expense_type': 'personal', 'used_on': '2027-01-24', 'amount': 30000},
      {'id': 'e', 'expense_type': 'personal', 'used_on': '2027-01-25', 'amount': 40000},
      {'id': 'f', 'expense_type': 'personal', 'used_on': '2027-01-10', 'amount': 50000},
      {'id': 'g', 'expense_type': 'company', 'used_on': '2027-01-10', 'amount': 60000},
      {'expense_type': 'personal', 'used_on': '2027-01-02', 'amount': 7000},
    ];

    test('시작일·종료일 경계를 포함하고, 개인·용돈 체크된 지출만 합산한다', () {
      // 경계일 12-25/01-24 포함, 전후 12-24/01-25 제외, 용돈 체크 해제 f 제외, 회사 지출 g 제외.
      expect(
        sumAllowanceSpentInRange(rows, '2026-12-25', '2027-01-24', {'f'}),
        10000 + 20000 + 30000 + 7000,
      );
      // 종료일만 빠지면 양 끝 포함 범위에서 01-24(30,000)가 빠진다.
      expect(
        sumAllowanceSpentInRange(rows, '2026-12-25', '2027-01-23', {'f'}),
        10000 + 20000 + 7000,
      );
      expect(sumAllowanceSpentInRange(rows, '2027-01-10', '2027-01-10', {'f'}), 20000);
      expect(sumAllowanceSpentInRange(rows, '2027-02-01', '2027-02-28', {'f'}), 0);
    });

    test('직접 지정 기간이 활성이면 여러 달에 걸친 기간 합계를 쓰고, 아니면 월 합계를 쓴다', () {
      final custom = PersonalBudget(
        monthlyAllowance: 300000,
        useCustomPeriod: true,
        customStartDate: '2026-12-25',
        customEndDate: '2027-01-24',
        customPeriodAllowance: 500000,
        nonAllowanceExpenseIds: {'f'},
      );
      expect(custom.hasActiveCustomPeriod, isTrue);
      expect(sumAllowanceSpentForBudget(rows, '2026-12', custom), 10000 + 20000 + 30000 + 7000);
      expect(sumAllowanceSpentForBudget(rows, '2027-01', custom), 10000 + 20000 + 30000 + 7000);

      final monthly = PersonalBudget(
        monthlyAllowance: 300000,
        monthlyAllowanceByMonth: {'2026-12': 400000},
        nonAllowanceExpenseIds: {'f'},
      );
      expect(monthly.hasActiveCustomPeriod, isFalse);
      expect(sumAllowanceSpentForBudget(rows, '2026-12', monthly), 10000 + 10000);
      expect(sumAllowanceSpentForBudget(rows, '2027-01', monthly), 20000 + 30000 + 40000 + 7000);
    });

    test('기간 용돈이 비어 있으면 시작월 설정값, 없으면 기본 월 용돈으로 폴백한다', () {
      final byStartMonth = PersonalBudget(
        monthlyAllowance: 300000,
        monthlyAllowanceByMonth: {'2026-12': 400000},
        useCustomPeriod: true,
        customStartDate: '2026-12-25',
        customEndDate: '2027-01-24',
      );
      expect(byStartMonth.customPeriodAllowance, isNull);
      expect(byStartMonth.customPeriodBaseAllowance, 400000);
      expect(byStartMonth.activeAllowanceForMonth('2027-01'), 400000);
      expect(byStartMonth.remainingAllowanceFor(120000, yearMonth: '2027-01'), 280000);

      final byDefault = PersonalBudget(
        monthlyAllowance: 300000,
        useCustomPeriod: true,
        customStartDate: '2027-02-01',
        customEndDate: '2027-02-28',
      );
      expect(byDefault.customPeriodBaseAllowance, 300000);

      final withCustomAmount = PersonalBudget(
        monthlyAllowance: 300000,
        monthlyAllowanceByMonth: {'2026-12': 400000},
        useCustomPeriod: true,
        customStartDate: '2026-12-25',
        customEndDate: '2027-01-24',
        customPeriodAllowance: 150000,
      );
      expect(withCustomAmount.customPeriodBaseAllowance, 150000);
      expect(withCustomAmount.remainingAllowanceFor(200000, yearMonth: '2026-12'), -50000);
      expect(withCustomAmount.overspendAmountFor(200000, yearMonth: '2026-12'), 50000);
      expect(withCustomAmount.allowanceUsageRatioFor(200000, yearMonth: '2026-12'), 1.0);
      expect(withCustomAmount.hasAllowance, isTrue);
    });

    test('날짜 역전은 검증 오류를 돌려주고 활성 기간으로 보지 않는다', () {
      final reversed = PersonalBudget(
        useCustomPeriod: true,
        customStartDate: '2027-01-24',
        customEndDate: '2026-12-25',
        customPeriodAllowance: 300000,
      );
      expect(reversed.customPeriodDateError, CustomPeriodDateError.endBeforeStart);
      expect(reversed.hasActiveCustomPeriod, isFalse);
      expect(reversed.activeAllowanceForMonth('2026-12'), 0);

      final sameDay = PersonalBudget(
        useCustomPeriod: true,
        customStartDate: '2026-12-25',
        customEndDate: '2026-12-25',
      );
      expect(sameDay.customPeriodDateError, isNull);
      expect(sameDay.hasActiveCustomPeriod, isTrue);

      // 형식·달력에 없는 날짜는 무시한다.
      expect(parseDateOnly('2026-02-30'), isNull);
      expect(parseDateOnly('2026-12-25'), DateTime(2026, 12, 25));
      expect(normalizeDateOnly('2026-12-25T10:00:00'), '2026-12-25');
      expect(
        PersonalBudget.fromJsonString('{"customStartDate":"bad","customEndDate":"2026-12-25"}').customStartDate,
        isNull,
      );
    });

    test('기간 표시 라벨은 같은 해면 짧게, 해가 다르면 연도를 포함한다', () {
      expect(formatCustomPeriodLabel('2026-12-25', '2027-01-24'), '2026.12.25 ~ 2027.01.24');
      expect(formatCustomPeriodLabel('2026-03-01', '2026-03-31'), '3.1 ~ 3.31');
      expect(formatCustomPeriodLabel(null, '2026-03-31'), '');
      expect(formatCustomPeriodLabel('2026-03-01', 'bad'), '');
    });
  });

  group('월별·기간 설정 JSON 직렬화·영속화·마이그레이션', () {
    test('월별 용돈 맵과 직접 지정 기간을 JSON으로 저장하고 그대로 복원한다', () {
      final original = PersonalBudget(
        monthlyAllowance: 300000,
        monthlyIncome: 2000000,
        monthlyAllowanceByMonth: {'2027-01': 500000, '2026-12': 400000},
        useCustomPeriod: true,
        customStartDate: '2026-12-25',
        customEndDate: '2027-01-24',
        customPeriodAllowance: 450000,
        groups: [FixedExpenseGroup(id: 'g1', name: '관리비', amount: 150000)],
        nonAllowanceExpenseIds: {'exp-9'},
      );
      final restored = PersonalBudget.fromJsonString(original.toJsonString());
      expect(restored.monthlyAllowance, 300000);
      expect(restored.monthlyAllowanceByMonth, {'2026-12': 400000, '2027-01': 500000});
      expect(restored.useCustomPeriod, isTrue);
      expect(restored.customStartDate, '2026-12-25');
      expect(restored.customEndDate, '2027-01-24');
      expect(restored.customPeriodAllowance, 450000);
      expect(restored.nonAllowanceExpenseIds, {'exp-9'});
      expect(restored.fixedExpenseTotal, 150000);
      expect(restored.customPeriodBaseAllowance, 450000);
      expect(restored.monthlyBalance, 2000000 - 150000 - 450000);
    });

    test('기존 저장 데이터(새 필드 없음)도 손실 없이 호환된다', () {
      const legacyJson =
          '{"version":1,"monthlyAllowance":300000,"monthlyIncome":2000000,'
          '"groups":[{"id":"g1","name":"관리비","amount":150000}],'
          '"nonAllowanceExpenseIds":["exp-2"]}';
      final legacy = PersonalBudget.fromJsonString(legacyJson);
      expect(legacy.monthlyAllowance, 300000);
      expect(legacy.monthlyIncome, 2000000);
      expect(legacy.fixedExpenseTotal, 150000);
      expect(legacy.nonAllowanceExpenseIds, {'exp-2'});
      expect(legacy.monthlyAllowanceByMonth, isEmpty);
      expect(legacy.useCustomPeriod, isFalse);
      expect(legacy.customStartDate, isNull);
      expect(legacy.customEndDate, isNull);
      expect(legacy.customPeriodAllowance, isNull);
      expect(legacy.allowanceForMonth('2026-12'), 300000);
      expect(legacy.monthlyBalance, 2000000 - 150000 - 300000);
      // 다시 저장하면 새 필드가 함께 보존되고 월 용돈도 유지된다.
      final resaved = PersonalBudget.fromJsonString(legacy.toJsonString());
      expect(resaved.monthlyAllowance, 300000);
      expect(resaved.groups.single.total, 150000);
    });

    test('shared_preferences에 월별 용돈 맵과 직접 지정 기간을 저장하고 다시 불러온다', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final budget = PersonalBudget(
        monthlyAllowance: 300000,
        monthlyAllowanceByMonth: {'2026-12': 400000, '2027-01': 500000},
        useCustomPeriod: true,
        customStartDate: '2026-12-25',
        customEndDate: '2027-01-24',
        customPeriodAllowance: 450000,
      );
      await PersonalBudgetStore.instance.save(budget, prefs: prefs);
      final raw = prefs.getString(personalBudgetPrefsKey) ?? '';
      expect(raw, contains('monthlyAllowanceByMonth'));
      expect(raw, contains('2026-12'));
      expect(raw, contains('400000'));
      expect(raw, contains('useCustomPeriod'));

      final loaded = await PersonalBudgetStore.instance.load(prefs: prefs);
      expect(loaded.monthlyAllowanceByMonth, {'2026-12': 400000, '2027-01': 500000});
      expect(loaded.useCustomPeriod, isTrue);
      expect(loaded.customStartDate, '2026-12-25');
      expect(loaded.customEndDate, '2027-01-24');
      expect(loaded.customPeriodAllowance, 450000);
      expect(loaded.hasActiveCustomPeriod, isTrue);
      expect(loaded.allowanceForMonth('2027-01'), 500000);
      expect(loaded.allowanceForMonth('2027-02'), 300000);
    });
  });
}
