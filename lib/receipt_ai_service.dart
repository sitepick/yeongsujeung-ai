/// 영수증 사진을 최대 너비 1600px JPEG로 압축해 Supabase Edge Function `analyze-receipt`로
/// 보내고 Gemini 정밀 판독 결과를 받아 오는 서비스.
///
/// 위젯 테스트에서는 [analyzeOverride]·[invokeOverride]로 실제 파일 읽기·네트워크 호출 없이
/// 흐름을 검증할 수 있다.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_strings.dart';
import 'receipt_ai.dart';

/// AI 정밀 판독 실패 시 사용자에게 보여 줄 현재 언어 메시지를 담은 예외.
class ReceiptAiException implements Exception {
  const ReceiptAiException(this.message);
  final String message;

  @override
  String toString() => 'ReceiptAiException: $message';
}

/// Edge Function으로 보낼 때의 이미지 최대 너비(px)와 JPEG 품질.
const int receiptAiMaxImageWidth = 1600;
const int receiptAiJpegQuality = 82;

/// 영수증 이미지 바이트를 최대 너비 [receiptAiMaxImageWidth]px의 JPEG로 압축한다.
/// 이미지를 해석하지 못하면 원본 바이트를 그대로 돌려준다.
Uint8List compressReceiptJpeg(Uint8List bytes) {
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return bytes;
    // 스마트폰 사진의 EXIF 회전 정보를 반영해 영수증이 똑바로 보이게 만든다.
    var image = img.bakeOrientation(decoded);
    if (image.width > receiptAiMaxImageWidth) {
      image = img.copyResize(
        image,
        width: receiptAiMaxImageWidth,
        interpolation: img.Interpolation.linear,
      );
    }
    return img.encodeJpg(image, quality: receiptAiJpegQuality);
  } catch (error) {
    debugPrint('Receipt image compression error: $error');
    return bytes;
  }
}

class ReceiptAiService {
  ReceiptAiService._();

  /// 위젯 테스트에서 파일 읽기·압축 없이 정밀 판독 결과를 흉내 낼 때 사용한다.
  @visibleForTesting
  static Future<ReceiptAiResult> Function()? analyzeOverride;

  /// 단위 테스트에서 Edge Function 호출을 흉내 낼 때 사용한다.
  @visibleForTesting
  static Future<dynamic> Function(Map<String, dynamic> body)? invokeOverride;

  /// Edge Function에 보낼 요청 JSON. 이미지 바이트는 base64 문자열로 담는다.
  static Map<String, String> buildRequestBody(Uint8List jpegBytes) => {
        'imageBase64': base64Encode(jpegBytes),
        'mimeType': 'image/jpeg',
      };

  /// 영수증 사진 파일을 읽어 정밀 판독을 요청한다.
  static Future<ReceiptAiResult> analyzeFile(
    File file, {
    required Future<dynamic> Function(Map<String, dynamic> body) invoke,
    AppLanguage language = AppLanguage.ko,
  }) async {
    final override = analyzeOverride;
    if (override != null) return override();
    final bytes = await file.readAsBytes();
    return analyzeBytes(bytes, invoke: invoke, language: language);
  }

  /// 영수증 이미지 바이트를 압축해 Edge Function으로 보내고 결과를 해석한다.
  static Future<ReceiptAiResult> analyzeBytes(
    Uint8List bytes, {
    required Future<dynamic> Function(Map<String, dynamic> body) invoke,
    AppLanguage language = AppLanguage.ko,
  }) async {
    final s = AppStrings(language);
    if (bytes.isEmpty) {
      throw ReceiptAiException(s['aiEmptyPhoto']);
    }
    // 큰 이미지 디코딩으로 화면이 멈추지 않도록 백그라운드 isolate에서 압축한다.
    Uint8List jpegBytes;
    try {
      jpegBytes = await compute(compressReceiptJpeg, bytes);
    } catch (_) {
      jpegBytes = compressReceiptJpeg(bytes);
    }
    final body = buildRequestBody(jpegBytes);
    dynamic data;
    try {
      final invoker = invokeOverride ?? invoke;
      data = await invoker(body);
    } on FunctionException catch (error) {
      throw ReceiptAiException(messageFromFunctionException(error, language: language));
    } on ReceiptAiException {
      rethrow;
    } catch (error) {
      debugPrint('AI scan invoke error: $error');
      throw ReceiptAiException(s['aiConnectionFailed']);
    }
    final result = parseReceiptAiResponse(data);
    if (result == null) {
      throw ReceiptAiException(s['aiResultParseFailed']);
    }
    return result;
  }

  /// Edge Function 오류 응답에서 현재 언어 안내 메시지를 뽑아 낸다.
  ///
  /// 서버가 `error.code`를 주면 앱 사전의 `serverError_<code>` 문구를 우선 쓰고,
  /// 없으면 서버가 준 `error` 문구를 그대로 쓴다.
  static String messageFromFunctionException(
    FunctionException error, {
    AppLanguage language = AppLanguage.ko,
  }) {
    final s = AppStrings(language);
    dynamic details = error.details;
    if (details is String) {
      try {
        details = jsonDecode(details);
      } catch (_) {
        // JSON이 아니면 상태 코드로만 안내한다.
      }
    }
    if (details is Map) {
      final code = details['code'];
      if (code is String && code.trim().isNotEmpty) {
        final key = 'serverError_${code.trim()}';
        if (s.has(key)) return s[key];
      }
      final message = details['error'];
      if (message is String && message.trim().isNotEmpty) {
        return message.trim();
      }
    }
    if (error.status == 0) {
      return s['errNetwork'];
    }
    if (error.status == 404) {
      return s['aiNotReady'];
    }
    if (error.status == 401 || error.status == 403) {
      return s['aiPermissionFailed'];
    }
    if (error.status == 429) {
      return s['aiTooMany'];
    }
    return s['aiFailed'];
  }
}
