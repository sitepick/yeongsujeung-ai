// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/app_strings.dart';
import 'package:receipt_ai/email_verification.dart';
import 'package:receipt_ai/main.dart';
import 'package:receipt_ai/pro_subscription.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

User _user({String? email = 'wjdtjrgus2914@gmail.com', String? emailConfirmedAt}) => User(
  id: 'test-user',
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-12-19T00:00:00Z',
  email: email,
  emailConfirmedAt: emailConfirmedAt,
  isAnonymous: false,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ProAccessController.instance.resetForTest();
    ProAccessLifecycleObserver.currentUserOverride = null;
    AppLanguageController.instance.resetForTest();
  });

  tearDown(() {
    ProAccessController.instance.resetForTest();
    ProAccessLifecycleObserver.currentUserOverride = null;
    AppLanguageController.instance.resetForTest();
  });

  group('EmailVerificationStore', () {
    test('대기 이메일을 소문자로 저장하고, 인증 완료 시 true 를 돌려주며 지운다', () async {
      final prefs = await SharedPreferences.getInstance();
      await EmailVerificationStore.instance.markPending(' WJDtjrgus2914@Gmail.com ', prefs: prefs);
      expect(await EmailVerificationStore.instance.pendingEmail(prefs: prefs), 'wjdtjrgus2914@gmail.com');

      // 아직 인증 전이면 안내하지 않고 대기 상태를 유지한다.
      expect(
        await EmailVerificationStore.instance.consumeVerified(
          hasConfirmedEmail: false,
          email: 'wjdtjrgus2914@gmail.com',
          prefs: prefs,
        ),
        isFalse,
      );
      expect(await EmailVerificationStore.instance.pendingEmail(prefs: prefs), 'wjdtjrgus2914@gmail.com');

      // 인증 완료 → true, 대기 상태 삭제.
      expect(
        await EmailVerificationStore.instance.consumeVerified(
          hasConfirmedEmail: true,
          email: 'wjdtjrgus2914@gmail.com',
          prefs: prefs,
        ),
        isTrue,
      );
      expect(await EmailVerificationStore.instance.pendingEmail(prefs: prefs), isNull);
    });

    test('대기 중인 이메일과 다른 계정으로 인증 완료되면 안내하지 않고 대기 상태만 지운다', () async {
      final prefs = await SharedPreferences.getInstance();
      await EmailVerificationStore.instance.markPending('first@example.com', prefs: prefs);
      expect(
        await EmailVerificationStore.instance.consumeVerified(
          hasConfirmedEmail: true,
          email: 'other@example.com',
          prefs: prefs,
        ),
        isFalse,
      );
      expect(await EmailVerificationStore.instance.pendingEmail(prefs: prefs), isNull);
    });

    test('대기 상태가 없으면 false 다', () async {
      final prefs = await SharedPreferences.getInstance();
      expect(
        await EmailVerificationStore.instance.consumeVerified(
          hasConfirmedEmail: true,
          email: 'wjdtjrgus2914@gmail.com',
          prefs: prefs,
        ),
        isFalse,
      );
    });

    test('딥링크 주소는 receiptwallet://auth/callback 으로 고정된다', () {
      expect(authDeepLink, 'receiptwallet://auth/callback');
    });
  });

  group('이메일 인증 상태 배지', () {
    testWidgets('ko/en/ja 문구가 각각 표시된다', (tester) async {
      Future<void> pumpBadge(AppLanguage language, {required bool verified}) async {
        AppLanguageController.instance.resetForTest(language: language);
        await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: EmailVerificationStatusBadge(verified: verified))),
        );
      }

      await pumpBadge(AppLanguage.ko, verified: true);
      expect(find.text('인증 완료'), findsOneWidget);
      await pumpBadge(AppLanguage.ko, verified: false);
      expect(find.text('인증 대기 중'), findsOneWidget);

      await pumpBadge(AppLanguage.en, verified: true);
      expect(find.text('Verified'), findsOneWidget);
      await pumpBadge(AppLanguage.en, verified: false);
      expect(find.text('Verification pending'), findsOneWidget);

      await pumpBadge(AppLanguage.ja, verified: true);
      expect(find.text('認証済み'), findsOneWidget);
      await pumpBadge(AppLanguage.ja, verified: false);
      expect(find.text('認証待ち'), findsOneWidget);
    });

    test('새 문구가 ko/en/ja 3개 언어에 모두 있다', () {
      for (final key in [
        'emailVerifiedDone',
        'emailStatusVerified',
        'emailStatusPending',
        'logoutConfirmTitle',
        'logoutConfirmMessage',
      ]) {
        expect(AppStrings.korean[key], isNotNull, reason: 'ko:$key');
        expect(AppStrings.english[key], isNotNull, reason: 'en:$key');
        expect(AppStrings.japanese[key], isNotNull, reason: 'ja:$key');
      }
      expect(AppStrings.korean['emailVerifiedDone'], '이메일 인증이 완료되었어요!');
      expect(AppStrings.english['emailVerifiedDone'], 'Your email is verified!');
      expect(AppStrings.japanese['emailVerifiedDone'], 'メール認証が完了しました！');
      expect(AppStrings.korean['emailStatusVerified'], '인증 완료');
      expect(AppStrings.korean['emailStatusPending'], '인증 대기 중');
    });
  });

  group('이메일 인증 완료 안내', () {
    testWidgets('대기 중이던 이메일이 인증 완료로 바뀌면 완료 스낵바를 띄우고 VIP 를 다시 확인한다', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await EmailVerificationStore.instance.markPending('wjdtjrgus2914@gmail.com', prefs: prefs);
      ProAccessLifecycleObserver.currentUserOverride = () =>
          _user(emailConfirmedAt: '2026-12-19T10:58:27Z');
      ProAccessController.instance.sessionOverride = (
        signedIn: true,
        email: 'wjdtjrgus2914@gmail.com',
      );
      ProAccessController.instance.vipRpcOverride = () async => true;

      await tester.pumpWidget(
        MaterialApp(
          scaffoldMessengerKey: rootMessengerKey,
          home: const ProAccessLifecycleObserver(child: Scaffold(body: Text('home'))),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('이메일 인증이 완료되었어요!'), findsOneWidget);
      expect(await EmailVerificationStore.instance.pendingEmail(prefs: prefs), isNull);
      expect(ProAccessController.instance.value.isVip, isTrue);
    });

    testWidgets('아직 인증 전이면 완료 안내를 띄우지 않고 대기 상태를 남긴다', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      await EmailVerificationStore.instance.markPending('wjdtjrgus2914@gmail.com', prefs: prefs);
      ProAccessLifecycleObserver.currentUserOverride = () => _user(emailConfirmedAt: null);

      await tester.pumpWidget(
        MaterialApp(
          scaffoldMessengerKey: rootMessengerKey,
          home: const ProAccessLifecycleObserver(child: Scaffold(body: Text('home'))),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('이메일 인증이 완료되었어요!'), findsNothing);
      expect(await EmailVerificationStore.instance.pendingEmail(prefs: prefs), 'wjdtjrgus2914@gmail.com');
    });
  });
}
