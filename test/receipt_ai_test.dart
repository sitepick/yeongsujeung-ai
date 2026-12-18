import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:receipt_ai/receipt_ai.dart';
import 'package:receipt_ai/receipt_ai_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('parseReceiptAiResponse', () {
    test('서버 응답 Map을 ReceiptAiResult로 해석한다', () {
      final result = parseReceiptAiResponse({
        'used_on': '2026-12-18',
        'amount': 18000,
        'merchant_name': '알콩달콩순두부',
        'category': 'meal',
        'custom_category': '',
        'purpose': '점심 식사 (순두부)',
      });
      expect(result, isNotNull);
      expect(result!.usedOn, '2026-12-18');
      expect(result.amount, 18000);
      expect(result.merchantName, '알콩달콩순두부');
      expect(result.category, 'meal');
      expect(result.customCategory, '');
      expect(result.purpose, '점심 식사 (순두부)');
    });

    test('코드블록으로 감싼 JSON 문자열도 해석한다', () {
      final result = parseReceiptAiResponse(
        '```json\n{"used_on":"2026-12-18","amount":"18,000원","merchant_name":"CU 편의점","category":"snack","custom_category":"","purpose":"아메리카노"}\n```',
      );
      expect(result, isNotNull);
      expect(result!.amount, 18000);
      expect(result.category, 'snack');
    });

    test('2자리 연도는 20xx년으로 해석하고 형식이 다르면 YYYY-MM-DD로 정리한다', () {
      expect(normalizeAiDate('26-12-18'), '2026-12-18');
      expect(normalizeAiDate('26.1.5'), '2026-01-05');
      expect(normalizeAiDate('2026년 12월 18일'), '2026-12-18');
      expect(normalizeAiDate('20261218'), '2026-12-18');
      expect(normalizeAiDate('2026-02-30'), '');
      expect(normalizeAiDate('날짜없음'), '');
    });

    test('other가 아니면 custom_category는 비우고, other이면 유지한다', () {
      final meal = parseReceiptAiResponse({
        'used_on': '2026-12-18',
        'amount': 18000,
        'merchant_name': '순두부',
        'category': 'meal',
        'custom_category': '약국',
        'purpose': '점심',
      });
      expect(meal!.customCategory, '');

      final other = parseReceiptAiResponse({
        'used_on': '2026-12-18',
        'amount': 8000,
        'merchant_name': 'OO약국',
        'category': 'other',
        'custom_category': '약국',
        'purpose': '감기약',
      });
      expect(other!.category, 'other');
      expect(other.customCategory, '약국');
    });

    test('알 수 없는 분류는 other로, 동의어는 알맞은 키로 정리한다', () {
      expect(normalizeAiCategory('cafe'), 'snack');
      expect(normalizeAiCategory('coffee'), 'snack');
      expect(normalizeAiCategory('supplies'), 'supplies');
      expect(normalizeAiCategory('알수없음'), 'other');
      expect(normalizeAiCategory(null), 'other');
    });

    test('에러 응답이나 빈 응답은 null을 돌려준다', () {
      expect(parseReceiptAiResponse({'error': 'AI 정밀 판독 중 오류가 발생했습니다.'}), isNull);
      expect(parseReceiptAiResponse('not json'), isNull);
      expect(parseReceiptAiResponse(null), isNull);
      expect(
        parseReceiptAiResponse({
          'used_on': '',
          'amount': 0,
          'merchant_name': '',
          'category': 'other',
          'custom_category': '',
          'purpose': '',
        }),
        isNull,
      );
    });
  });

  group('mapAiCategoryToApp', () {
    test('meal·snack은 앱 분류로 그대로 옮긴다', () {
      expect(mapAiCategoryToApp(aiCategory: 'meal').category, 'meal');
      expect(mapAiCategoryToApp(aiCategory: 'snack').category, 'snack');
    });

    test('transport는 주유·주차 문구에 따라 fuel·parking, 아니면 기타(교통)로 옮긴다', () {
      final fuel = mapAiCategoryToApp(aiCategory: 'transport', purpose: '주유 (휘발유)');
      expect(fuel.category, 'fuel');
      expect(fuel.directCategory, '');

      final parking = mapAiCategoryToApp(aiCategory: 'transport', purpose: '주차비');
      expect(parking.category, 'parking');
      expect(parking.directCategory, '');

      final taxi = mapAiCategoryToApp(aiCategory: 'transport', purpose: '택시비');
      expect(taxi.category, 'other');
      expect(taxi.directCategory, '교통');
    });

    test('supplies·entertainment는 기타와 직접 분류명으로 옮긴다', () {
      final supplies = mapAiCategoryToApp(aiCategory: 'supplies', purpose: '문구 구입');
      expect(supplies.category, 'other');
      expect(supplies.directCategory, '소모품');

      final entertainment = mapAiCategoryToApp(aiCategory: 'entertainment', purpose: '영화 관람');
      expect(entertainment.category, 'other');
      expect(entertainment.directCategory, '접대·오락');
    });

    test('other는 AI가 준 직접 분류명을 사용하고 없으면 비워 둔다', () {
      final pharmacy = mapAiCategoryToApp(
        aiCategory: 'other',
        customCategory: '약국',
        purpose: '감기약',
      );
      expect(pharmacy.category, 'other');
      expect(pharmacy.directCategory, '약국');

      final blank = mapAiCategoryToApp(aiCategory: 'other', customCategory: '', purpose: '기타');
      expect(blank.category, 'other');
      expect(blank.directCategory, '');
    });
  });

  group('compressReceiptJpeg', () {
    test('너비가 1600px보다 큰 이미지는 1600px JPEG로 줄인다', () {
      final source = img.Image(width: 2000, height: 1000);
      img.fill(source, color: img.ColorRgb8(250, 250, 250));
      final original = img.encodeJpg(source, quality: 90);

      final compressed = compressReceiptJpeg(Uint8List.fromList(original));
      final decoded = img.decodeJpg(compressed);
      expect(decoded, isNotNull);
      expect(decoded!.width, 1600);
      expect(decoded.height, 800);
    });

    test('해석할 수 없는 바이트는 원본을 그대로 돌려준다', () {
      final original = Uint8List.fromList([1, 2, 3, 4]);
      expect(compressReceiptJpeg(original), original);
    });
  });

  group('ReceiptAiService', () {
    tearDown(() {
      ReceiptAiService.invokeOverride = null;
      ReceiptAiService.analyzeOverride = null;
    });

    Uint8List tinyJpeg() {
      final image = img.Image(width: 8, height: 8);
      img.fill(image, color: img.ColorRgb8(255, 255, 255));
      return Uint8List.fromList(img.encodeJpg(image));
    }

    test('이미지 바이트를 base64 JPEG 요청으로 바꿔 결과를 해석한다', () async {
      Map<String, dynamic>? sent;
      final result = await ReceiptAiService.analyzeBytes(
        tinyJpeg(),
        invoke: (body) async {
          sent = body;
          return {
            'used_on': '2026-12-18',
            'amount': 18000,
            'merchant_name': '알콩달콩순두부',
            'category': 'meal',
            'custom_category': '',
            'purpose': '점심 식사 (순두부)',
          };
        },
      );
      expect(sent, isNotNull);
      expect(sent!['mimeType'], 'image/jpeg');
      expect(sent!['imageBase64'], isA<String>());
      expect(base64Decode(sent!['imageBase64'] as String), isNotEmpty);
      expect(result.amount, 18000);
      expect(result.merchantName, '알콩달콩순두부');
      expect(result.category, 'meal');
    });

    test('서버가 한국어 에러 메시지를 주면 그 메시지로 실패한다', () async {
      await expectLater(
        ReceiptAiService.analyzeBytes(
          tinyJpeg(),
          invoke: (_) async => throw const FunctionException(
            status: 429,
            details: {'error': 'AI 판독 요청이 너무 많습니다. 잠시 후 다시 시도해 주세요.'},
          ),
        ),
        throwsA(
          isA<ReceiptAiException>().having(
            (e) => e.message,
            'message',
            'AI 판독 요청이 너무 많습니다. 잠시 후 다시 시도해 주세요.',
          ),
        ),
      );
    });

    test('배포 전(404)이나 네트워크 오류도 한국어 메시지로 바꾼다', () {
      expect(
        ReceiptAiService.messageFromFunctionException(
          const FunctionException(status: 404, details: 'Function not found'),
        ),
        contains('아직 준비되지 않았습니다'),
      );
      expect(
        ReceiptAiService.messageFromFunctionException(
          const FunctionsFetchException(details: 'SocketException'),
        ),
        '네트워크 연결을 확인해 주세요.',
      );
    });

    test('analyzeOverride가 있으면 파일 읽기·호출 없이 그 결과를 돌려준다', () async {
      ReceiptAiService.analyzeOverride = () async => const ReceiptAiResult(
        usedOn: '2026-12-18',
        amount: 5000,
        merchantName: '테스트 매장',
        category: 'snack',
        customCategory: '',
        purpose: '커피',
      );
      final result = await ReceiptAiService.analyzeFile(
        File('${Directory.systemTemp.path}/receipt-ai-not-read.jpg'),
        invoke: (_) async => throw UnimplementedError(),
      );
      expect(result.amount, 5000);
      expect(result.category, 'snack');
    });
  });
}
