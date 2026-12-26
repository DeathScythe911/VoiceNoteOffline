import '../lib/trini.dart';

void main() {
  void check(bool v) {
    if (!v) throw StateError('Trini check failed');
  }

  check(
    disagreements("Ah going Debe", "Ah going day bay").single ==
        "debe  ↔  day bay",
  );
  check(disagreements("Yuh good?", "yuh good").isEmpty);
  check(suggestions("Dee Bay", "Debe", "").contains("Dee Bay => Debe"));
  check(suggestions("Arimah", "Arimah", "Arima").contains("Arimah => Arima"));
  check(
    renderWords('Allyuh coming down south or wah?', '', true) ==
        'Are you all coming down south or what?',
  );
  check(renderWords('Allyuh, doh worry.', '', false) == 'Allyuh, doh worry.');
  check(
    renderWords('Yuh coming to Dee Bay?', 'Dee Bay => Debe', false) ==
        'Yuh coming to Debe?',
  );
  check(
    renderWords('deed, dee bay, DEE.', 'dee => D\ndee bay => Debe', false) ==
        'deed, Debe, D.',
  );
  check(
    renderWords('a+b, Dee', 'a+b => Math\nDee => ABC\nABC => No', false) ==
        'Math, ABC',
  );
  check(!flagged('I will be there soon', const Duration(seconds: 3)));
  check(flagged('go go go', const Duration(seconds: 2)));
  check(flagged('[inaudible]', const Duration(seconds: 1)));
  check(hintText('Jane', 'Dee Bay => Debe', true).startsWith('Jane, Debe'));
  check(!hintText('', '', false).contains('Trinidad'));
}
