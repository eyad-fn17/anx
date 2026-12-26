/// Finds characters in the pages already read, without AI. It relies on English
/// capitalisation, titles, speech verbs and family words. No Flutter imports.
library;

class Person {
  Person(this.fullName, this.name, this.aliases, this.mentions);

  final String fullName;

  /// The most used form, for searching the book.
  final String name;
  final Set<String> aliases;
  final int mentions;

  /// Sentences from the book that say who this is.
  final descriptions = <String>[];

  /// This person is the [rel] of [to].
  final relations = <({String to, String rel, String quote})>[];

  /// People who often share a paragraph with this one.
  var near = <String>[];
}

class Cast {
  Cast(this.people);

  final List<Person> people;

  Person? find(String name) =>
      people.where((p) => p.aliases.contains(name)).firstOrNull;
}

const _family = {'Mr', 'Mrs', 'Miss', 'Ms', 'Mx'};

final _titles = {
  ..._family,
  ...('Lady Lord Sir Dr Doctor Captain King Queen Prince Princess Duke '
          'Duchess Baron Count Countess Aunt Uncle Father Mother Brother Sister '
          'Professor Colonel General Sergeant Lieutenant Major Reverend Master '
          'Cousin '
          'Dame Saint St Grandma Grandpa')
      .split(' '),
};

final _stop = ('A An And Are As At After Again All Also Although Another Any '
        'Be Because Been Before Behind Below Besides Both But By Can Come '
        'Could Did Do Does Down Each Either Even Every Few Finally First For '
        'From Go God Good Had Has Have He Her Here Hers Him His How However I '
        'If In Indeed Instead Into Is It Its Just Last Let Like Look Many May '
        'Maybe Me Might More Most Much Must My Neither Never Next No Nobody '
        'None Nor Not Nothing Now Of Off Oh On Once One Only Or Other Our Out '
        'Over Perhaps Please Quite Rather Right Shall She Should Since So Some '
        'Someone Something Soon Still Such Suddenly Sure Surely Than Thank '
        'Thanks That The Their Them Then There These They This Those Though '
        'Through Thus Till To Too Two Under Until Up Upon Us Very Was Wait We '
        'Well Were What When Where Whether Which While Who Whom Whose Why Will '
        'With Within Without Would Yes Yet You Your Chapter Part Book Monday '
        'Tuesday Wednesday Thursday Friday Saturday Sunday January February '
        'March April June July August September October November December '
        'English French Christmas Heaven Hell Lord God')
    .split(' ')
    .toSet()
  ..remove('Lord');

/// Skipped before a name, but still valid after a title ("Mr. Young").
const _adjectives = {'Dear', 'Dearest', 'Poor', 'Young', 'Old', 'Little'};

const _verbs = '(?:said|says|asked|asks|replied|replies|whispered|shouted|'
    'muttered|cried|answered|called|murmured|nodded|smiled|laughed|sighed|'
    'shrugged|frowned|thought|exclaimed|continued|added)';

const _rel = '(?:grandmother|grandfather|mother|father|daughter|son|brother|'
    'sister|wife|husband|uncle|aunt|cousin|niece|nephew|friend|teacher|master|'
    'servant|lover|fiancée|fiancé|guardian|widow|partner|boss|apprentice|'
    'student|mentor|mom|mum|dad)';

const _role = '(?:man|woman|boy|girl|child|doctor|gardener|captain|priest|'
    'soldier|servant|teacher|butler|maid|merchant|driver|nurse|lawyer|'
    'detective|inspector|knight|wizard|witch|$_rel)';

const _adj = r'(?:[\p{Ll}\-]+\s+){0,2}';

RegExp _re(String pattern) => RegExp(pattern, unicode: true);

class _Seen {
  int evidence = 0, mid = 0;

  /// Order of each mention; the first one stays first after merging.
  final at = <int>[];
  int get count => at.length;

  void absorb(_Seen o) {
    at.addAll(o.at);
    evidence += o.evidence;
    mid += o.mid;
  }
}

