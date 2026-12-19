import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/receipt_batch.dart';
import 'package:receipt_ai/receipt_save.dart';

ReceiptSavePayload _payload({
  required String expenseType,
  String purpose = '',
  String? place,
  String? memo,
  String usedOn = '2026-12-18',
  int amount = 9000,
}) => ReceiptSavePayload(
  userId: 'user-1',
  expenseType: expenseType,
  usedOn: usedOn,
  amount: amount,
  merchantName: '테스트매장',
  category: 'other',
  purpose: purpose,
  place: place,
  memo: memo,
);

void main() {
  group('validateExpenseFields', () {
    test('날짜와 금액이 정상이면 사용 용도·사용 장소가 비어 있어도 통과한다', () {
      expect(validateExpenseFields(usedOn: '2026-12-18', amount: 9000), isNull);
    });

    test('날짜 형식이 잘못되면 안내 문구를 돌려준다', () {
      expect(
        validateExpenseFields(usedOn: '2026-02-30', amount: 9000),
        '사용 날짜를 정확히 입력해 주세요. (예: 2026-12-18)',
      );
    });

    test('금액이 0 이하면 안내 문구를 돌려준다', () {
      expect(validateExpenseFields(usedOn: '2026-12-18', amount: 0), '금액을 확인해 주세요.');
      expect(validateExpenseFields(usedOn: '2026-12-18', amount: -100), '금액을 확인해 주세요.');
    });
  });

  group('ReceiptSaveService.buildExpenseRow', () {
    test('purpose는 NOT NULL 컬럼이라 빈 용도도 빈 문자열로 저장한다', () {
      final row = ReceiptSaveService.buildExpenseRow(_payload(expenseType: 'personal'), 'receipt-1');
      expect(row['purpose'], '');
      expect(row['purpose'], isNotNull);
      expect(row['receipt_id'], 'receipt-1');
      expect(row['is_confirmed'], isTrue);
    });

    test('개인 지출은 사용 장소·비고를 항상 null로 저장한다', () {
      final row = ReceiptSaveService.buildExpenseRow(
        _payload(expenseType: 'personal', place: '현장', memo: '메모'),
        'receipt-1',
      );
      expect(row['place'], isNull);
      expect(row['memo'], isNull);
    });

    test('회사 지출의 빈 사용 장소·비고는 null로 저장한다', () {
      final row = ReceiptSaveService.buildExpenseRow(
        _payload(expenseType: 'company', purpose: '  ', place: '  ', memo: ''),
        'receipt-2',
      );
      expect(row['purpose'], '');
      expect(row['place'], isNull);
      expect(row['memo'], isNull);
    });

    test('회사 지출의 사용 장소·비고는 값이 있으면 그대로 저장한다', () {
      final row = ReceiptSaveService.buildExpenseRow(
        _payload(expenseType: 'company', purpose: '점심', place: ' OO공장 ', memo: ' 현장 대응 '),
        'receipt-3',
      );
      expect(row['purpose'], '점심');
      expect(row['place'], 'OO공장');
      expect(row['memo'], '현장 대응');
    });
  });

  group('BatchReceiptItem.validate', () {
    test('사용 용도·사용 장소가 비어 있어도 날짜와 금액만 맞으면 통과한다', () {
      final item = BatchReceiptItem(
        number: 1,
        file: File('/tmp/receipt-save-test-fake.jpg'),
        defaultDate: '2026-12-18',
      );
      addTearDown(item.dispose);
      item.amount.text = '9,000';
      expect(item.validate(), isNull);
    });

    test('날짜가 잘못되면 사유를 돌려준다', () {
      final item = BatchReceiptItem(
        number: 1,
        file: File('/tmp/receipt-save-test-fake.jpg'),
        defaultDate: '2026-13-40',
      );
      addTearDown(item.dispose);
      item.amount.text = '9,000';
      expect(item.validate(), '사용 날짜를 정확히 입력해 주세요. (예: 2026-12-18)');
    });
  });
}
