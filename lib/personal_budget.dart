/// 개인 모드 전용 「고정 지출 & 월 용돈」 순수 Dart 모델·직렬화·합계 계산 도우미.
///
/// - DB 스키마/Supabase는 건드리지 않고 기기 로컬(`shared_preferences`)에 JSON으로만 저장한다.
/// - 고정 지출은 큰 항목(그룹) 아래에 세부 항목(작은 항목)을 두는 방식과
///   단일 금액 방식 모두를 지원한다.
/// - 월 용돈은 `monthlyAllowance`(기본 월 용돈, 설정하지 않은 달의 폴백)와
///   `monthlyAllowanceByMonth`(월별 `YYYY-MM` 설정)를 함께 지원한다.
/// - `useCustomPeriod`가 켜져 있으면 `customStartDate ~ customEndDate`(양 끝 포함) 기간의
///   지출을 그 기간 용돈에서 차감한다.
/// - 월 수입(선택)을 입력하면 `월 수입 − 고정 지출 총액 − 기준 용돈 = 남는 여유 금액`을 계산한다.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 기기 로컬 저장 키(JSON 문자열).
const String personalBudgetPrefsKey = 'personal_budget_v1';

final RegExp _yearMonthPattern = RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');
final RegExp _dateOnlyPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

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

/// `YYYY-MM` 형식의 연·월 키가 유효한지 확인한다.
bool isValidYearMonthKey(String? value) {
  final text = (value ?? '').trim();
  return _yearMonthPattern.hasMatch(text);
}

/// `YYYY-MM` 문자열을 그 달 1일([DateTime])로 바꾼다. 형식이 틀리면 null.
DateTime? parseYearMonth(String? yearMonth) {
  final text = (yearMonth ?? '').trim();
  if (!_yearMonthPattern.hasMatch(text)) return null;
  final year = int.parse(text.substring(0, 4));
  final month = int.parse(text.substring(5, 7));
  return DateTime(year, month, 1);
}

/// `YYYY-MM-DD` 문자열을 [DateTime]으로 바꾼다. 형식·달력 날짜가 틀리면 null.
DateTime? parseDateOnly(String? date) {
  final text = (date ?? '').trim();
  if (!_dateOnlyPattern.hasMatch(text)) return null;
  final year = int.parse(text.substring(0, 4));
  final month = int.parse(text.substring(5, 7));
  final day = int.parse(text.substring(8, 10));
  final parsed = DateTime(year, month, day);
  if (parsed.year != year || parsed.month != month || parsed.day != day) return null;
  return parsed;
}

/// [DateTime]을 `YYYY-MM-DD` 키로 만든다.
String dateOnlyKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

/// `used_on` 값에서 `YYYY-MM-DD` 부분만 꺼낸다(타임스탬프가 붙어 있어도 날짜만).
String? normalizeDateOnly(String? value) {
  final text = (value ?? '').trim();
  if (text.length < 10) return null;
  final candidate = text.substring(0, 10);
  return parseDateOnly(candidate) == null ? null : candidate;
}

/// 직접 지정 기간 날짜 검증 오류 종류.
enum CustomPeriodDateError {
  /// 종료일이 시작일보다 이전이다.
  endBeforeStart,
}