Map<String, _Seen> _candidates(List<String> paragraphs) {
  const token = r"\p{Lu}\p{L}*(?:['’\-]\p{L}+)*";
  const item = '(?:(?:Mr|Mrs|Ms|Mx|Dr|St)\\.|$token)';
  final run = _re('(?<![\\p{L}\\p{N}])$item(?:\\s+$item){0,3}');
  final saidBefore = _re('$_verbs\\s+\$');
  final saidAfter = _re('^\\s+$_verbs(?!\\p{L})');
  final owns = _re(
    "^['’]s\\s+$_adj(?:$_rel|eyes|face|voice|hands?|head|"
    r'mouth|hair|shoulders|lips)(?!\p{L})',
  );
  final inside = _re(r'[\p{Ll},;:]\s*$');
  final contraction = _re(r"['’](?:t|m|re|ve|ll|d)$");

  final seen = <String, _Seen>{};
  var order = 0;
  for (final text in paragraphs) {
    for (final match in run.allMatches(text)) {
      var words = match[0]!
          .split(_re(r'\s+'))
          .map(
            (w) => w.replaceAll(_re(r"['’]s$"), '').replaceAll(_re(r'\.$'), ''),
          )
          .toList();
      var skipped = words
          .takeWhile((w) => _stop.contains(w) || _adjectives.contains(w))
          .length;
      // In "Later Mr. Bennet" the name starts at the title.
      final title = words.indexWhere(_titles.contains);
      if (title > skipped && title < words.length - 1) skipped = title;
      words = words.sublist(skipped);
      final titles = words.takeWhile(_titles.contains).toList();
      words = words
          .sublist(titles.length)
          .takeWhile(
            (w) =>
                w.length > 1 && !_stop.contains(w) && !contraction.hasMatch(w),
          )
          .toList();
      if (words.isEmpty) continue;
      var name = words.join(' ');
      // "Mr. Bennet" and "Mrs. Bennet" are different people.
      if (words.length == 1 &&
          titles.isNotEmpty &&
          _family.contains(titles.last)) {
        final dot = titles.last == 'Miss' ? '' : '.';
        name = '${titles.last}$dot $name';
      }
      final before = text.substring(
        match.start < 24 ? 0 : match.start - 24,
        match.start,
      );
      final end = match.end + 40 > text.length ? text.length : match.end + 40;
      // A possessive may have been taken into the match.
      final possessive = _re(r"['’]s$").hasMatch(match[0]!);
      final after = '${possessive ? '’s' : ''}'
          '${text.substring(match.end, end)}';
      final entry = seen.putIfAbsent(name, _Seen.new)..at.add(order++);
      if (inside.hasMatch(before) || skipped > 0) entry.mid++;
      if (titles.isNotEmpty ||
          saidBefore.hasMatch(before) ||
          saidAfter.hasMatch(after) ||
          owns.hasMatch(after)) {
        entry.evidence++;
      }
    }
  }
  return seen;
}

/// Joins "Paul" with "Paul Atreides" when only one full name fits.
List<Person> _merge(Map<String, _Seen> seen, List<String> paragraphs) {
  final forms = {
    for (final name in seen.keys) name: {name},
  };
  final counts = {for (final e in seen.entries) e.key: e.value.count};
  final titled = _re(r'^(?:Mr\.|Mrs\.|Ms\.|Mx\.|Miss) (.+)$');
  final bare = seen.keys.where((k) => !k.contains(' ')).toList();
  for (final word in bare) {
    final fulls = seen.keys.where((k) {
      if (titled.hasMatch(k) || !k.contains(' ')) return false;
      final parts = k.split(' ');
      return parts.first == word || parts.last == word;
    }).toList();
    final honorific =
        seen.keys.where((k) => titled.firstMatch(k)?[1] == word).toList();
    String? target;
    var firstName = false;
    if (fulls.length == 1) {
      firstName = fulls.single.startsWith('$word ');
      final start = seen[fulls.single]!.at.first;
      // Many earlier uses of the short name suggest someone else: "Mary"
      // before "Mary King" ever turns up.
      if ((honorific.isEmpty || firstName) &&
          seen[word]!.at.where((i) => i < start).length <= 5) {
        target = fulls.single;
      }
    }
    if (target == null && honorific.isNotEmpty) {
      // "Darcy" means "Mr. Darcy" when that form clearly dominates.
      honorific.sort((a, b) => seen[b]!.count.compareTo(seen[a]!.count));
      final rest =
          honorific.skip(1).fold<int>(0, (sum, k) => sum + seen[k]!.count);
      final top = seen[honorific.first]!.count;
      if (top >= 3 * rest && top * 4 >= seen[word]!.count) {
        target = honorific.first;
      }
    }
    // "Miss Lydia" among many plain "Lydia"s is a first name, not a surname.
    final miss = 'Miss $word';
    final polite = honorific.length == 1 &&
        honorific.single == miss &&
        target != miss &&
        (firstName || seen[word]!.count >= 4 * seen[miss]!.count);
    if (polite) {
      seen[word]!.absorb(seen.remove(miss)!);
      forms[word]!.add(miss);
    }
    if (target == null) continue;
    seen[target]!.absorb(seen.remove(word)!);
    forms[target]!.addAll(forms[word]!);
  }

  // Words also written in lower case ("Will", "Hope") need more proof.
  final lower = <String, int>{};
  final plain = _re(r"(?<![\p{L}'’])\p{Ll}+");
  for (final text in paragraphs) {
    for (final m in plain.allMatches(text)) {
      lower[m[0]!] = (lower[m[0]!] ?? 0) + 1;
    }
  }

  return [
    for (final MapEntry(key: name, value: s) in seen.entries)
      if (s.count >= 3 &&
          s.evidence >= 1 &&
          s.mid >= 1 &&
          (s.evidence >= 3 || (lower[name.toLowerCase()] ?? 0) <= s.count))
        Person(
          name,
          forms[name]!.reduce((a, b) => counts[b]! > counts[a]! ? b : a),
          forms[name]!,
          s.count,
        ),
  ]..sort((a, b) => b.mentions.compareTo(a.mentions));
}

