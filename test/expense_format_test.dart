import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/expense_format.dart';

void main() {
  group('직접 분류 저장/파싱', () {
    test('기타 직접 분류가 있으면 purpose 앞에 붙여 저장한다', () {
      expect(buildStoredPurpose('세탁', directCategory: '세탁비'), '[직접분류] 세탁비 | 세탁');
      final parsed = parseStoredPurpose('[직접분류] 세탁비 | 세탁');
      expect(parsed.directCategory, '세탁비');
      expect(parsed.purpose, '세탁');
    });

    test('직접 분류가 없으면 purpose를 그대로 둔다', () {
      expect(buildStoredPurpose('점심 식사', directCategory: '  '), '점심 식사');
      final parsed = parseStoredPurpose('점심 식사');
      expect(parsed.directCategory, isNull);
      expect(parsed.purpose, '점심 식사');
    });

    test('직접 분류가 있으면 지출 종류 표시를 그 이름으로 바꾼다', () {
      const raw = '[직접분류] 약국 | 감기약';
      expect(categoryDisplayLabel('other', raw), '약국');
      expect(purposeDisplayText(raw), '감기약');
      expect(categoryDisplayLabel('meal', '점심'), '식대');
      expect(purposeDisplayText(null), '용도 미입력');
    });

    test('지출 구분을 한글 이름으로 바꾼다', () {
      expect(expenseTypeLabel('company'), '회사');
      expect(expenseTypeLabel('personal'), '개인');
      expect(expenseTypeLabel(null), '개인');
    });
  });

  group('연도·월 필터', () {
    test('연도 전체와 특정 월을 구분한다', () {
      expect(matchesYearMonth('2026-01-10', 2026, 0), isTrue);
      expect(matchesYearMonth('2026-01-10', 2026, 1), isTrue);
      expect(matchesYearMonth('2026-01-10', 2026, 2), isFalse);
      expect(matchesYearMonth('2025-12-31', 2026, 0), isFalse);
      expect(matchesYearMonth(null, 2026, 0), isFalse);
    });
  });
}
