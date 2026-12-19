// 지출 저장·표시 형식과 엑셀 내보내기에 함께 쓰는 순수 Dart 도우미.
//
// - 지출 종류는 고정 8종(food/snack/transport/living/health/housing/supplies/other)만 쓴다.
// - 품목은 DB의 purpose 컬럼에 저장한다(빈 문자열 허용).
// - 예전 버전에서 '기타'에 직접 입력한 분류명은 purpose 앞에
//   '[직접분류] 분류명 | 품목' 형식으로 남아 있을 수 있으므로 읽을 때만 분리해 낸다.
//   새로 저장할 때는 더 이상 이 접두어를 쓰지 않는다.
library;

import 'app_strings.dart';

const String directCategoryPrefix = '[직접분류] ';
const String _purposeSeparator = ' | ';

/// 앱이 쓰는 고정 8개 지출 종류 키(표시 순서).
const List<String> expenseCategoryKeys = [
  'food',
  'snack',
  'transport',
  'living',
  'health',
  'housing',
  'supplies',
  'other',
];

/// 예전 DB 키(meal/fuel/parking 등)를 포함해 8개 키 중 하나로 정리한다.
String normalizeExpenseCategoryKey(String? raw) {
  return switch ((raw ?? '').trim().toLowerCase()) {
    'food' || 'meal' => 'food',
    'snack' => 'snack',
    'transport' || 'fuel' || 'parking' => 'transport',
    'living' => 'living',
    'health' => 'health',
    'housing' => 'housing',
    'supplies' => 'supplies',
    'other' => 'other',
    _ => 'other',
  };
}

/// 화면에 보여 줄 지출 종류 이름(한국어·English·日本語).
String categoryLabel(String? c, [AppLanguage language = AppLanguage.ko]) {
  final key = normalizeExpenseCategoryKey(c);
  final strings = AppStrings(language);
  if (c == null || c.trim().isEmpty) return strings['category_unknown'];
  return strings['category_$key'];
}

/// 품목을 저장할 문자열로 정리한다. 빈 값은 빈 문자열 `''`(DB NOT NULL).
String buildStoredPurpose(String purpose) => purpose.trim();

class ParsedPurpose {
  const ParsedPurpose({required this.purpose, this.directCategory});

  /// 저장된 품목(옛 직접 분류 접두어를 뺀 값).
  final String purpose;

  /// 옛 버전의 '기타 직접 입력' 분류명. 없으면 null.
  final String? directCategory;
}

/// 저장된 purpose에서 옛 직접 입력 분류명과 원래 품목을 분리한다(하위 호환).
ParsedPurpose parseStoredPurpose(String? raw) {
  final text = raw ?? '';
  if (!text.startsWith(directCategoryPrefix)) {
    return ParsedPurpose(purpose: text);
  }
  final rest = text.substring(directCategoryPrefix.length);
  final idx = rest.indexOf(_purposeSeparator);
  if (idx < 0) {
    final category = rest.trim();
    return ParsedPurpose(purpose: '', directCategory: category.isEmpty ? null : category);
  }
  final category = rest.substring(0, idx).trim();
  final purpose = rest.substring(idx + _purposeSeparator.length).trim();
  return ParsedPurpose(purpose: purpose, directCategory: category.isEmpty ? null : category);
}

/// 화면에 보여 줄 지출 종류 이름.
/// 지출 종류는 항상 `category` 키 기준으로만 표시한다(옛 직접 분류명은 표시하지 않음).
String categoryDisplayLabel(
  String? category,
  String? rawPurpose, [
  AppLanguage language = AppLanguage.ko,
]) {
  return categoryLabel(category, language);
}

/// 여러 품목이 쉼표(`,`)·슬래시(`/`)·줄바꿈 등으로 나뉘어 들어오면
/// 맨 앞 1개만 취하고 뒤에 ` 등`(EN: ` etc.`, JA: ` など`)을 붙인다.
///
/// 예: `신쫄이사과, 티오피라떼` → `신쫄이사과 등`
/// 옛 `[직접분류] 분류명 | 품목` 접두어도 함께 벗겨 낸다.
String formatItemDisplay(String? raw, [AppLanguage language = AppLanguage.ko]) {
  final parsed = parseStoredPurpose(raw);
  final text = parsed.purpose.trim();
  if (text.isEmpty) return '';
  final parts = text
      .split(RegExp(r'[,，/、\n\r]+'))
      .map((part) => part.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '';
  if (parts.length == 1) return parts.first;
  final suffix = AppStrings(language)['itemEtcSuffix'];
  return '${parts.first}$suffix';
}

/// 화면에 보여 줄 품목 문자열. 비어 있으면 '품목 미입력'(EN: No item, JA: 品目なし).
String itemDisplayText(String? raw, [AppLanguage language = AppLanguage.ko]) {
  final formatted = formatItemDisplay(raw, language);
  return formatted.isEmpty ? AppStrings(language)['itemEmpty'] : formatted;
}

/// 지출 구분 코드를 화면 언어 이름으로 바꾼다.
String expenseTypeLabel(String? type, [AppLanguage language = AppLanguage.ko]) =>
    AppStrings(language)[type == 'company' ? 'expenseTypeCompany' : 'expenseTypePersonal'];

/// used_on(YYYY-MM-DD) 문자열이 선택한 연도·월에 해당하는지 확인한다.
/// month가 0이면 그 해 전체를 뜻한다.
bool matchesYearMonth(String? usedOn, int year, int month) {
  final parts = (usedOn ?? '').split('-');
  if (parts.length < 2) return false;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (y == null || m == null || y != year) return false;
  return month == 0 || m == month;
}
