/// Gemini 영수증 정밀 판독(Edge Function `analyze-receipt`) 응답을 해석하고
/// 앱의 고정 8개 지출 종류(food/snack/transport/living/health/housing/supplies/other)로
/// 정리하는 순수 Dart 도우미.
/// Flutter 플러그인에 의존하지 않으므로 단위 테스트(test/receipt_ai_test.dart)로 검증한다.
library;

import 'dart:convert';

import 'app_strings.dart';

/// Edge Function이 돌려주는 정밀 판독 결과.
class ReceiptAiResult {
  const ReceiptAiResult({
    required this.usedOn,
    required this.amount,
    required this.merchantName,
    required this.category,
    this.customCategory = '',
    required this.purpose,
  });

  /// YYYY-MM-DD. 판독하지 못했으면 빈 문자열.
  final String usedOn;

  /// 최종 결제 금액(원). 판독하지 못했으면 0.
  final int amount;

  /// 실제 매장/상호명. 판독하지 못했으면 빈 문자열.
  final String merchantName;

  /// 지출 종류 8개 키 중 하나:
  /// food, snack, transport, living, health, housing, supplies, other.
  final String category;

  /// 옛 버전 응답과의 하위 호환용 필드. 새 서버는 보내지 않으며 화면에서 쓰지 않는다.
  final String customCategory;

  /// 구매한 대표 품목(1줄 요약, 여러 품목이면 쉼표 등으로 나뉠 수 있음).
  final String purpose;

  bool get hasAnything =>
      usedOn.isNotEmpty ||
      amount > 0 ||
      merchantName.isNotEmpty ||
      purpose.isNotEmpty ||
      category != 'other' ||
      customCategory.isNotEmpty;
}

/// 서버가 사용하는 8개 지출 분류 키.
const List<String> receiptAiCategories = [
  'food',
  'snack',
  'transport',
  'living',
  'health',
  'housing',
  'supplies',
  'other',
];

/// 8개 지출 분류 키의 한국어 이름(기본값).
Map<String, String> get receiptAiCategoryLabels => {
  for (final key in receiptAiCategories) key: AppStrings.korean['category_$key'],
};

/// 8개 지출 분류 키의 언어별 이름.
Map<String, String> receiptAiCategoryLabelsFor(AppLanguage language) => {
  for (final key in receiptAiCategories) key: AppStrings(language)['category_$key'],
};

/// Gemini 분류 결과를 앱 지출 종류 키로 옮긴 결과.
class AiCategoryMapping {
  const AiCategoryMapping({required this.category});

  /// 앱 DB·화면이 쓰는 8개 분류 중 하나.
  final String category;
}

String _stripCodeFence(String text) {
  return text
      .trim()
      .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
      .replaceFirst(RegExp(r'\s*```$'), '')
      .trim();
}

/// 서버 응답(JSON 문자열 또는 Map)을 [ReceiptAiResult]로 해석한다.
/// 에러 응답이거나 읽을 내용이 없으면 null.
ReceiptAiResult? parseReceiptAiResponse(dynamic data) {
  if (data == null) return null;
  dynamic json = data;
  if (json is String) {
    final cleaned = _stripCodeFence(json);
    if (cleaned.isEmpty) return null;
    try {
      json = jsonDecode(cleaned);
    } catch (_) {
      return null;
    }
  }
  if (json is! Map) return null;
  final map = Map<String, dynamic>.from(json);
  if (map['error'] != null && map['used_on'] == null && map['amount'] == null) {
    return null;
  }

  final usedOn = normalizeAiDate(map['used_on']?.toString() ?? '');
  final amount = normalizeAiAmount(map['amount']);
  final merchant = _cleanLine(map['merchant_name']?.toString(), 60);
  final category = normalizeAiCategory(map['category']?.toString());
  final custom = _cleanLine(map['custom_category']?.toString(), 20);
  final purpose = _cleanLine(map['purpose']?.toString(), 120);

  final result = ReceiptAiResult(
    usedOn: usedOn,
    amount: amount,
    merchantName: merchant,
    category: category,
    customCategory: category == 'other' ? custom : '',
    purpose: purpose,
  );
  return result.hasAnything ? result : null;
}

