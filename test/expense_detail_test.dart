// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/main.dart';

Map<String, dynamic> _expense({
  String expenseType = 'personal',
  String? category = 'other',
  String? purpose = '[직접분류] 약국 | 감기약',
  String? place,
  String? memo,
  String? receiptId,
}) => {
  'id': '11111111-1111-1111-1111-111111111111',
  'receipt_id': receiptId,
  'expense_type': expenseType,
  'used_on': '2026-12-18',
  'amount': 12000,
  'merchant_name': 'OO약국',
  'category': category,
  'purpose': purpose,
  'place': place,
  'memo': memo,
};

void main() {
  testWidgets('개인 지출 상세 화면에는 사진 없음 안내와 저장된 내용, 수정·삭제 버튼이 보인다', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(home: ExpenseDetailPage(expense: _expense(), mode: AppMode.personal)),
    );

    expect(find.text('지출 상세'), findsOneWidget);
    expect(find.text('연결된 영수증 사진이 없습니다.'), findsOneWidget);
    expect(find.text('12,000'), findsOneWidget);
    expect(find.text('OO약국'), findsOneWidget);
    expect(find.text('약국'), findsOneWidget);
    expect(find.text('감기약'), findsOneWidget);
    expect(find.textContaining('기타 지출 종류 (직접 입력)'), findsOneWidget);
    expect(find.textContaining('사용 장소'), findsNothing);
    expect(find.textContaining('비고'), findsNothing);
    expect(find.text('수정 저장'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '삭제'), findsOneWidget);
  });

  testWidgets('회사 지출 상세 화면에는 사용 장소와 비고 입력이 있다', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: ExpenseDetailPage(
          expense: _expense(
            expenseType: 'company',
            category: 'meal',
            purpose: '현장 점심 식사',
            place: '부산 사상구',
            memo: '현장 대응',
          ),
          mode: AppMode.company,
        ),
      ),
    );

    expect(find.textContaining('사용 장소'), findsOneWidget);
    expect(find.textContaining('비고'), findsOneWidget);
    expect(find.text('부산 사상구'), findsOneWidget);
    expect(find.text('현장 대응'), findsOneWidget);
    expect(find.textContaining('기타 지출 종류 (직접 입력)'), findsNothing);
  });

  testWidgets('삭제 버튼은 한국어 확인 대화상자를 열고 취소하면 닫힌다', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(home: ExpenseDetailPage(expense: _expense(), mode: AppMode.personal)),
    );

    await tester.tap(find.widgetWithText(OutlinedButton, '삭제'));
    await tester.pumpAndSettle();
    expect(find.text('이 지출 내역과 영수증을 삭제할까요?'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '취소'));
    await tester.pumpAndSettle();
    expect(find.text('이 지출 내역과 영수증을 삭제할까요?'), findsNothing);
    expect(find.text('지출 상세'), findsOneWidget);
  });
}
