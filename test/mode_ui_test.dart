// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/main.dart';

void main() {
  testWidgets('모드 선택 화면은 개인/회사 카드 두 개를 보여 준다', (tester) async {
    AppMode? selected;
    await tester.pumpWidget(MaterialApp(home: ModeSelectPage(onSelect: (m) => selected = m)));
    expect(find.text('개인 지출 관리'), findsOneWidget);
    expect(find.text('회사 지출 관리'), findsOneWidget);
    await tester.tap(find.text('회사 지출 관리'));
    await tester.pump();
    expect(selected, AppMode.company);
  });

  testWidgets('개인 모드 등록 화면에는 구분 버튼과 회사 전용 입력이 없다', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ReceiptEntryPage(mode: AppMode.personal))));
    expect(find.text('개인 지출 등록'), findsOneWidget);
    expect(find.byType(SegmentedButton<String>), findsNothing);
    expect(find.textContaining('사용 장소'), findsNothing);
    expect(find.textContaining('비고'), findsNothing);
    expect(find.textContaining('기타 지출 종류 (직접 입력)'), findsNothing);
    expect(find.text('사용 월 / 일 (AI 판독 · 수정 가능)'), findsOneWidget);
    // 고정 8종 지출 종류 칩이 모두 보인다.
    expect(find.byType(ChoiceChip), findsNWidgets(8));
    expect(find.text('식비'), findsOneWidget);
    expect(find.text('교통'), findsOneWidget);
    expect(find.text('업무·소모품'), findsOneWidget);
  });

  testWidgets('회사 모드 등록 화면에는 사용 장소와 비고 입력이 있다', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ReceiptEntryPage(mode: AppMode.company))));
    expect(find.text('회사 지출 등록'), findsOneWidget);
    expect(find.byType(SegmentedButton<String>), findsNothing);
    expect(find.textContaining('사용 장소'), findsOneWidget);
    expect(find.textContaining('비고'), findsOneWidget);
  });
}
