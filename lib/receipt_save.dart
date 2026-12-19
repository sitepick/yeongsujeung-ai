/// 영수증 1건(사진 + 지출 내역)을 Supabase Storage·DB에 저장하는 공통 처리.
///
/// 등록 화면의 단일 저장과 2~5장 일괄 저장이 같은 순서
/// (사진 업로드 → receipts insert → expenses insert)를 쓰도록 한곳에 모았다.
/// 위젯 테스트에서는 [ReceiptSaveService.saveOverride]로 실제 서버 없이 호출만 확인한다.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'app_strings.dart';

/// 저장할 영수증 1건의 값.
class ReceiptSavePayload {
  const ReceiptSavePayload({
    required this.userId,
    required this.expenseType,
    required this.usedOn,
    required this.amount,
    required this.merchantName,
    required this.category,
    required this.purpose,
    this.ocrText = '',
    this.ocrStatus = 'manual',
    this.categorySource = 'manual',
    this.place,
    this.memo,
    this.image,
  });

  final String userId;

  /// 'personal' 또는 'company'.
  final String expenseType;

  /// YYYY-MM-DD.
  final String usedOn;

  /// 결제 금액(원).
  final int amount;

  final String merchantName;

  /// DB 분류 키(food/snack/transport/living/health/housing/supplies/other).
  final String category;

  /// 품목(DB `purpose` 컬럼에 저장). 선택 입력이라 비어 있으면 빈 문자열 `''`로 저장한다(NOT NULL).
  final String purpose;

  final String ocrText;

  /// receipts.ocr_status ('local_ocr' / 'ai_gemini' / 'manual').
  final String ocrStatus;

  /// expenses.category_source ('ocr_rule_suggestion' / 'ai_gemini' / 'manual').
  final String categorySource;

  /// 회사 지출의 사용 장소(선택 입력). 비어 있으면 null로 저장한다.
  final String? place;

  /// 회사 지출의 비고(선택 입력). 비어 있으면 null로 저장한다.
  final String? memo;

  /// 영수증 사진 파일(선택). 없으면 사진 없이 저장한다.
  final File? image;
}

/// 영수증 저장 실패 시 사용자에게 보여 줄 현재 언어 메시지를 담은 예외.
class ReceiptSaveException implements Exception {
  const ReceiptSaveException(this.message);
  final String message;

  @override
  String toString() => 'ReceiptSaveException: $message';
}

/// 영수증 1건을 Storage와 DB에 저장한다.
class ReceiptSaveService {
  ReceiptSaveService._();

  /// 위젯 테스트에서 실제 서버 없이 저장 호출을 확인할 때 사용한다.
  @visibleForTesting
  static Future<void> Function(ReceiptSavePayload payload)? saveOverride;

  /// [saveOverride] 사용 시 저장된 것으로 간주할 지출 ID 접미사 카운터.
  static int _overrideIdCounter = 0;

  /// 위젯 테스트에서 [saveOverride]가 돌려주는 지출 ID 카운터를 초기화한다.
  @visibleForTesting
  static void resetOverrideIdCounterForTest() {
    _overrideIdCounter = 0;
  }

  /// 위젯 테스트에서 기기 자동 연결(Supabase Auth) 없이 사용자 id를 고정할 때 사용한다.
  @visibleForTesting
  static String? userIdOverride;

  /// 저장 직전에 기기 자동 연결(익명 로그인) 상태를 확인하고 사용자 id를 돌려준다.
  /// 연결할 수 없으면 null.
  static Future<String?> ensureUserId() async {
    final override = userIdOverride;
    if (override != null) return override;
    final auth = Supabase.instance.client.auth;
    var user = auth.currentUser;
    if (user == null) {
      // 앱 시작 시 익명 로그인이 끝나지 않았거나 세션이 만료된 경우 저장 직전에 한 번 더 시도한다.
      try {
        await auth.signInAnonymously();
      } catch (error) {
        debugPrint('Auto-connect retry before save failed: $error');
      }
      user = auth.currentUser;
    }
    return user?.id;
  }

  /// expenses 테이블에 넣을 행을 만든다.
  ///
  /// - `purpose`(품목)는 NOT NULL 컬럼이라 비어 있어도 `''`로 넣는다.
  /// - `place`·`memo`는 회사 지출에서만 저장하고, 비어 있으면 null로 넣는다.
  ///   (개인 지출은 DB 체크 제약에 따라 항상 null)
  @visibleForTesting
  static Map<String, dynamic> buildExpenseRow(ReceiptSavePayload payload, String receiptId) {
    final isCompany = payload.expenseType == 'company';
    String? trimToNull(String? value) {
      final text = value?.trim() ?? '';
      return text.isEmpty ? null : text;
    }

    return {
      'user_id': payload.userId,
      'receipt_id': receiptId,
      'expense_type': payload.expenseType,
      'used_on': payload.usedOn,
      'amount': payload.amount,
      'merchant_name': payload.merchantName,
      'purpose': payload.purpose.trim(),
      'place': isCompany ? trimToNull(payload.place) : null,
      'memo': isCompany ? trimToNull(payload.memo) : null,
      'category': payload.category,
      'category_source': payload.categorySource,
      'is_confirmed': true,
    };
  }

  /// 영수증 1건을 저장하고 새 expenses 행의 id를 돌려준다.
  static Future<String> save(
    ReceiptSavePayload payload, {
    AppLanguage language = AppLanguage.ko,
  }) async {
    final override = saveOverride;
    if (override != null) {
      await override(payload);
      return 'test-expense-id-${_overrideIdCounter++}';
    }
    final db = Supabase.instance.client;
    final id = const Uuid().v4();
    String? imagePath;
    final image = payload.image;
    if (image != null) {
      final bytes = await image.readAsBytes();
      if (bytes.isEmpty) {
        throw ReceiptSaveException(AppStrings(language)['saveEmptyPhoto']);
      }
      imagePath = '${payload.userId}/$id.jpg';
      await db.storage
          .from('receipts')
          .uploadBinary(
            imagePath,
            bytes,
            fileOptions: const FileOptions(upsert: true, contentType: 'image/jpeg'),
          );
    }
    final receipt = await db
        .from('receipts')
        .insert({
          'id': id,
          'user_id': payload.userId,
          'image_path': imagePath,
          'receipt_type': 'paper_or_card',
          'ocr_text': payload.ocrText,
          'ocr_status': payload.ocrStatus,
        })
        .select('id')
        .single();
    final expenseRow = await db
        .from('expenses')
        .insert(buildExpenseRow(payload, receipt['id'].toString()))
        .select('id')
        .single();
    return expenseRow['id'].toString();
  }
}
