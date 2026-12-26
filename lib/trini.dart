/// Local text rules. Keep the raw transcript available alongside every edit.
const islandContext =
    'Trinidad and Tobago. Allyuh coming down south or wah? Doh worry, ah cyah stay. '
    'Ent we hadda lime later? Meh, yuh, dem, dey, nah, steups, vex, doubles, pholourie, '
    'chow, roti, maxi taxi, fete, soca, panyard, Savannah. Chaguanas, Debe, Penal, '
    'Tunapuna, Arima, UWI, St Augustine, Mount Hope, San Fernando, Port of Spain, '
    'Maracas, Point Fortin, Couva, Sangre Grande, Scarborough, Crown Point.';

Map<String, String> entries(String input) {
  final result = <String, String>{};
  for (final line in input.split('\n')) {
    final parts = line.split('=>').map((s) => s.trim()).toList();
    if (parts.length == 2 && parts.first.isNotEmpty && parts.last.isNotEmpty) {
      result[parts.first.toLowerCase()] = parts.last;
    }
  }
  return result;
}

String hintText(String hints, String personal, bool trini) {
  final parts = [
    hints.trim(),
    ...entries(personal).values,
  ].where((s) => s.isNotEmpty).join(', ');
  return [
    String.fromCharCodes(parts.runes.take(240)),
    if (trini) islandContext,
  ].where((s) => s.isNotEmpty).join('. ');
}

const standardTerms = {
  'allyuh coming': 'are you all coming',
  'allyuh going': 'are you all going',
  'wah happen': 'what happened',
  'wah happening': 'what is happening',
  'weh yuh going': 'where are you going',
  'how yuh going': 'how are you',
  'or wah': 'or what',
  'ah cyah': "I can't",
  'ah hadda': 'I have to',
  'ah doh': "I don't",
  'ah going': "I'm going",
  'doh worry': "don't worry",
  'allyuh': 'you all',
  'all yuh': 'you all',
  'hadda': 'have to',
  'cyah': "can't",
  'yuh': 'you',
  'dem': 'them',
  'ting': 'thing',
  'tings': 'things',
  'doh': "don't",
  'steups': '[sucks teeth]',
};

String substitute(
  String text,
  Map<String, String> dictionary, {
  bool matchCase = false,
}) {
  if (dictionary.isEmpty) return text;
  final keys = dictionary.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final pattern = RegExp(
    r"(?<![\p{L}\p{N}_])(?:" +
        keys.map(RegExp.escape).join('|') +
        r")(?![\p{L}\p{N}_])",
    unicode: true,
    caseSensitive: false,
  );
  return text.replaceAllMapped(pattern, (m) {
    final word = m[0]!;
    final value = dictionary[word.toLowerCase()] ?? word;
    return matchCase && word[0] != word[0].toLowerCase()
        ? value[0].toUpperCase() + value.substring(1)
        : value;
  });
}

String renderWords(String raw, String personal, bool standard) {
  final mapped = substitute(raw, entries(personal));
  return standard ? substitute(mapped, standardTerms, matchCase: true) : mapped;
}

bool flagged(String text, Duration span) {
  final words = text.trim().split(RegExp(r'\s+'));
  return RegExp(
        r'\[(?:inaudible|unintelligible|blank_audio)\]|\(inaudible\)|\b(\w+(?: \w+){0,2})(?: \1){2,}\b',
        caseSensitive: false,
      ).hasMatch(text) ||
      (span.inSeconds >= 6 && words.length <= 2) ||
      (span.inMilliseconds >= 1000 &&
          words.length * 1000 > span.inMilliseconds * 6);
}

String soundKey(String word) {
  final clean = word.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
  if (clean.isEmpty) return '';
  var key = clean[0];
  const codes = '01230120022455012623010202';
  var last = codes[clean.codeUnitAt(0) - 97];
  for (final c in clean.codeUnits.skip(1)) {
    final digit = codes[c - 97];
    if (digit != '0' && digit != last) key += digit;
    last = digit;
  }
  return key;
}

List<String> suggestions(String raw, String edited, String vocab) {
  final words = RegExp(r"[a-zA-Z']+");
  List<String> split(String text) =>
      words.allMatches(text).map((m) => m[0]!).toList();
  final a = split(raw), b = split(edited);
  final found = <String>{};
  if (a.length == b.length) {
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) found.add('${a[i]} => ${b[i]}');
    }
  } else {
    int i = 0, x = a.length, y = b.length;
    while (i < x && i < y && a[i] == b[i]) {
      i++;
    }
    while (x > i && y > i && a[x - 1] == b[y - 1]) {
      x--;
      y--;
    }
    if (x > i && y > i && x - i <= 5 && y - i <= 5)
      found.add("${a.sublist(i, x).join(' ')} => ${b.sublist(i, y).join(' ')}");
  }
  final hints = {
    for (final word in split(vocab))
      if (word.length >= 4) soundKey(word): word,
  };
  for (final word in a) {
    final match = hints[soundKey(word)];
    if (word.length >= 4 &&
        match != null &&
        match.toLowerCase() != word.toLowerCase())
      found.add('$word => $match');
  }
  return found.take(12).toList();
}

List<String> disagreements(String original, String other) {
  final tokens = RegExp(r"[a-z0-9']+");
  List<String> split(String input) =>
      tokens.allMatches(input.toLowerCase()).map((m) => m[0]!).toList();
  final a = split(original), b = split(other);
  final result = <String>[];
  int i = 0, j = 0;
  while ((i < a.length || j < b.length) && result.length < 50) {
    if (i < a.length && j < b.length && a[i] == b[j]) {
      i++;
      j++;
      continue;
    }
    int x = (a.length - i).clamp(0, 8), y = (b.length - j).clamp(0, 8);
    for (int u = 0; u <= 8 && i + u < a.length; u++) {
      for (int v = 0; v <= 8 && j + v < b.length; v++) {
        if (u + v < x + y && a[i + u] == b[j + v]) {
          x = u;
          y = v;
        }
      }
    }
    String part(List<String> list, int start, int count) =>
        count == 0 ? '…' : list.sublist(start, start + count).join(' ');
    result.add('${part(a, i, x)}  ↔  ${part(b, j, y)}');
    i += x;
    j += y;
  }
  return result;
}
