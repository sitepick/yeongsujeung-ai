/// 개인 모드 전용 「고정 지출 & 월 용돈」 순수 Dart 모델·직렬화·합계 계산 도우미.
///
/// - DB 스키마/Supabase는 건드리지 않고 기기 로컬(`shared_preferences`)에 JSON으로만 저장한다.
/// - 고정 지출은 큰 항목(그룹) 아래에 세부 항목(작은 항목)을 두는 방식과
///   단일 금액 방식 모두를 지원한다.
/// - 월 용돈에서 이번 달 개인 영수증 지출 합계를 자동 차감해 남은 용돈·초과 금액을 계산하고,
///   월 수입(선택)을 입력하면 `월 수입 − 고정 지출 총액 − 월 용돈 = 남는 여유 금액`을 계산한다.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 기기 로컬 저장 키(JSON 문자열).
const String personalBudgetPrefsKey = 'personal_budget_v1';

int _toInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.isFinite ? value.round() : 0;
  if (value is String) {
    final digits = value.replaceAll(RegExp(r'[^0-9-]'), '');
    return int.tryParse(digits) ?? 0;
  }
  return 0;
}

int _toAmount(dynamic value) {
  final parsed = _toInt(value);
  return parsed < 0 ? 0 : parsed;
}

String _toText(dynamic value) => value == null ? '' : value.toString().trim();

/// 고정 지출의 세부 항목(작은 항목) 하나.
class FixedExpenseItem {
  FixedExpenseItem({
    required this.id,
    required this.name,
    required this.amount,
    this.note = '',
  });

  factory FixedExpenseItem.fromJson(Map<String, dynamic> json) => FixedExpenseItem(
    id: _toText(json['id']),
    name: _toText(json['name']),
    amount: _toAmount(json['amount']),
    note: _toText(json['note']),
  );

  String id;
  String name;
  int amount;

  /// 선택 메모 / 납부수단 (예: 카드 자동납부, 계좌이체).
  String note;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'amount': amount,
    'note': note,
  };
}

/// 고정 지출의 큰 항목(그룹).
///
/// - [useItems]가 false면 [amount]가 이 항목의 합계(단일 금액 모드).
/// - [useItems]가 true이면 [items]의 합이 이 항목의 합계(세부 항목 모드).
class FixedExpenseGroup {
  FixedExpenseGroup({
    required this.id,
    required this.name,
    this.amount = 0,
    this.note = '',
    this.useItems = false,
    List<FixedExpenseItem>? items,
  }) : items = items ?? [];

  factory FixedExpenseGroup.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems
              .whereType<Map>()
              .map((e) => FixedExpenseItem.fromJson(Map<String, dynamic>.from(e)))
              .toList()
        : <FixedExpenseItem>[];
    return FixedExpenseGroup(
      id: _toText(json['id']),
      name: _toText(json['name']),
      amount: _toAmount(json['amount']),
      note: _toText(json['note']),
      // 세부 항목이 하나라도 있으면 세부 항목 모드로 본다(옛/손상 데이터 호환).
      useItems: json['useItems'] == true || items.isNotEmpty,
      items: items,
    );
  }

  String id;
  String name;

  /// 단일 금액 모드의 금액.
  int amount;

  /// 선택 메모 (예: 자동이체).
  String note;

  /// 세부 항목(작은 항목) 모드 여부.
  bool useItems;

  final List<FixedExpenseItem> items;

  /// 세부 항목이 실제로 있는지.
  bool get hasItems => items.isNotEmpty;

  /// 큰 항목 합계.
  /// 작은 항목이 있으면 작은 항목들의 합, 단일 항목이면 해당 단일 금액.
  /// 세부 항목 모드인데 아직 항목이 없으면 0원.
  int get total => (useItems || hasItems)
      ? items.fold<int>(0, (sum, item) => sum + item.amount)
      : amount;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'amount': amount,
    'note': note,
    'useItems': useItems,
    'items': items.map((e) => e.toJson()).toList(),
  };
}

