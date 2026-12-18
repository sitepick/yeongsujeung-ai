/// AI 정밀 판독 횟수(크레딧)를 기기 로컬에 영구 저장하는 저장소.
///
/// - 보상형 광고를 끝까지 시청하면 [aiCreditsPerRewardedAd]회가 충전된다.
/// - AI 정밀 판독은 판독에 성공한 사진 장수만큼 차감한다.
/// - 앱을 껐다 켜도 남은 횟수가 유지되도록 `shared_preferences`에 정수를 저장한다.
/// - 위젯·단위 테스트에서는 [InMemoryAiCreditStorage]로 주입해 플러그인 없이 검증한다.
library;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 잔여 AI 정밀 판독 횟수를 저장하는 SharedPreferences 키.
const String aiCreditsPrefKey = 'ai_credits';

/// 보상형 광고 1회 시청 완료 시 충전되는 정밀 판독 횟수.
const int aiCreditsPerRewardedAd = 5;

/// 잔여 횟수를 보관하는 실제 저장 매체. 테스트에서 갈아 끼울 수 있게 분리한다.
abstract class AiCreditStorage {
  Future<int?> read();

  Future<void> write(int value);
}

/// 기기 로컬(SharedPreferences)에 잔여 횟수를 저장한다.
class SharedPreferencesAiCreditStorage implements AiCreditStorage {
  const SharedPreferencesAiCreditStorage();

  @override
  Future<int?> read() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(aiCreditsPrefKey);
  }

  @override
  Future<void> write(int value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(aiCreditsPrefKey, value);
  }
}

/// 테스트용 메모리 저장소. 앱을 다시 켠 상황은 같은 저장소로 새 [AiCreditStore]를 만들면 된다.
class InMemoryAiCreditStorage implements AiCreditStorage {
  InMemoryAiCreditStorage([this.value]);

  int? value;
  int writeCount = 0;

  @override
  Future<int?> read() async => value;

  @override
  Future<void> write(int value) async {
    this.value = value;
    writeCount++;
  }
}

/// AI 정밀 판독 잔여 횟수 저장소.
class AiCreditStore {
  AiCreditStore({AiCreditStorage? storage})
    : _storage = storage ?? const SharedPreferencesAiCreditStorage();

  /// 앱에서 사용하는 기본 저장소.
  static final AiCreditStore instance = AiCreditStore();

  static AiCreditStore? _installed;

  /// 화면·테스트가 실제로 사용하는 저장소.
  static AiCreditStore get current => _installed ?? instance;

  /// 테스트에서 인메모리 저장소를 끼워 넣거나, `null`로 되돌릴 때 사용한다.
  @visibleForTesting
  static void installForTesting(AiCreditStore? store) {
    _installed = store;
  }

  final AiCreditStorage _storage;

  int? _credits;
  Future<int>? _loading;

  /// 마지막으로 읽거나 저장한 잔여 횟수. 아직 읽지 않았으면 0.
  int get credits => _credits ?? 0;

  /// 저장소에서 잔여 횟수를 읽어 왔는지.
  bool get loaded => _credits != null;

  /// 저장소에서 잔여 횟수를 한 번 읽어 온다. 두 번 이상 불러도 실제 읽기는 한 번뿐이다.
  Future<int> ensureLoaded() {
    final cached = _credits;
    if (cached != null) return Future.value(cached);
    return _loading ??= _load();
  }

  Future<int> _load() async {
    int value;
    try {
      value = await _storage.read() ?? 0;
    } catch (error) {
      // 저장소를 읽지 못해도 앱은 계속 동작해야 하므로 0으로 시작한다.
      debugPrint('AI 정밀 판독 횟수 읽기 오류: $error');
      value = 0;
    }
    if (value < 0) value = 0;
    _credits = value;
    _loading = null;
    return value;
  }

  /// 잔여 횟수를 [amount]회 늘리고 저장한다.
  Future<int> add(int amount) async {
    final base = await ensureLoaded();
    final next = base + (amount < 0 ? 0 : amount);
    await _write(next);
    return next;
  }

  /// 보상형 광고 시청 완료분을 충전한다.
  Future<int> chargeFromRewardedAd() => add(aiCreditsPerRewardedAd);

  /// 잔여 횟수를 [amount]회 줄이고 저장한다. 0 아래로는 내려가지 않는다.
  Future<int> spend(int amount) async {
    final base = await ensureLoaded();
    final next = base - (amount < 0 ? 0 : amount);
    return _write(next < 0 ? 0 : next);
  }

  Future<int> _write(int value) async {
    _credits = value;
    try {
      await _storage.write(value);
    } catch (error) {
      debugPrint('AI 정밀 판독 횟수 저장 오류: $error');
    }
    return value;
  }
}