/// 직접 지정 기간 표시 라벨.
/// 같은 해면 `12.25 ~ 1.24`, 해가 다르면 `2026.12.25 ~ 2027.01.24` 꼴로 보여 준다.
String formatCustomPeriodLabel(String? startDate, String? endDate) {
  final start = parseDateOnly(startDate);
  final end = parseDateOnly(endDate);
  if (start == null || end == null) return '';
  if (start.year == end.year) {
    return '${start.month}.${start.day} ~ ${end.month}.${end.day}';
  }
  String two(int value) => value.toString().padLeft(2, '0');
  return '${start.year}.${two(start.month)}.${two(start.day)} ~ '
      '${end.year}.${two(end.month)}.${two(end.day)}';
}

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
    Map<String, int>? monthlyAllowanceByMonth,
    this.useCustomPeriod = false,
    this.customStartDate,
    this.customEndDate,
    this.customPeriodAllowance,
    List<FixedExpenseGroup>? groups,
    Set<String>? nonAllowanceExpenseIds,
  }) : monthlyAllowanceByMonth = _sanitizeMonthlyAllowanceMap(monthlyAllowanceByMonth),
       groups = groups ?? [],
       nonAllowanceExpenseIds = nonAllowanceExpenseIds ?? <String>{};

  static Map<String, int> _sanitizeMonthlyAllowanceMap(Map<String, int>? source) {
    final result = <String, int>{};
    source?.forEach((key, value) {
      final normalizedKey = key.trim();
      if (isValidYearMonthKey(normalizedKey) && value > 0) {
        result[normalizedKey] = value;
      }
    });
    return result;
  }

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
    final monthlyAllowanceByMonth = <String, int>{};
    final rawMonthly = json['monthlyAllowanceByMonth'];
    if (rawMonthly is Map) {
      rawMonthly.forEach((key, value) {
        final monthKey = _toText(key);
        final amount = _toAmount(value);
        if (isValidYearMonthKey(monthKey) && amount > 0) {
          monthlyAllowanceByMonth[monthKey] = amount;
        }
      });
    }
    final rawStart = _toText(json['customStartDate']);
    final rawEnd = _toText(json['customEndDate']);
    final rawCustomAllowance = json['customPeriodAllowance'];
    final customAllowance = rawCustomAllowance == null ? 0 : _toAmount(rawCustomAllowance);
    return PersonalBudget(
      monthlyAllowance: _toAmount(json['monthlyAllowance']),
      monthlyIncome: incomeValue > 0 ? incomeValue : null,
      monthlyAllowanceByMonth: monthlyAllowanceByMonth,
      useCustomPeriod: json['useCustomPeriod'] == true,
      customStartDate: parseDateOnly(rawStart) == null ? null : rawStart,
      customEndDate: parseDateOnly(rawEnd) == null ? null : rawEnd,
      customPeriodAllowance: customAllowance > 0 ? customAllowance : null,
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

  /// 기본 월 용돈(원). 따로 설정하지 않은 달에 적용되는 폴백 값. 0이면 아직 설정하지 않은 상태.
  int monthlyAllowance;

  /// 월별 용돈 맵(키: `YYYY-MM`, 값: 원). 0·잘못된 키는 보관하지 않는다.
  final Map<String, int> monthlyAllowanceByMonth;

  /// 직접 지정 기간 사용 여부.
  bool useCustomPeriod;

  /// 직접 지정 시작일(`YYYY-MM-DD`).
  String? customStartDate;

  /// 직접 지정 종료일(`YYYY-MM-DD`).
  String? customEndDate;

  /// 직접 지정 기간 용돈(원). 비어 있으면(null/0) 시작월 설정 또는 기본 월 용돈으로 폴백한다.
  int? customPeriodAllowance;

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

  /// 직접 지정 시작일(유효할 때만).
  DateTime? get customStart => parseDateOnly(customStartDate);

  /// 직접 지정 종료일(유효할 때만).
  DateTime? get customEnd => parseDateOnly(customEndDate);

  /// 시작일·종료일이 모두 유효한 날짜로 채워져 있는지.
  bool get hasCompleteCustomPeriodDates => customStart != null && customEnd != null;

  /// 직접 지정 기간 날짜 검증. 종료일이 시작일보다 이전이면 오류를 돌려준다.
  CustomPeriodDateError? get customPeriodDateError {
    final start = customStart;
    final end = customEnd;
    if (start != null && end != null && end.isBefore(start)) {
      return CustomPeriodDateError.endBeforeStart;
    }
    return null;
  }

  /// 직접 지정 기간이 켜져 있고 날짜가 유효(둘 다 있고 순서 맞음)해 실제로 활성인지.
  bool get hasActiveCustomPeriod =>
      useCustomPeriod && hasCompleteCustomPeriodDates && customPeriodDateError == null;

  /// [yearMonth](`YYYY-MM`)에 적용할 월 용돈.
  /// 그 달의 월별 설정이 있으면 그 값, 없으면 기본 월 용돈.
  int allowanceForMonth(String yearMonth) {
    final value = monthlyAllowanceByMonth[yearMonth];
    if (value != null && value > 0) return value;
    return monthlyAllowance;
  }

  /// 직접 지정 기간에 적용할 기준 용돈.
  /// 기간 용돈을 입력했으면 그 값, 비어 있으면 시작일이 속한 달의 설정값(없으면 기본 월 용돈).
  int get customPeriodBaseAllowance {
    final custom = customPeriodAllowance;
    if (custom != null && custom > 0) return custom;
    final start = customStart;
    if (start != null) return allowanceForMonth(yearMonthKey(start));
    return monthlyAllowance;
  }

  /// 현재 활성 기준 용돈.
  /// 직접 지정 기간이 활성이면 기간 용돈, 월별 모드이면 [yearMonth]의 월 용돈(월별 설정 → 기본).
  int activeAllowanceForMonth(String yearMonth) {
    if (hasActiveCustomPeriod) return customPeriodBaseAllowance;
    return allowanceForMonth(yearMonth);
  }

  /// [yearMonth] 기준 활성 용돈이 설정되어 있는지.
  bool hasAllowanceForMonth(String yearMonth) => activeAllowanceForMonth(yearMonth) > 0;

  /// [yearMonth] 기준 남은 용돈 = 기준 용돈 − 지출 합계.
  int remainingAllowanceFor(int spent, {required String yearMonth}) =>
      activeAllowanceForMonth(yearMonth) - spent;

  /// [yearMonth] 기준 용돈 초과 금액(초과하지 않았으면 0).
  int overspendAmountFor(int spent, {required String yearMonth}) {
    final over = spent - activeAllowanceForMonth(yearMonth);
    return over > 0 ? over : 0;
  }

  /// [yearMonth] 기준 진행 바 사용률(0.0 ~ 1.0).
  /// 기준 용돈을 설정하지 않았으면 지출이 있으면 1.0.
  double allowanceUsageRatioFor(int spent, {required String yearMonth}) {
    final allowance = activeAllowanceForMonth(yearMonth);
    if (allowance <= 0) return spent > 0 ? 1.0 : 0.0;
    final ratio = spent / allowance;
    if (ratio <= 0) return 0.0;
    return ratio >= 1 ? 1.0 : ratio;
  }

  /// 월 수입 − 고정 지출 총액 − [allowance] = 남는 여유 금액.
  /// 월 수입을 비워 두면 null(화면에서 숨김).
  int? balanceFor(int allowance) {
    final income = monthlyIncome;
    if (income == null) return null;
    return income - fixedExpenseTotal - allowance;
  }

  /// [yearMonth]의 활성 기준 용돈을 반영한 남는 여유 금액.
  int? balanceForMonth(String yearMonth) => balanceFor(activeAllowanceForMonth(yearMonth));

  bool get hasAllowance => hasAllowanceForMonth(yearMonthKey(DateTime.now()));

  /// 전체 고정 지출 총액 = 모든 큰 항목 합계의 합.
  int get fixedExpenseTotal => groups.fold<int>(0, (sum, group) => sum + group.total);

  /// 남은 용돈 = 기준 용돈 − 지출 합계(현재 시각 기준 월/활성 기간).
  int remainingAllowance(int spent) =>
      remainingAllowanceFor(spent, yearMonth: yearMonthKey(DateTime.now()));

  /// 용돈 초과 금액(초과하지 않았으면 0).
  int overspendAmount(int spent) =>
      overspendAmountFor(spent, yearMonth: yearMonthKey(DateTime.now()));

  /// 진행 바에 쓸 사용률(0.0 ~ 1.0). 기준 용돈을 설정하지 않았으면 지출이 있으면 1.0.
  double allowanceUsageRatio(int spent) =>
      allowanceUsageRatioFor(spent, yearMonth: yearMonthKey(DateTime.now()));

  /// 월 수입 − 고정 지출 총액 − 기준 용돈 = 남는 여유 금액.
  /// 월 수입을 비워 두면 null(화면에서 숨김).
  int? get monthlyBalance => balanceForMonth(yearMonthKey(DateTime.now()));

  Map<String, dynamic> toJson() {
    final sortedMonthly = Map<String, int>.fromEntries(
      monthlyAllowanceByMonth.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
    return {
      'version': 1,
      'monthlyAllowance': monthlyAllowance,
      'monthlyIncome': monthlyIncome,
      'monthlyAllowanceByMonth': sortedMonthly,
      'useCustomPeriod': useCustomPeriod,
      'customStartDate': customStartDate,
      'customEndDate': customEndDate,
      'customPeriodAllowance': customPeriodAllowance,
      'groups': groups.map((e) => e.toJson()).toList(),
      'nonAllowanceExpenseIds': nonAllowanceExpenseIds.toList()..sort(),
    };
  }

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

/// 지출 행이 개인(personal) 지출인지. 행에 `expense_type`이 없으면 개인으로 간주한다.
bool _isPersonalExpenseRow(Map<String, dynamic> row) {
  final type = row['expense_type']?.toString().trim();
  return type == null || type.isEmpty || type == 'personal';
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
    if (!_isPersonalExpenseRow(row)) continue;
    final usedOn = row['used_on']?.toString() ?? '';
    if (!usedOn.startsWith(yearMonth)) continue;
    final id = row['id']?.toString().trim() ?? '';
    if (id.isNotEmpty && nonAllowanceIds.contains(id)) continue;
    total += _toAmount(row['amount']);
  }
  return total;
}

/// [usedOn] 날짜가 [startDate] ~ [endDate] 범위 안인지(양 끝 포함).
bool isWithinDateRange(String? usedOn, String startDate, String endDate) {
  final used = normalizeDateOnly(usedOn);
  final start = normalizeDateOnly(startDate);
  final end = normalizeDateOnly(endDate);
  if (used == null || start == null || end == null) return false;
  return used.compareTo(start) >= 0 && used.compareTo(end) <= 0;
}

/// 기간 지정 용돈 합계: 개인(personal) 지출 중 '용돈' 체크된 지출이고
/// `used_on`이 [startDate] ~ [endDate](양 끝 포함) 안인 것만 더한다.
/// [nonAllowanceIds]에 있는 지출 ID(용돈 체크 해제)는 제외한다.
int sumAllowanceSpentInRange(
  Iterable<Map<String, dynamic>> rows,
  String startDate,
  String endDate,
  Set<String> nonAllowanceIds,
) {
  var total = 0;
  for (final row in rows) {
    if (!_isPersonalExpenseRow(row)) continue;
    if (!isWithinDateRange(row['used_on']?.toString(), startDate, endDate)) continue;
    final id = row['id']?.toString().trim() ?? '';
    if (id.isNotEmpty && nonAllowanceIds.contains(id)) continue;
    total += _toAmount(row['amount']);
  }
  return total;
}

/// [budget]의 현재 활성 기간에 해당하는 개인·용돈 체크 지출 합계.
/// - 직접 지정 기간이 활성이면 `customStartDate ~ customEndDate`(양 끝 포함) 범위 합계.
/// - 월별 모드이면 [yearMonth]의 합계.
int sumAllowanceSpentForBudget(
  Iterable<Map<String, dynamic>> rows,
  String yearMonth,
  PersonalBudget budget,
) {
  if (budget.hasActiveCustomPeriod) {
    return sumAllowanceSpentInRange(
      rows,
      dateOnlyKey(budget.customStart!),
      dateOnlyKey(budget.customEnd!),
      budget.nonAllowanceExpenseIds,
    );
  }
  return sumMonthlyAllowanceSpent(rows, yearMonth, budget.nonAllowanceExpenseIds);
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
