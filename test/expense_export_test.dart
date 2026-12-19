import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/app_strings.dart';
import 'package:receipt_ai/expense_export.dart';

void main() {
  final rows = [
    {
      'used_on': '2026-01-10',
      'expense_type': 'personal',
      'category': 'food',
      'merchant_name': '김밥천국',
      'purpose': '점심 식사',
      'place': null,
      'memo': null,
      'amount': 8500,
    },
    {
      'used_on': '2026-02-10',
      'expense_type': 'company',
      'category': 'other',
      'merchant_name': 'OO약국',
      'purpose': '[직접분류] 약국 | 감기약, 비타민',
      'place': '부산 사상구',
      'memo': '현장 대응',
      'amount': 12000,
    },
  ];

  test('한국어 엑셀: 품목 헤더와 첫 품목 등 표기, 지출 종류 기준 분류를 쓴다', () {
    final bytes = buildExpensesWorkbook(rows);
    expect(bytes.isNotEmpty, isTrue);

    final excel = Excel.decodeBytes(bytes);
    final sheet = excel['지출내역'];
    String cell(int column, int row) =>
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: column, rowIndex: row)).value.toString();

    expect(sheet.maxRows, 4);

    // 헤더
    expect(cell(0, 0), '사용일');
    expect(cell(1, 0), '지출 구분(개인/회사)');
    expect(cell(2, 0), '지출 종류');
    expect(cell(3, 0), '상호명');
    expect(cell(4, 0), '품목');
    expect(cell(5, 0), '사용 장소');
    expect(cell(6, 0), '비고');
    expect(cell(7, 0), '금액(원)');

    // 첫 번째 데이터
    expect(cell(0, 1), '2026-01-10');
    expect(cell(1, 1), '개인');
    expect(cell(2, 1), '식비');
    expect(cell(3, 1), '김밥천국');
    expect(cell(4, 1), '점심 식사');
    expect(cell(7, 1), '8500');

    // 옛 직접 분류가 남은 두 번째 데이터: 종류는 고정 8종 '기타', 품목은 '감기약 등'
    expect(cell(0, 2), '2026-02-10');
    expect(cell(1, 2), '회사');
    expect(cell(2, 2), '기타');
    expect(cell(3, 2), 'OO약국');
    expect(cell(4, 2), '감기약 등');
    expect(cell(5, 2), '부산 사상구');
    expect(cell(6, 2), '현장 대응');
    expect(cell(7, 2), '12000');

    // 합계 행
    expect(cell(0, 3), '합계');
    expect(cell(4, 3), '총 2건');
    expect(cell(7, 3), '20500');
  });

  test('English 엑셀: 시트명·헤더·값이 English로 만들어진다', () {
    final bytes = buildExpensesWorkbook(rows, language: AppLanguage.en);
    final excel = Excel.decodeBytes(bytes);
    final sheet = excel['Expense History'];
    String cell(int column, int row) =>
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: column, rowIndex: row)).value.toString();

    expect(cell(0, 0), 'Date');
    expect(cell(1, 0), 'Type (Personal/Company)');
    expect(cell(2, 0), 'Category');
    expect(cell(4, 0), 'Item');
    expect(cell(1, 1), 'Personal');
    expect(cell(2, 1), 'Food');
    expect(cell(2, 2), 'Other');
    expect(cell(4, 2), '감기약 etc.');
    expect(cell(0, 3), 'Total');
    expect(cell(4, 3), '2 items total');
  });

  test('日本語 엑셀: 시트명·헤더·값이 日本語で作られる', () {
    final bytes = buildExpensesWorkbook(rows, language: AppLanguage.ja);
    final excel = Excel.decodeBytes(bytes);
    final sheet = excel['支出履歴'];
    String cell(int column, int row) =>
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: column, rowIndex: row)).value.toString();

    expect(cell(0, 0), '使用日');
    expect(cell(2, 0), '支出種類');
    expect(cell(4, 0), '品目');
    expect(cell(1, 1), '個人');
    expect(cell(2, 1), '食費');
    expect(cell(2, 2), 'その他');
    expect(cell(4, 2), '감기약 など');
    expect(cell(0, 3), '合計');
    expect(cell(4, 3), '全2件');
  });
}
