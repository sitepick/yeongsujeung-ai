// 사용자 화면에 노출되는 오류 메시지를 현재 언어(한국어·English·日本語) 안내로 바꾸는 함수 모음.
// 서버·플러그인이 돌려주는 영어 예외 원문은 사용자에게 그대로 보여 주지 않는다.

import 'app_strings.dart';

/// 로그인·회원가입(AuthException)의 영어 메시지를 현재 언어 안내로 바꾼다.
String localizeAuthError(
  String msg, {
  String? fallback,
  AppLanguage language = AppLanguage.ko,
}) {
  final s = AppStrings(language);
  final effectiveFallback = fallback ?? s['defaultAuthError'];
  final lower = msg.toLowerCase();
  if (lower.contains('anonymous') && (lower.contains('disabled') || lower.contains('not enabled'))) {
    return s['errAuthAnonymousDisabled'];
  }
  if (lower.contains('invalid login credentials')) {
    return s['errAuthInvalidCredentials'];
  }
  if (lower.contains('unable to validate email address') || lower.contains('invalid format')) {
    return s['errAuthInvalidEmail'];
  }
  if (lower.contains('email not confirmed')) {
    return s['errAuthEmailNotConfirmed'];
  }
  if (lower.contains('user already registered') || lower.contains('already been registered')) {
    return s['errAuthAlreadyRegistered'];
  }
  if (lower.contains('password should be at least')) {
    return s['errAuthPasswordShort'];
  }
  if (lower.contains('rate limit') || lower.contains('too many requests')) {
    return s['errAuthRateLimit'];
  }
  if (lower.contains('network') || lower.contains('socket') || lower.contains('failed host lookup')) {
    return s['errNetwork'];
  }
  // 그 밖의 영어 원문은 노출하지 않고, 짧은 오류 코드가 있으면 괄호에만 붙인다.
  final code = RegExp(r'(?:code|status)\s*[:=]?\s*([a-z0-9_]+)', caseSensitive: false)
      .firstMatch(msg)
      ?.group(1);
  return code == null ? effectiveFallback : '$effectiveFallback ($code)';
}

/// 저장·불러오기, 사진·카메라 선택 등에서 난 예외를 현재 언어 안내로 바꾼다.
///
/// [fallback]은 어떤 규칙에도 걸리지 않는 예외일 때 보여 줄 안내 문구다.
String localizeGeneralError(
  Object? error, {
  String? fallback,
  AppLanguage language = AppLanguage.ko,
}) {
  final s = AppStrings(language);
  final effectiveFallback = fallback ?? s['defaultGeneralError'];
  final text = error?.toString().toLowerCase() ?? '';
  if (text.contains('camera_access_denied') || (text.contains('camera') && text.contains('permission'))) {
    return s['errCameraPermission'];
  }
  if (text.contains('photo_access_denied') ||
      text.contains('access_denied') ||
      (text.contains('photo') && text.contains('permission'))) {
    return s['errPhotoPermission'];
  }
  if (text.contains('no_available_camera')) {
    return s['errNoCamera'];
  }
  if (text.contains('network') ||
      text.contains('socket') ||
      text.contains('failed host lookup') ||
      text.contains('timeout') ||
      text.contains('timed out')) {
    return s['errNetwork'];
  }
  if (text.contains('jwt') ||
      text.contains('not authenticated') ||
      text.contains('unauthorized') ||
      text.contains('invalid token') ||
      text.contains('refresh token')) {
    return s['errSessionExpired'];
  }
  if (text.contains('row-level security') ||
      text.contains('permission denied') ||
      text.contains('not allowed') ||
      text.contains('insufficient privilege')) {
    return s['errNoPermission'];
  }
  if (text.contains('duplicate key') || text.contains('already exists') || text.contains('unique constraint')) {
    return s['errDuplicate'];
  }
  if (text.contains('could not find the table') ||
      text.contains('schema cache') ||
      (text.contains('relation') && text.contains('does not exist'))) {
    return s['errServerConfig'];
  }
  if (text.contains('invalid input syntax for type date') || text.contains('date/time field value out of range')) {
    return s['errInvalidDate'];
  }
  return effectiveFallback;
}
