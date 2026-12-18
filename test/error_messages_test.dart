import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/error_messages.dart';

void main() {
  group('localizeAuthError', () {
    test('로그인 실패 메시지를 한국어로 바꾼다', () {
      expect(localizeAuthError('Invalid login credentials'), '이메일 또는 비밀번호가 올바르지 않습니다.');
    });

    test('이메일 형식 오류', () {
      expect(
        localizeAuthError('Unable to validate email address: invalid format'),
        '올바른 이메일 형식이 아닙니다. (@도메인까지 입력해 주세요)',
      );
    });

    test('이메일 미인증', () {
      expect(localizeAuthError('Email not confirmed'), '이메일 인증이 아직 완료되지 않았습니다. 메일함을 확인해 주세요.');
    });

    test('이미 가입된 이메일', () {
      expect(localizeAuthError('User already registered'), '이미 가입된 이메일입니다. 로그인해 주세요.');
      expect(localizeAuthError('An account with this email has already been registered'), '이미 가입된 이메일입니다. 로그인해 주세요.');
    });

    test('비밀번호 길이 오류', () {
      expect(localizeAuthError('Password should be at least 6 characters.'), '비밀번호는 6자 이상으로 입력해 주세요.');
    });

    test('요청이 너무 많은 경우', () {
      expect(localizeAuthError('Request rate limit reached'), '요청이 너무 많습니다. 잠시 후 다시 시도해 주세요.');
      expect(localizeAuthError('Too many requests'), '요청이 너무 많습니다. 잠시 후 다시 시도해 주세요.');
    });

    test('네트워크 오류', () {
      expect(localizeAuthError('SocketException: Failed host lookup'), '네트워크 연결을 확인해 주세요.');
    });

    test('알 수 없는 영어 원문은 그대로 노출하지 않는다', () {
      final message = localizeAuthError('Something unexpected happened');
      expect(message, '로그인 처리 중 오류가 발생했습니다. 잠시 후 다시 시도해 주세요.');
      expect(message.contains('Something'), isFalse);
    });

    test('짧은 오류 코드가 있으면 괄호에만 붙인다', () {
      expect(
        localizeAuthError('Unknown error (code=signup_disabled)'),
        '로그인 처리 중 오류가 발생했습니다. 잠시 후 다시 시도해 주세요. (signup_disabled)',
      );
    });

    test('익명 로그인이 서버에서 꺼져 있으면 안내한다', () {
      expect(
        localizeAuthError('Anonymous sign-ins are disabled'),
        '기기 자동 연결 기능이 서버에서 꺼져 있습니다. 관리자에게 문의해 주세요.',
      );
    });

    test('호출한 곳에서 지정한 기본 안내 문구를 쓴다', () {
      expect(
        localizeAuthError('Something unexpected happened', fallback: '기기 자동 연결에 실패했습니다.'),
        '기기 자동 연결에 실패했습니다.',
      );
    });
  });

  group('localizeGeneralError', () {
    test('네트워크 오류', () {
      expect(localizeGeneralError('SocketException: Failed host lookup'), '네트워크 연결을 확인해 주세요.');
    });

    test('카메라 권한 오류', () {
      expect(
        localizeGeneralError('PlatformException(camera_access_denied, Camera access denied, null, null)'),
        '카메라 권한이 없습니다. 기기 설정에서 카메라 권한을 허용해 주세요.',
      );
    });

    test('사진 접근 권한 오류', () {
      expect(
        localizeGeneralError('PlatformException(photo_access_denied, The user does not have access, null, null)'),
        '사진 접근 권한이 없습니다. 기기 설정에서 사진 접근 권한을 허용해 주세요.',
      );
    });

    test('로그인이 만료된 경우', () {
      expect(localizeGeneralError('JWT expired'), '로그인이 만료되었습니다. 다시 로그인해 주세요.');
    });

    test('알 수 없는 예외는 기본 한국어 안내로 바꾼다', () {
      expect(
        localizeGeneralError('PostgrestException(message: boom, code: 500)'),
        '요청을 처리하는 중 오류가 발생했습니다. 잠시 후 다시 시도해 주세요.',
      );
      expect(localizeGeneralError(null), '요청을 처리하는 중 오류가 발생했습니다. 잠시 후 다시 시도해 주세요.');
    });

    test('호출한 곳에서 지정한 안내 문구를 쓴다', () {
      expect(localizeGeneralError('weird error', fallback: '저장에 실패했습니다.'), '저장에 실패했습니다.');
    });
  });
}
