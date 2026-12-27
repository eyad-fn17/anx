import 'package:anx_reader/service/journal.dart';

/// Running totals per AI provider. Token counts stay zero for providers that
/// don't report them.
Future<void> addAiUsage(String provider, int? input, int? output) {
  final old = Journal.aiUsage.read().where((e) => e['id'] == provider);
  int total(String key, int? more) =>
      (old.isEmpty ? 0 : old.first[key] as int) + (more ?? 0);
  return Journal.aiUsage.add({
    'id': provider,
    'requests': total('requests', 1),
    'input': total('input', input),
    'output': total('output', output),
  }, unique: 'id');
}
