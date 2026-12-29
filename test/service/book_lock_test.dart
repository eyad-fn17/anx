import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/service/ai/ai_privacy.dart';
import 'package:anx_reader/service/journal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the AI sees a locked book only while it is open', () async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    await Journal.lockedBooks.add({'key': 'abc', 'id': 3}, unique: 'key');

    expect(AiPrivacy.hides(3), isTrue);
    expect(AiPrivacy.hides(4), isFalse);
    AiPrivacy.openBookId = 3;
    addTearDown(() => AiPrivacy.openBookId = null);
    expect(AiPrivacy.hides(3), isFalse);
  });
}
