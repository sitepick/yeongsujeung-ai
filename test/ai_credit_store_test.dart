import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_ai/ai_credit_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 저장소 읽기·쓰기가 모두 실패하는 상황을 흉내 내는 저장 매체.
class _ThrowingStorage implements AiCreditStorage {
  @override
  Future<int?> read() async => throw StateError('read fail');

  @override
  Future<void> write(int value) async => throw StateError('write fail');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AiCreditStore (인메모리 저장소)', () {
    test('처음에는 0회에서 시작한다', () async {
      final store = AiCreditStore(storage: InMemoryAiCreditStorage());
      expect(store.credits, 0);
      expect(store.loaded, isFalse);
      expect(await store.ensureLoaded(), 0);
      expect(store.loaded, isTrue);
    });

    test('보상형 광고 시청 완료 1회에 5회가 충전되고 여러 번 쌓인다', () async {
      final storage = InMemoryAiCreditStorage();
      final store = AiCreditStore(storage: storage);
      expect(await store.chargeFromRewardedAd(), 5);
      expect(await store.chargeFromRewardedAd(), 10);
      expect(storage.value, 10);
    });

    test('성공한 사진 장수만큼 차감하고 남은 횟수를 돌려준다', () async {
      final store = AiCreditStore(storage: InMemoryAiCreditStorage(5));
      // 5회 보유 상태에서 3장 판독 성공
      expect(await store.spend(3), 2);
      expect(store.credits, 2);
    });

    test('실패한 사진은 차감하지 않는다(차감은 성공 뒤에만 호출)', () async {
      final store = AiCreditStore(storage: InMemoryAiCreditStorage(2));
      // 5장 중 2장만 성공한 흐름: 성공분만 spend(1) 두 번 호출된다.
      expect(await store.spend(1), 1);
      expect(await store.spend(1), 0);
      expect(store.credits, 0);
    });

    test('0 아래로 내려가지 않는다', () async {
      final store = AiCreditStore(storage: InMemoryAiCreditStorage(1));
      expect(await store.spend(5), 0);
      expect(store.credits, 0);
      expect(await store.spend(1), 0);
    });

    test('저장한 값을 새 인스턴스가 그대로 읽는다(앱 재시작)', () async {
      final storage = InMemoryAiCreditStorage();
      final first = AiCreditStore(storage: storage);
      await first.chargeFromRewardedAd();
      await first.spend(2);
      final second = AiCreditStore(storage: storage);
      expect(await second.ensureLoaded(), 3);
    });

    test('저장소에 음수가 들어 있어도 0회로 읽는다', () async {
      final store = AiCreditStore(storage: InMemoryAiCreditStorage(-3));
      expect(await store.ensureLoaded(), 0);
    });

    test('저장소 오류가 나도 앱을 막지 않고 0회로 시작한다', () async {
      final store = AiCreditStore(storage: _ThrowingStorage());
      expect(await store.ensureLoaded(), 0);
      expect(await store.add(5), 5);
    });

    test('installForTesting으로 현재 사용할 저장소를 갈아 끼우고 되돌린다', () async {
      final installed = AiCreditStore(storage: InMemoryAiCreditStorage(7));
      AiCreditStore.installForTesting(installed);
      expect(await AiCreditStore.current.ensureLoaded(), 7);
      AiCreditStore.installForTesting(null);
      expect(identical(AiCreditStore.current, AiCreditStore.instance), isTrue);
    });
  });

  group('AiCreditStore (SharedPreferences 영구 저장)', () {
    test('앱을 껐다 켜도 남은 횟수가 유지된다', () async {
      SharedPreferences.setMockInitialValues({});
      final first = AiCreditStore();
      expect(await first.chargeFromRewardedAd(), 5);
      expect(await first.spend(2), 3);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(aiCreditsPrefKey), 3);

      // 앱을 다시 켠 상황: 새 저장소 인스턴스가 기기에 저장된 값을 읽는다.
      final second = AiCreditStore();
      expect(await second.ensureLoaded(), 3);
      expect(second.credits, 3);
    });
  });
}
