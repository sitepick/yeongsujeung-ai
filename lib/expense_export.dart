import 'dart:typed_data';

import 'package:excel/excel.dart';

import 'app_strings.dart';
import 'expense_format.dart';

/// 지출 목록을 엑셀(.xlsx) 파일 바이트로 만든다.
///
/// 열 순서: 사용일, 지출 구분(개인/회사), 지출 종류, 상호명, 품목, 사용 장소, 비고, 금액(원)
/// 마지막 줄에는 합계 행이 들어간다.
/// 시트명·헤더·합계 문구는 [language]에 맞춰 한국어·English·日本語로 만들어진다.
/// 품목 열은 참고용이며, 합계·집계는 지출 종류(`category`) 기준으로만 한다.
Uint8List buildExpensesWorkbook(
  List<Map<String, dynamic>> rows, {
  AppLanguage language = AppLanguage.ko,
}) {
  final s = AppStrings(language);
  final excel = Excel.createExcel();
  final sheetName = s['exportSheetName'];
  final defaultSheet = excel.getDefaultSheet();
  if (defaultSheet != null && defaultSheet != sheetName) {
    excel.rename(defaultSheet, sheetName);
  }
  final sheet = excel[sheetName];

  sheet.appendRow([
    TextCellValue(s['exportHeaderDate']),
    TextCellValue(s['exportHeaderType']),
    TextCellValue(s['exportHeaderCategory']),
    TextCellValue(s['exportHeaderMerchant']),
    TextCellValue(s['exportHeaderItem']),
    TextCellValue(s['exportHeaderPlace']),
    TextCellValue(s['exportHeaderMemo']),
    TextCellValue(s['exportHeaderAmount']),
  ]);

  var total = 0;
  for (final row in rows) {
    final rawPurpose = row['purpose']?.toString();
    final amount = (row['amount'] as num?)?.toInt() ?? 0;
    total += amount;
    sheet.appendRow([
      TextCellValue(row['used_on']?.toString() ?? ''),
      TextCellValue(expenseTypeLabel(row['expense_type']?.toString(), language)),
      TextCellValue(categoryDisplayLabel(row['category']?.toString(), rawPurpose, language)),
      TextCellValue(row['merchant_name']?.toString() ?? ''),
      TextCellValue(formatItemDisplay(rawPurpose, language)),
      TextCellValue(row['place']?.toString() ?? ''),
      TextCellValue(row['memo']?.toString() ?? ''),
      IntCellValue(amount),
    ]);
  }

  sheet.appendRow([
    TextCellValue(s['exportTotal']),
    TextCellValue(''),
    TextCellValue(''),
    TextCellValue(''),
    TextCellValue(s.tr('exportTotalCount', {'n': rows.length})),
    TextCellValue(''),
    TextCellValue(''),
    IntCellValue(total),
  ]);

  final bytes = excel.encode();
  if (bytes == null) {
    throw StateError(s['exportBuildFailed']);
  }
  return Uint8List.fromList(bytes);
}
