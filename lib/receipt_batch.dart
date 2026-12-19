/// 2~5장 일괄 등록에서 사진 1장(=카드 1개)이 들고 있는 입력값과 판독 상태.
///
/// 사진 여러 장을 한 번에 불러왔을 때 카드마다 따로 값을 채우고 고칠 수 있도록
/// 입력칸(TextEditingController)과 판독 결과를 한 묶음으로 관리한다.
library;

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import 'app_strings.dart';
import 'expense_format.dart';
import 'receipt_ai.dart';
import 'receipt_parser.dart';

/// 한 번에 불러올 수 있는 최대 사진 장수.
const int maxBatchReceipts = 5;

final NumberFormat _amountFormat = NumberFormat('#,##0', 'ko_KR');

/// 사진 1장의 판독 상태 배지.
enum BatchReceiptStatus {
  /// 아직 판독하지 않음.
  pending,

  /// 지금 판독 중.
  scanning,

  /// 판독 성공.
  success,

  /// 판독 실패(직접 입력으로 저장은 가능).
  failure;

  /// 화면 언어에 맞는 상태 배지 문구.
  String label(AppLanguage language) {
    final strings = AppStrings(language);
    return switch (this) {
      BatchReceiptStatus.pending => strings['statusPending'],
      BatchReceiptStatus.scanning => strings['statusScanning'],
      BatchReceiptStatus.success => strings['statusSuccess'],
      BatchReceiptStatus.failure => strings['statusFailure'],
    };
  }
}

/// 일괄 등록 카드 1장 분량의 값과 상태.
class BatchReceiptItem {
  BatchReceiptItem({
    required this.number,
    required this.file,
    required String defaultDate,
  }) : usedOn = TextEditingController(text: defaultDate),
       amount = TextEditingController(),
       merchant = TextEditingController(),
       purpose = TextEditingController(),
       place = TextEditingController(),
       memo = TextEditingController();

  /// 화면에 보여 주는 1부터 시작하는 사진 번호.
  int number;

  final File file;

  final TextEditingController usedOn;
  final TextEditingController amount;
  final TextEditingController merchant;

  /// 품목 입력칸(DB `purpose` 컬럼에 저장).
  final TextEditingController purpose;
  final TextEditingController place;
  final TextEditingController memo;

  /// 고정 8개 지출 종류 키 중 하나.
  String category = 'other';

  /// 개인 모드 전용 '용돈' 체크 상태(기본값 true). 회사 모드에서는 쓰지 않는다.
  bool isAllowance = true;
  BatchReceiptStatus status = BatchReceiptStatus.pending;

  /// 판독 실패 시 보여 줄 안내 문구.
  String? message;

  /// 판독에 쓴 영수증 글자(저장 시 receipts.ocr_text).
  String ocrText = '';

  /// 저장 시 receipts.ocr_status ('local_ocr' / 'ai_gemini' / 'manual').
  String ocrStatus = 'manual';

  /// 저장 시 expenses.category_source ('ocr_rule_suggestion' / 'ai_gemini' / 'manual').
  String categorySource = 'manual';

  /// 금액 입력칸의 현재 숫자 값. 쉼표나 공백이 섞여 있어도 숫자만 읽는다.
  int get amountValue => int.tryParse(amount.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  /// 저장할 purpose 문자열(품목, 비어 있으면 빈 문자열).
  String get storedPurpose => buildStoredPurpose(purpose.text.trim());

  /// 온디바이스 빠른 판독 결과를 카드 값에 반영한다.
  void applyOcr(String text, {AppLanguage language = AppLanguage.ko}) {
    final parsedDate = parseUsedOn(text);
    if (parsedDate != null) usedOn.text = parsedDate;
    final parsedAmount = parseAmount(text);
    amount.text = parsedAmount == null ? '' : _amountFormat.format(parsedAmount);
    merchant.text = parseMerchant(text) ?? '';
    final item = parseItem(text);
    if (item != null) purpose.text = formatItemDisplay(item, language);
    category = suggestCategory(text);
    ocrText = text;
    ocrStatus = 'local_ocr';
    categorySource = 'ocr_rule_suggestion';
  }

  /// Gemini AI 정밀 판독 결과를 카드 값에 반영한다. 판독하지 못한 값은 기존 입력을 유지한다.
  void applyAi(ReceiptAiResult result, {AppLanguage language = AppLanguage.ko}) {
    if (result.usedOn.isNotEmpty) usedOn.text = result.usedOn;
    if (result.amount > 0) amount.text = _amountFormat.format(result.amount);
    if (result.merchantName.isNotEmpty) merchant.text = result.merchantName;
    final mapping = mapAiCategoryToApp(
      aiCategory: result.category,
      customCategory: result.customCategory,
      purpose: result.purpose,
    );
    category = mapping.category;
    if (result.purpose.isNotEmpty) {
      purpose.text = formatItemDisplay(result.purpose, language);
    }
    ocrStatus = 'ai_gemini';
    categorySource = 'ai_gemini';
  }

  /// 저장 전 값 검사를 한다. 문제가 있으면 카드 번호 없이 사유만 돌려준다(화면에서 'N번 사진: 사유'로 안내).
  /// 품목·사용 장소는 선택 입력이라 비어 있어도 통과한다.
  String? validate({AppLanguage language = AppLanguage.ko}) =>
      validateExpenseFields(usedOn: usedOn.text, amount: amountValue, language: language);

  void dispose() {
    usedOn.dispose();
    amount.dispose();
    merchant.dispose();
    purpose.dispose();
    place.dispose();
    memo.dispose();
  }
}

/// 지출 저장의 필수 항목만 검사한다. 품목·사용 장소는 선택 입력이라 검사하지 않는다.
/// 단일 등록·일괄 등록·상세 수정이 모두 같은 규칙을 쓰도록 한곳에 모았다.
String? validateExpenseFields({
  required String usedOn,
  required int amount,
  AppLanguage language = AppLanguage.ko,
}) {
  final strings = AppStrings(language);
  if (!isValidReceiptDate(usedOn.trim())) {
    return strings['validateDate'];
  }
  if (amount <= 0) return strings['validateAmount'];
  return null;
}

/// 사용 날짜가 실제 달력에 있는 'YYYY-MM-DD' 형식인지 확인한다.
bool isValidReceiptDate(String text) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
  if (match == null) return false;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime(year, month, day);
  return date.year == year && date.month == month && date.day == day;
}

/// 고른 사진이 [max]장을 넘으면 앞에서부터 [max]장만 남긴다.
List<XFile> limitReceiptImages(List<XFile> files, {int max = maxBatchReceipts}) {
  if (files.length <= max) return files;
  return files.take(max).toList(growable: false);
}
