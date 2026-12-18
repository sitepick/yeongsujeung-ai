// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/main.dart';

void main() {
  group('LoginPage', () {
    testWidgets('이메일 입력창은 이메일 키보드와 예시 안내를 보여 준다', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LoginPage()));
      final emailField = tester.widget<TextField>(find.byType(TextField).first);
      expect(emailField.keyboardType, TextInputType.emailAddress);
      expect(find.text('예: name@naver.com'), findsOneWidget);
      expect(find.text('6자 이상 입력'), findsOneWidget);
    });

    testWidgets('이메일 형식이 틀리면 서버 호출 없이 한국어 안내를 보여 준다', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LoginPage()));
      await tester.enterText(find.byType(TextField).first, 'testuser');
      await tester.enterText(find.byType(TextField).last, '123456');
      await tester.tap(find.widgetWithText(FilledButton, '로그인'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('이메일 주소를 정확히 입력해 주세요. (예: name@naver.com)'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('비밀번호가 6자 미만이면 한국어 안내를 보여 준다', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LoginPage()));
      await tester.enterText(find.byType(TextField).first, 'test@naver.com');
      await tester.enterText(find.byType(TextField).last, '12345');
      await tester.tap(find.widgetWithText(FilledButton, '로그인'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('비밀번호는 6자 이상으로 입력해 주세요.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('회원가입 모드로 전환된다', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LoginPage()));
      await tester.tap(find.widgetWithText(TextButton, '회원가입'));
      await tester.pump();
      expect(find.widgetWithText(FilledButton, '가입하기'), findsOneWidget);
      expect(find.text('로그인으로 돌아가기'), findsOneWidget);
    });
  });

  group('ReceiptAiApp', () {
    testWidgets('한국어 로케일과 한국어 시스템 문구를 사용한다', (tester) async {
      await tester.pumpWidget(const ReceiptAiApp());
      expect(find.textContaining('클라우드 연결 설정이 아직 완료되지 않았습니다'), findsOneWidget);
      final context = tester.element(find.byType(SetupNotice));
      expect(Localizations.localeOf(context), const Locale('ko', 'KR'));
      expect(MaterialLocalizations.of(context).cancelButtonLabel, '취소');
    });
  });
}
