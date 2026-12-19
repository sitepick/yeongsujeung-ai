/// 이메일 인증(확인 메일 링크 → 앱 딥링크 복귀) 대기 상태를 기기에 저장하고,
/// 인증이 막 완료됐는지 확인한다.
///
/// - 인증 메일의 `redirect_to` 와 앱이 여는 딥링크 주소는 [authDeepLink] 하나로 고정한다.
///   (Supabase Auth `uri_allow_list` 에 같은 주소가 등록되어 있어야 한다.)
/// - 메일함에서 인증을 마치고 앱으로 돌아오면 `emailConfirmedAt` 이 채워진 사용자로
///   인증 이벤트가 오므로, [EmailVerificationStore.consumeVerified] 가 true 를 돌려주고
///   대기 상태를 지운다 → 화면에 "이메일 인증이 완료되었어요!" 안내를 보여 준다.
library;

import 'package:shared_preferences/shared_preferences.dart';

/// 확인 메일 링크가 되돌아오는 앱 딥링크 주소.
const String authDeepLink = 'receiptwallet://auth/callback';

/// 이메일 인증 대기 중인 주소(소문자)를 저장하는 SharedPreferences 키.
const String pendingEmailVerificationKey = 'pending_email_verification_v1';

/// 이메일 인증 대기 상태 저장소.
class EmailVerificationStore {
  EmailVerificationStore._();

  static final EmailVerificationStore instance = EmailVerificationStore._();

  /// 확인 메일을 보낸 이메일을 '인증 대기 중'으로 저장한다.
  Future<void> markPending(String email, {SharedPreferences? prefs}) async {
    final normalized = email.trim().toLowerCase();
    if (normalized.isEmpty) return;
    try {
      final store = prefs ?? await SharedPreferences.getInstance();
      await store.setString(pendingEmailVerificationKey, normalized);
    } catch (error) {
      // 저장 실패는 인증 자체를 막지 않는다.
      assert(() {
        // ignore: avoid_print
        print('EmailVerification markPending error: $error');
        return true;
      }());
    }
  }

  /// 인증 대기 중인 이메일. 없으면 null.
  Future<String?> pendingEmail({SharedPreferences? prefs}) async {
    try {
      final store = prefs ?? await SharedPreferences.getInstance();
      return store.getString(pendingEmailVerificationKey);
    } catch (_) {
      return null;
    }
  }

  /// 인증 대기 상태를 지운다.
  Future<void> clear({SharedPreferences? prefs}) async {
    try {
      final store = prefs ?? await SharedPreferences.getInstance();
      await store.remove(pendingEmailVerificationKey);
    } catch (_) {}
  }

  /// 현재 사용자가 '인증 대기 중'인 이메일 인증을 막 마쳤으면 true 를 돌려주고 대기 상태를 지운다.
  ///
  /// - [hasConfirmedEmail]: 현재 세션 사용자의 이메일 인증 완료 여부(`emailConfirmedAt != null`).
  /// - [email]: 현재 세션 사용자의 이메일.
  /// - 대기 중인 이메일과 다른 계정으로 로그인한 경우에는 안내하지 않고 대기 상태만 지운다.
  Future<bool> consumeVerified({
    required bool hasConfirmedEmail,
    String? email,
    SharedPreferences? prefs,
  }) async {
    final pending = await pendingEmail(prefs: prefs);
    if (pending == null) return false;
    if (!hasConfirmedEmail) return false;
    await clear(prefs: prefs);
    final normalized = (email ?? '').trim().toLowerCase();
    return normalized.isEmpty || pending == normalized;
  }
}
