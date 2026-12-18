import 'dart:typed_data';

import 'package:excel/excel.dart';

import 'expense_format.dart';

/// 지출 목록을 엑셀(.xlsx) 파일 바이트로 만든다.
///
/// 열 순서: 사용일, 지출 구분(개인/회사), 지출 종류, 상호명, 사용 용도, 사용 장소, 비고, 금액(원)
/// 마지막 줄에는 합계 행이 들어간다.
Uint8List buildExpensesWorkbook(List<Map<String, dynamic>> rows) {
  final excel = Excel.createExcel();
  final defaultSheet = excel.getDefaultSheet();
  if (defaultSheet != null && defaultSheet != '지출내역') {
    excel.rename(defaultSheet, '지출내역');
  }
  final sheet = excel['지출내역'];

  sheet.appendRow([
    TextCellValue('사용일'),
    TextCellValue('지출 구분(개인/회사)'),
    TextCellValue('지출 종류'),
    TextCellValue('상호명'),
    TextCellValue('사용 용도'),
    TextCellValue('사용 장소'),
    TextCellValue('비고'),
    TextCellValue('금액(원)'),
  ]);

  var total = 0;
  for (final row in rows) {
    final rawPurpose = row['purpose']?.toString();
    final parsed = parseStoredPurpose(rawPurpose);
    final amount = (row['amount'] as num?)?.toInt() ?? 0;
    total += amount;
    sheet.appendRow([
      TextCellValue(row['used_on']?.toString() ?? ''),
      TextCellValue(expenseTypeLabel(row['expense_type']?.toString())),
      TextCellValue(categoryDisplayLabel(row['category']?.toString(), rawPurpose)),
      TextCellValue(row['merchant_name']?.toString() ?? ''),
      TextCellValue(parsed.purpose),
      TextCellValue(row['place']?.toString() ?? ''),
      TextCellValue(row['memo']?.toString() ?? ''),
      IntCellValue(amount),
    ]);
  }

  sheet.appendRow([
    TextCellValue('합계'),
    TextCellValue(''),
    TextCellValue(''),
    TextCellValue(''),
    TextCellValue('총 ${rows.length}건'),
    TextCellValue(''),
    TextCellValue(''),
    IntCellValue(total),
  ]);

  final bytes = excel.encode();
  if (bytes == null) {
    throw StateError('엑셀 파일을 만들지 못했습니다.');
  }
  return Uint8List.fromList(bytes);
}
