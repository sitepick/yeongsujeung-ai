// 사용자 화면에 노출되는 오류 메시지를 한국어 안내로 바꾸는 함수 모음.
// 서버·플러그인이 돌려주는 영어 예외 원문은 사용자에게 그대로 보여 주지 않는다.

const String defaultAuthErrorMessage = '로그인 처리 중 오류가 발생했습니다. 잠시 후 다시 시도해 주세요.';
const String defaultGeneralErrorMessage = '요청을 처리하는 중 오류가 발생했습니다. 잠시 후 다시 시도해 주세요.';

/// 로그인·회원가입(AuthException)의 영어 메시지를 한국어 안내로 바꾼다.
String localizeAuthError(String msg, {String fallback = defaultAuthErrorMessage}) {
  final lower = msg.toLowerCase();
  if (lower.contains('anonymous') && (lower.contains('disabled') || lower.contains('not enabled'))) {
    return '기기 자동 연결 기능이 서버에서 꺼져 있습니다. 관리자에게 문의해 주세요.';
  }
  if (lower.contains('invalid login credentials')) {
    return '이메일 또는 비밀번호가 올바르지 않습니다.';
  }
  if (lower.contains('unable to validate email address') || lower.contains('invalid format')) {
    return '올바른 이메일 형식이 아닙니다. (@도메인까지 입력해 주세요)';
  }
  if (lower.contains('email not confirmed')) {
    return '이메일 인증이 아직 완료되지 않았습니다. 메일함을 확인해 주세요.';
  }
  if (lower.contains('user already registered') || lower.contains('already been registered')) {
    return '이미 가입된 이메일입니다. 로그인해 주세요.';
  }
  if (lower.contains('password should be at least')) {
    return '비밀번호는 6자 이상으로 입력해 주세요.';
  }
  if (lower.contains('rate limit') || lower.contains('too many requests')) {
    return '요청이 너무 많습니다. 잠시 후 다시 시도해 주세요.';
  }
  if (lower.contains('network') || lower.contains('socket') || lower.contains('failed host lookup')) {
    return '네트워크 연결을 확인해 주세요.';
  }
  // 그 밖의 영어 원문은 노출하지 않고, 짧은 오류 코드가 있으면 괄호에만 붙인다.
  final code = RegExp(r'(?:code|status)\s*[:=]?\s*([a-z0-9_]+)', caseSensitive: false)
      .firstMatch(msg)
      ?.group(1);
  return code == null ? fallback : '$fallback ($code)';
}

/// 저장·불러오기, 사진·카메라 선택 등에서 난 예외를 한국어 안내로 바꾼다.
///
/// [fallback]은 어떤 규칙에도 걸리지 않는 예외일 때 보여 줄 안내 문구다.
String localizeGeneralError(Object? error, {String fallback = defaultGeneralErrorMessage}) {
  final text = error?.toString().toLowerCase() ?? '';
  if (text.contains('camera_access_denied') || (text.contains('camera') && text.contains('permission'))) {
    return '카메라 권한이 없습니다. 기기 설정에서 카메라 권한을 허용해 주세요.';
  }
  if (text.contains('photo_access_denied') ||
      text.contains('access_denied') ||
      (text.contains('photo') && text.contains('permission'))) {
    return '사진 접근 권한이 없습니다. 기기 설정에서 사진 접근 권한을 허용해 주세요.';
  }
  if (text.contains('no_available_camera')) {
    return '이 기기에서 사용할 수 있는 카메라를 찾지 못했습니다.';
  }
  if (text.contains('network') ||
      text.contains('socket') ||
      text.contains('failed host lookup') ||
      text.contains('timeout') ||
      text.contains('timed out')) {
    return '네트워크 연결을 확인해 주세요.';
  }
  if (text.contains('jwt') ||
      text.contains('not authenticated') ||
      text.contains('unauthorized') ||
      text.contains('invalid token') ||
      text.contains('refresh token')) {
    return '로그인이 만료되었습니다. 다시 로그인해 주세요.';
  }
  if (text.contains('row-level security') ||
      text.contains('permission denied') ||
      text.contains('not allowed') ||
      text.contains('insufficient privilege')) {
    return '이 데이터에 접근할 권한이 없습니다.';
  }
  if (text.contains('duplicate key') || text.contains('already exists') || text.contains('unique constraint')) {
    return '이미 저장된 데이터입니다.';
  }
  if (text.contains('could not find the table') ||
      text.contains('schema cache') ||
      (text.contains('relation') && text.contains('does not exist'))) {
    return '서버 저장소 설정을 확인해 주세요. 관리자에게 문의해 주세요.';
  }
  if (text.contains('invalid input syntax for type date') || text.contains('date/time field value out of range')) {
    return '날짜 형식이 올바르지 않습니다. (예: 2026-12-18)';
  }
  return fallback;
}
