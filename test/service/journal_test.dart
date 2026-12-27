import 'package:anx_reader/config/shared_preference_provider.dart';
import 'package:anx_reader/service/journal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('newest first, capped, unique, removable and tolerant', () async {
    SharedPreferences.setMockInitialValues({'bad': 'not json'});
    await Prefs().initPrefs();
    const journal = Journal('j', limit: 2);
    for (final q in ['a', 'b', 'a', 'c']) {
      await journal.add({'q': q}, unique: 'q');
    }
    expect(journal.read().map((e) => e['q']), ['c', 'a']);
    await journal.remove('q', 'c');
    expect(journal.read().map((e) => e['q']), ['a']);
    expect(const Journal('bad').read(), isEmpty);
  });
}
