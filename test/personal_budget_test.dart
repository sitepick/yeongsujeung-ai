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
}
