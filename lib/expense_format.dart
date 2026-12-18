// 지출 저장·표시 형식과 엑셀 내보내기에 함께 쓰는 순수 Dart 도우미.
//
// DB의 expenses.category 체크 제약(meal/snack/fuel/parking/other)은 그대로 두고,
// '기타'에 직접 입력한 분류명은 purpose 앞에 '[직접분류] 분류명 | 용도' 형식으로 저장한다.

const String directCategoryPrefix = '[직접분류] ';
const String _purposeSeparator = ' | ';

String categoryLabel(String? c) => switch (c) {
  'meal' => '식대',
  'snack' => '간식',
  'fuel' => '차량 유지비 · 주유',
  'parking' => '차량 유지비 · 주차',
  'other' => '기타',
  _ => '미분류',
};

/// '기타'에 직접 입력한 분류명을 사용 용도 앞에 붙여 저장할 문자열을 만든다.
String buildStoredPurpose(String purpose, {String directCategory = ''}) {
  final cleanPurpose = purpose.trim();
  final cleanCategory = directCategory.trim();
  if (cleanCategory.isEmpty) return cleanPurpose;
  return '$directCategoryPrefix$cleanCategory$_purposeSeparator$cleanPurpose';
}

class ParsedPurpose {
  const ParsedPurpose({required this.purpose, this.directCategory});
  final String purpose;
  final String? directCategory;
}

/// 저장된 purpose에서 직접 입력 분류명과 원래 사용 용도를 분리한다.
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

/// 화면에 보여 줄 지출 종류 이름. 직접 입력 분류가 있으면 그 이름을 우선한다.
String categoryDisplayLabel(String? category, String? rawPurpose) {
  final direct = parseStoredPurpose(rawPurpose).directCategory;
  if (direct != null && direct.isNotEmpty) return direct;
  return categoryLabel(category);
}

/// 화면에 보여 줄 사용 용도(직접 분류 접두어 제거).
String purposeDisplayText(String? rawPurpose) {
  final parsed = parseStoredPurpose(rawPurpose);
  return parsed.purpose.isEmpty ? '용도 미입력' : parsed.purpose;
}

/// 지출 구분 코드를 한글 이름으로 바꾼다.
String expenseTypeLabel(String? type) => type == 'company' ? '회사' : '개인';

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
