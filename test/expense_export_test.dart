import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/expense_export.dart';

void main() {
  test('지출 목록을 엑셀 파일로 만들고 열과 합계를 확인한다', () {
    final bytes = buildExpensesWorkbook([
      {
        'used_on': '2026-01-10',
        'expense_type': 'personal',
        'category': 'meal',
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
        'purpose': '[직접분류] 약국 | 감기약',
        'place': '부산 사상구',
        'memo': '현장 대응',
        'amount': 12000,
      },
    ]);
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
    expect(cell(4, 0), '사용 용도');
    expect(cell(5, 0), '사용 장소');
    expect(cell(6, 0), '비고');
    expect(cell(7, 0), '금액(원)');

    // 첫 번째 데이터
    expect(cell(0, 1), '2026-01-10');
    expect(cell(1, 1), '개인');
    expect(cell(2, 1), '식대');
    expect(cell(3, 1), '김밥천국');
    expect(cell(4, 1), '점심 식사');
    expect(cell(7, 1), '8500');

    // 직접 분류가 있는 두 번째 데이터
    expect(cell(0, 2), '2026-02-10');
    expect(cell(1, 2), '회사');
    expect(cell(2, 2), '약국');
    expect(cell(3, 2), 'OO약국');
    expect(cell(4, 2), '감기약');
    expect(cell(5, 2), '부산 사상구');
    expect(cell(6, 2), '현장 대응');
    expect(cell(7, 2), '12000');

    // 합계 행
    expect(cell(0, 3), '합계');
    expect(cell(4, 3), '총 2건');
    expect(cell(7, 3), '20500');
  });
}