/// 개인 모드 전용 예산 설정 전체.
class PersonalBudget {
  PersonalBudget({
    this.monthlyAllowance = 0,
    this.monthlyIncome,
    List<FixedExpenseGroup>? groups,
    Set<String>? nonAllowanceExpenseIds,
  }) : groups = groups ?? [],
       nonAllowanceExpenseIds = nonAllowanceExpenseIds ?? <String>{};

  factory PersonalBudget.fromJson(Map<String, dynamic> json) {
    final rawGroups = json['groups'];
    final groups = rawGroups is List
        ? rawGroups
              .whereType<Map>()
              .map((e) => FixedExpenseGroup.fromJson(Map<String, dynamic>.from(e)))
              .toList()
        : <FixedExpenseGroup>[];
    final rawIncome = json['monthlyIncome'];
    final incomeValue = rawIncome == null ? 0 : _toAmount(rawIncome);
    final rawNonAllowance = json['nonAllowanceExpenseIds'];
    final nonAllowanceExpenseIds = rawNonAllowance is List
        ? rawNonAllowance.map(_toText).where((id) => id.isNotEmpty).toSet()
        : <String>{};
    return PersonalBudget(
      monthlyAllowance: _toAmount(json['monthlyAllowance']),
      monthlyIncome: incomeValue > 0 ? incomeValue : null,
      groups: groups,
      nonAllowanceExpenseIds: nonAllowanceExpenseIds,
    );
  }

  /// 저장된 JSON 문자열을 읽는다. 비어 있거나 손상됐으면 빈 예산을 돌려준다.
  factory PersonalBudget.fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return PersonalBudget();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return PersonalBudget.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (error) {
      debugPrint('PersonalBudget decode error: $error');
    }
    return PersonalBudget();
  }

  /// 월 용돈(원). 0이면 아직 설정하지 않은 상태.
  int monthlyAllowance;

  /// 월 수입(원). 선택 입력이라 비워 두면 null.
  int? monthlyIncome;

  /// 고정 지출 큰 항목(그룹) 목록.
  final List<FixedExpenseGroup> groups;

  /// 개인 지출 중 '용돈' 체크를 해제한 지출 ID 들.
  /// 목록에 없으면 용돈(기본값 true)으로 본다.
  final Set<String> nonAllowanceExpenseIds;

  /// [expenseId] 지출이 용돈인지. 기본값은 용돈 포함(true)이다.
  bool isAllowanceExpense(String? expenseId) {
    final id = expenseId?.trim() ?? '';
    if (id.isEmpty) return true;
    return !nonAllowanceExpenseIds.contains(id);
  }

  bool get hasAllowance => monthlyAllowance > 0;

  /// 전체 고정 지출 총액 = 모든 큰 항목 합계의 합.
  int get fixedExpenseTotal => groups.fold<int>(0, (sum, group) => sum + group.total);

  /// 남은 용돈 = 월 용돈 − 이번 달 개인 영수증 지출 합계.
  int remainingAllowance(int spent) => monthlyAllowance - spent;

  /// 용돈 초과 금액(초과하지 않았으면 0).
  int overspendAmount(int spent) {
    final over = spent - monthlyAllowance;
    return over > 0 ? over : 0;
  }

  /// 진행 바에 쓸 사용률(0.0 ~ 1.0). 월 용돈을 설정하지 않았으면 지출이 있으면 1.0.
  double allowanceUsageRatio(int spent) {
    if (monthlyAllowance <= 0) return spent > 0 ? 1.0 : 0.0;
    final ratio = spent / monthlyAllowance;
    if (ratio <= 0) return 0.0;
    return ratio >= 1 ? 1.0 : ratio;
  }

  /// 월 수입 − 고정 지출 총액 − 월 용돈 = 남는 여유 금액.
  /// 월 수입을 비워 두면 null(화면에서 숨김).
  int? get monthlyBalance {
    final income = monthlyIncome;
    if (income == null) return null;
    return income - fixedExpenseTotal - monthlyAllowance;
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'monthlyAllowance': monthlyAllowance,
    'monthlyIncome': monthlyIncome,
    'groups': groups.map((e) => e.toJson()).toList(),
    'nonAllowanceExpenseIds': nonAllowanceExpenseIds.toList()..sort(),
  };

  String toJsonString() => jsonEncode(toJson());
}