String _cleanLine(String? raw, int maxLength) {
  if (raw == null) return '';
  final text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text.length > maxLength ? text.substring(0, maxLength).trim() : text;
}

/// 날짜 문자열을 YYYY-MM-DD로 정리한다. 2자리 연도는 20xx년으로 해석한다.
/// 달력에 없는 날짜이거나 해석할 수 없으면 빈 문자열.
String normalizeAiDate(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return '';

  int? year;
  int? month;
  int? day;

  final separated = RegExp(r'(\d{2,4})\s*[-./년]\s*(\d{1,2})\s*[-./월]\s*(\d{1,2})').firstMatch(text);
  if (separated != null) {
    year = int.tryParse(separated.group(1)!);
    month = int.tryParse(separated.group(2)!);
    day = int.tryParse(separated.group(3)!);
  } else {
    final compact = RegExp(r'(?:^|\D)(\d{8}|\d{6})(?:\D|$)').firstMatch(text);
    if (compact != null) {
      final digits = compact.group(1)!;
      if (digits.length == 8) {
        year = int.tryParse(digits.substring(0, 4));
        month = int.tryParse(digits.substring(4, 6));
        day = int.tryParse(digits.substring(6, 8));
      } else {
        year = int.tryParse(digits.substring(0, 2));
        month = int.tryParse(digits.substring(2, 4));
        day = int.tryParse(digits.substring(4, 6));
      }
    }
  }
  if (year == null || month == null || day == null) return '';
  if (year < 100) year += 2000;
  if (year < 2000 || year > 2100 || month < 1 || month > 12 || day < 1 || day > 31) {
    return '';
  }
  final check = DateTime(year, month, day);
  if (check.year != year || check.month != month || check.day != day) return '';
  final mm = month.toString().padLeft(2, '0');
  final dd = day.toString().padLeft(2, '0');
  return '$year-$mm-$dd';
}

/// 금액(숫자·쉼표 포함 문자열)을 0 이상의 정수 원 단위로 정리한다.
int normalizeAiAmount(dynamic value) {
  if (value is num) {
    if (!value.isFinite || value <= 0) return 0;
    return value.round();
  }
  if (value is String) {
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return 0;
    final parsed = int.tryParse(digits);
    return parsed != null && parsed > 0 ? parsed : 0;
  }
  return 0;
}

/// 서버 분류 키(또는 동의어·옛 키)를 8개 키 중 하나로 정리한다.
/// 옛 키 meal→food, fuel/parking→transport 로 이관한다.
String normalizeAiCategory(String? raw) {
  final key = (raw ?? '').trim().toLowerCase();
  if (receiptAiCategories.contains(key)) return key;
  if (key.contains('meal') ||
      key.contains('food') ||
      key.contains('식대') ||
      key.contains('식사') ||
      key.contains('식비')) {
    return 'food';
  }
  if (key.contains('snack') ||
      key.contains('cafe') ||
      key.contains('coffee') ||
      key.contains('간식') ||
      key.contains('카페')) {
    return 'snack';
  }
  if (key.contains('transport') ||
      key.contains('fuel') ||
      key.contains('parking') ||
      key.contains('교통') ||
      key.contains('주유') ||
      key.contains('주차')) {
    return 'transport';
  }
  if (key.contains('living') || key.contains('생활용품') || key.contains('생필품')) {
    return 'living';
  }
  if (key.contains('health') ||
      key.contains('의약') ||
      key.contains('약국') ||
      key.contains('건강')) {
    return 'health';
  }
  if (key.contains('hous') ||
      key.contains('utilit') ||
      key.contains('주거') ||
      key.contains('공과금') ||
      key.contains('관리비')) {
    return 'housing';
  }
  if (key.contains('suppl') ||
      key.contains('소모품') ||
      key.contains('비품') ||
      key.contains('업무')) {
    return 'supplies';
  }
  return 'other';
}

/// Gemini의 분류를 앱의 고정 8개 분류로 옮긴다(1:1 매핑).
AiCategoryMapping mapAiCategoryToApp({
  required String aiCategory,
  String customCategory = '',
  String purpose = '',
}) {
  return AiCategoryMapping(category: normalizeAiCategory(aiCategory));
}