Cast scanCharacters(List<String> paragraphs) {
  final cast = Cast(_merge(_candidates(paragraphs), paragraphs));
  if (cast.people.isEmpty) return cast;
  final byAlias = {
    for (final p in cast.people)
      for (final a in p.aliases) a: p,
  };
  final aliases = byAlias.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final named = _re(
    '(?<!\\p{L})(?:${aliases.map(RegExp.escape).join('|')})'
    r'(?!\p{L})',
  );
  final sentenceEnd = _re(
    r'''(?<=[.!?…]["”’]?)(?<!(?:Mr|Mrs|Ms|Mx|Dr|St)\.)'''
    r'''\s+(?=["“‘]?\p{Lu})''',
  );

  // "Name, the ...", "Name was a ..." and "the old gardener, Name".
  final appositive = _re(r'^,\s+(?:a|an|the)\s');
  final copula = _re(r'^\s+(?:was|is)\s+(?:a|an|the)\s');
  final roleBefore = _re('(?<!\\p{L})(?:[Aa]n?|[Tt]he)\\s+$_adj$_role,?\\s+\$');
  final vocative = _re(r'["“‘,]\s*$');

  // Relationships between two names, A first and B second.
  final ownsThenName = _re("^['’]s\\s+$_adj($_rel),?\\s+\$");
  final andTheir = _re('^\\s+and\\s+(?:his|her)\\s+$_adj($_rel),?\\s+\$');
  final ofName = _re(
    '^,?\\s+(?:(?:was|is)\\s+)?(?:(?:the|a|an)\\s+)?'
    '$_adj($_rel)\\s+of\\s+\$',
  );
  final link = _re(r'^(?:,|\s+(?:was|is))\s+$');
  final ownsAfter = _re("^['’]s\\s+$_adj($_rel)(?=[,.;:!?—]|\$)");
  final not = _re(r'(?<!\p{L})(?:not|never|no)(?!\p{L})');
  final spokenTo = _re(r'''^[.!?]["”’]''');

  final together = <Person, Map<Person, int>>{};
  for (final paragraph in paragraphs) {
    final here = <Person>{};
    for (final sentence in paragraph.split(sentenceEnd)) {
      final found = named.allMatches(sentence).toList();
      final quote =
          sentence.length > 240 ? '${sentence.substring(0, 240)}…' : sentence;
      for (var i = 0; i < found.length; i++) {
        final person = byAlias[found[i][0]]!;
        here.add(person);
        final before = sentence.substring(0, found[i].start);
        final after = sentence.substring(found[i].end);
        if (person.descriptions.length < 3 &&
            !person.descriptions.contains(quote) &&
            (copula.hasMatch(after) ||
                roleBefore.hasMatch(before) ||
                appositive.hasMatch(after) && !vocative.hasMatch(before))) {
          person.descriptions.add(quote);
        }
        if (i == 0) continue;
        final first = byAlias[found[i - 1][0]]!;
        final between = sentence.substring(found[i - 1].end, found[i].start);
        if (first == person || not.hasMatch(between)) continue;
        void relate(Person who, String rel, Person to) {
          if (!who.relations.any((r) => r.to == to.fullName && r.rel == rel)) {
            who.relations.add((to: to.fullName, rel: rel, quote: quote));
          }
        }

        final direct =
            ownsThenName.firstMatch(between) ?? andTheir.firstMatch(between);
        final of = ofName.firstMatch(between);
        if (direct != null) {
          // Skips "Paul's friend, Jessica's ..." and "my friend, Paul."
          if (!after.startsWith(_re("['’]s")) &&
              !(between.contains(',') && spokenTo.hasMatch(after))) {
            relate(person, direct[1]!, first);
          }
        } else if (of != null) {
          relate(first, of[1]!, person);
        } else if (link.hasMatch(between)) {
          final rel = ownsAfter.firstMatch(after);
          if (rel != null) relate(first, rel[1]!, person);
        }
      }
    }
    for (final a in here) {
      for (final b in here) {
        if (a != b) {
          final row = together.putIfAbsent(a, () => {});
          row[b] = (row[b] ?? 0) + 1;
        }
      }
    }
  }
  for (final MapEntry(key: person, value: row) in together.entries) {
    final often = row.entries.where((e) => e.value >= 2).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    person.near = [for (final e in often.take(3)) e.key.fullName];
  }
  return cast;
}