/// 날짜를 `YYYY-MM` 문자열로 바꾼다.
String yearMonthKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}';

/// 지출 행 목록에서 [yearMonth](`YYYY-MM`)에 해당하는 금액 합계.
int sumMonthlySpent(Iterable<Map<String, dynamic>> rows, String yearMonth) {
  var total = 0;
  for (final row in rows) {
    final usedOn = row['used_on']?.toString() ?? '';
    if (!usedOn.startsWith(yearMonth)) continue;
    total += _toAmount(row['amount']);
  }
  return total;
}

/// 이번 달 일평균 지출(원). [elapsedDays]는 1 이상이어야 한다.
int dailyAverageSpent(int total, int elapsedDays) {
  if (elapsedDays <= 0) return 0;
  return (total / elapsedDays).round();
}

/// [yearMonth](`YYYY-MM`) 개인 지출 중 '용돈'으로 체크된 지출만 합산한다.
/// [nonAllowanceIds]에 있는 지출 ID(용돈 체크 해제)는 제외한다.
/// ID가 없는 옛 데이터는 기본값대로 용돈에 포함한다.
int sumMonthlyAllowanceSpent(
  Iterable<Map<String, dynamic>> rows,
  String yearMonth,
  Set<String> nonAllowanceIds,
) {
  var total = 0;
  for (final row in rows) {
    final usedOn = row['used_on']?.toString() ?? '';
    if (!usedOn.startsWith(yearMonth)) continue;
    final id = row['id']?.toString().trim() ?? '';
    if (id.isNotEmpty && nonAllowanceIds.contains(id)) continue;
    total += _toAmount(row['amount']);
  }
  return total;
}

/// 기기 로컬(`shared_preferences`)에 [PersonalBudget]을 JSON으로 저장·불러오기.
class PersonalBudgetStore {
  PersonalBudgetStore._();

  static final PersonalBudgetStore instance = PersonalBudgetStore._();

  Future<PersonalBudget> load({SharedPreferences? prefs}) async {
    try {
      final store = prefs ?? await SharedPreferences.getInstance();
      return PersonalBudget.fromJsonString(store.getString(personalBudgetPrefsKey));
    } catch (error) {
      debugPrint('PersonalBudget load error: $error');
      return PersonalBudget();
    }
  }

  Future<void> save(PersonalBudget budget, {SharedPreferences? prefs}) async {
    try {
      final store = prefs ?? await SharedPreferences.getInstance();
      await store.setString(personalBudgetPrefsKey, budget.toJsonString());
    } catch (error) {
      debugPrint('PersonalBudget save error: $error');
    }
  }

  /// 저장된 용돈 제외(체크 해제) 지출 ID 집합을 읽는다.
  Future<Set<String>> loadNonAllowanceIds({SharedPreferences? prefs}) async {
    final budget = await load(prefs: prefs);
    return Set<String>.from(budget.nonAllowanceExpenseIds);
  }

  /// [expenseId] 지출의 용돈 체크 상태를 기기에 저장한다.
  /// [isAllowance]가 true면 용돈 제외 목록에서 빼고, false면 목록에 넣는다.
  Future<void> setAllowance(
    String expenseId,
    bool isAllowance, {
    SharedPreferences? prefs,
  }) async {
    final id = expenseId.trim();
    if (id.isEmpty) return;
    try {
      final store = prefs ?? await SharedPreferences.getInstance();
      final budget = PersonalBudget.fromJsonString(store.getString(personalBudgetPrefsKey));
      if (isAllowance) {
        budget.nonAllowanceExpenseIds.remove(id);
      } else {
        budget.nonAllowanceExpenseIds.add(id);
      }
      await store.setString(personalBudgetPrefsKey, budget.toJsonString());
    } catch (error) {
      debugPrint('PersonalBudget allowance save error: $error');
    }
  }

  /// 삭제된 지출 ID를 용돈 제외 목록에서 정리한다.
  Future<void> removeExpense(String expenseId, {SharedPreferences? prefs}) =>
      setAllowance(expenseId, true, prefs: prefs);
}
