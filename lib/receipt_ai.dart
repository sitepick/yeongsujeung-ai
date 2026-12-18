/// Gemini 영수증 정밀 판독(Edge Function `analyze-receipt`) 응답을 해석하고
/// 앱의 기존 지출 분류(meal/snack/fuel/parking/other)로 바꾸는 순수 Dart 도우미.
/// Flutter 플러그인에 의존하지 않으므로 단위 테스트(test/receipt_ai_test.dart)로 검증한다.
library;

import 'dart:convert';

/// Edge Function이 돌려주는 정밀 판독 결과.
class ReceiptAiResult {
  const ReceiptAiResult({
    required this.usedOn,
    required this.amount,
    required this.merchantName,
    required this.category,
    required this.customCategory,
    required this.purpose,
  });

  /// YYYY-MM-DD. 판독하지 못했으면 빈 문자열.
  final String usedOn;

  /// 최종 결제 금액(원). 판독하지 못했으면 0.
  final int amount;

  /// 실제 매장/상호명. 판독하지 못했으면 빈 문자열.
  final String merchantName;

  /// 서버 분류 키 6종 중 하나: meal, snack, transport, supplies, entertainment, other.
  final String category;

  /// category가 other일 때의 짧은 한국어 분류명. 아니면 빈 문자열.
  final String customCategory;

  /// 대표 품목/용도 1줄 요약.
  final String purpose;

  bool get hasAnything =>
      usedOn.isNotEmpty ||
      amount > 0 ||
      merchantName.isNotEmpty ||
      purpose.isNotEmpty ||
      category != 'other' ||
      customCategory.isNotEmpty;
}

/// 서버가 사용하는 6개 지출 분류 키.
const List<String> receiptAiCategories = [
  'meal',
  'snack',
  'transport',
  'supplies',
  'entertainment',
  'other',
];

/// 6개 지출 분류 키의 한국어 이름(안내·직접 분류 기본값용).
const Map<String, String> receiptAiCategoryLabels = {
  'meal': '식대',
  'snack': '간식',
  'transport': '교통·차량',
  'supplies': '소모품·비품',
  'entertainment': '접대·오락',
  'other': '기타',
};

/// 앱의 expenses.category 값(meal/snack/fuel/parking/other)과 기타 직접 분류명.
class AiCategoryMapping {
  const AiCategoryMapping({required this.category, required this.directCategory});

  /// 앱 DB·화면이 쓰는 5개 분류 중 하나.
  final String category;

  /// category가 other일 때 '기타 지출 종류 (직접 입력)' 칸에 채울 값.
  final String directCategory;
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
  var custom = _cleanLine(map['custom_category']?.toString(), 20);
  if (category != 'other') custom = '';
  final purpose = _cleanLine(map['purpose']?.toString(), 80);

  final result = ReceiptAiResult(
    usedOn: usedOn,
    amount: amount,
    merchantName: merchant,
    category: category,
    customCategory: custom,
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

/// 서버 분류 키를 6개 키 중 하나로 정리한다.
String normalizeAiCategory(String? raw) {
  final key = (raw ?? '').trim().toLowerCase();
  if (receiptAiCategories.contains(key)) return key;
  if (key.contains('meal') || key.contains('food') || key.contains('식대') || key.contains('식사')) {
    return 'meal';
  }
  if (key.contains('snack') || key.contains('cafe') || key.contains('coffee') || key.contains('간식')) {
    return 'snack';
  }
  if (key.contains('transport') || key.contains('fuel') || key.contains('parking') || key.contains('교통')) {
    return 'transport';
  }
  if (key.contains('suppl') || key.contains('소모품') || key.contains('비품')) {
    return 'supplies';
  }
  if (key.contains('entertain') || key.contains('접대') || key.contains('오락')) {
    return 'entertainment';
  }
  return 'other';
}

/// Gemini의 6개 분류를 앱의 기존 5개 분류(meal/snack/fuel/parking/other)로 옮긴다.
/// 교통은 주유·주차 문구가 있으면 각각 fuel·parking으로, 아니면 기타(직접 분류)로 보낸다.
AiCategoryMapping mapAiCategoryToApp({
  required String aiCategory,
  String customCategory = '',
  String purpose = '',
}) {
  final category = normalizeAiCategory(aiCategory);
  final custom = customCategory.trim();
  final text = '$custom $purpose';

  switch (category) {
    case 'meal':
      return const AiCategoryMapping(category: 'meal', directCategory: '');
    case 'snack':
      return const AiCategoryMapping(category: 'snack', directCategory: '');
    case 'transport':
      if (RegExp(r'주유|주유소|휘발유|경유|등유|LPG|충전소|기름', caseSensitive: false).hasMatch(text)) {
        return const AiCategoryMapping(category: 'fuel', directCategory: '');
      }
      if (RegExp(r'주차|주차장|주차비|정산소').hasMatch(text)) {
        return const AiCategoryMapping(category: 'parking', directCategory: '');
      }
      return AiCategoryMapping(
        category: 'other',
        directCategory: custom.isNotEmpty ? custom : '교통',
      );
    case 'supplies':
      return AiCategoryMapping(
        category: 'other',
        directCategory: custom.isNotEmpty ? custom : '소모품',
      );
    case 'entertainment':
      return AiCategoryMapping(
        category: 'other',
        directCategory: custom.isNotEmpty ? custom : '접대·오락',
      );
    case 'other':
    default:
      return AiCategoryMapping(category: 'other', directCategory: custom);
  }
}
