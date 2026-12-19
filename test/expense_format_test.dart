import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/app_strings.dart';
import 'package:receipt_ai/expense_format.dart';

void main() {
  group('고정 8종 지출 종류', () {
    test('8개 키와 한국어·English·日本語 라벨이 정확하다', () {
      expect(expenseCategoryKeys, [
        'food',
        'snack',
        'transport',
        'living',
        'health',
        'housing',
        'supplies',
        'other',
      ]);

      const ko = {
        'food': '식비',
        'snack': '간식·카페',
        'transport': '교통',
        'living': '생활용품',
        'health': '건강·의약',
        'housing': '주거·공과금',
        'supplies': '업무·소모품',
        'other': '기타',
      };
      const en = {
        'food': 'Food',
        'snack': 'Snacks & Cafe',
        'transport': 'Transport',
        'living': 'Living',
        'health': 'Health',
        'housing': 'Housing & Utilities',
        'supplies': 'Work Supplies',
        'other': 'Other',
      };
      const ja = {
        'food': '食費',
        'snack': '間食・カフェ',
        'transport': '交通',
        'living': '日用品',
        'health': '健康・医療',
        'housing': '住居・光熱費',
        'supplies': '業務・消耗品',
        'other': 'その他',
      };

      for (final key in expenseCategoryKeys) {
        expect(categoryLabel(key, AppLanguage.ko), ko[key], reason: 'ko $key');
        expect(categoryLabel(key, AppLanguage.en), en[key], reason: 'en $key');
        expect(categoryLabel(key, AppLanguage.ja), ja[key], reason: 'ja $key');
      }
      expect(categoryLabel(null), '미분류');
      expect(categoryLabel(null, AppLanguage.en), 'Uncategorized');
      expect(categoryLabel(null, AppLanguage.ja), '未分類');
    });

    test('옛 키를 새 8개 키로 이관한다(meal→food, fuel/parking→transport)', () {
      expect(normalizeExpenseCategoryKey('meal'), 'food');
      expect(normalizeExpenseCategoryKey('fuel'), 'transport');
      expect(normalizeExpenseCategoryKey('parking'), 'transport');
      expect(normalizeExpenseCategoryKey('food'), 'food');
      expect(normalizeExpenseCategoryKey('living'), 'living');
      expect(normalizeExpenseCategoryKey('알수없음'), 'other');
      expect(categoryLabel('meal'), '식비');
      expect(categoryLabel('fuel'), '교통');
      expect(categoryLabel('parking'), '교통');
    });
  });

  group('옛 직접 분류 저장/파싱 하위 호환', () {
    test('저장된 [직접분류] 접두어를 분류명과 품목으로 나눈다', () {
      final parsed = parseStoredPurpose('[직접분류] 세탁비 | 세탁');
      expect(parsed.directCategory, '세탁비');
      expect(parsed.purpose, '세탁');
    });

    test('새 저장은 접두어 없이 품목만 정리한다', () {
      expect(buildStoredPurpose('  점심 식사  '), '점심 식사');
      expect(buildStoredPurpose('   '), '');
      final parsed = parseStoredPurpose('점심 식사');
      expect(parsed.directCategory, isNull);
      expect(parsed.purpose, '점심 식사');
    });

    test('지출 종류 표시는 옛 직접 분류명이 아니라 고정 8종 라벨을 쓴다', () {
      const raw = '[직접분류] 약국 | 감기약';
      expect(categoryDisplayLabel('other', raw), '기타');
      expect(categoryDisplayLabel('meal', '점심'), '식비');
      expect(itemDisplayText(raw), '감기약');
      expect(itemDisplayText(null), '품목 미입력');
      expect(itemDisplayText(null, AppLanguage.en), 'No item');
      expect(itemDisplayText(null, AppLanguage.ja), '品目なし');
    });

    test('지출 구분을 언어별 이름으로 바꾼다', () {
      expect(expenseTypeLabel('company'), '회사');
      expect(expenseTypeLabel('personal'), '개인');
      expect(expenseTypeLabel(null), '개인');
      expect(expenseTypeLabel('company', AppLanguage.en), 'Company');
      expect(expenseTypeLabel('personal', AppLanguage.ja), '個人');
    });
  });

  group('첫 품목만 + 등 표기 헬퍼', () {
    test('쉼표·슬래시·줄바꿈으로 나뉜 여러 품목은 맨 앞 1개 + 등으로 줄인다', () {
      expect(formatItemDisplay('신쫄이사과, 티오피라떼'), '신쫄이사과 등');
      expect(formatItemDisplay('아메리카노 / 카페라떼'), '아메리카노 등');
      expect(formatItemDisplay('김밥\n라면'), '김밥 등');
      expect(formatItemDisplay('사과, 배, 감'), '사과 등');
      expect(formatItemDisplay('  사과  ,  배  '), '사과 등');
    });

    test('언어별 등 접미어를 쓴다', () {
      expect(formatItemDisplay('apple, pear', AppLanguage.en), 'apple etc.');
      expect(formatItemDisplay('apple, pear', AppLanguage.ja), 'apple など');
    });

    test('품목이 1개면 그대로 두고 두 번 적용해도 같은 결과다', () {
      expect(formatItemDisplay('아메리카노'), '아메리카노');
      expect(formatItemDisplay('신쫄이사과 등'), '신쫄이사과 등');
      expect(formatItemDisplay(''), '');
      expect(formatItemDisplay(null), '');
    });

    test('옛 직접 분류 접두어를 벗긴 뒤 품목을 표시한다', () {
      expect(formatItemDisplay('[직접분류] 약국 | 감기약'), '감기약');
      expect(formatItemDisplay('[직접분류] 약국 | 감기약, 비타민'), '감기약 등');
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
