import 'dart:io';
import '../lib/storage.dart';

Future<void> main() async {
  final dir = await Directory.systemTemp.createTemp('voice-note-test');
  final target = File('${dir.path}/model.bin');
  try {
    final valid = 'lmgg123456'.codeUnits;
    await install(
      Stream.fromIterable([valid.take(3).toList(), valid.skip(3).toList()]),
      target,
      8,
      expected: 10,
    );
    if (!await looksLikeModel(target, 10)) throw StateError('Missing model');
    for (final sample in ['lmgg', 'html123456', 'lmgg12345']) {
      try {
        await install(Stream.value(sample.codeUnits), target, 8, expected: 10);
        throw StateError('Accepted invalid model');
      } on FormatException {
        if (await target.readAsString() != 'lmgg123456')
          throw StateError('Lost original');
        if (await File('${target.path}.part').exists())
          throw StateError('Partial not cleaned');
      }
    }
    await discard(target);
    await discard(target);
    if (await target.exists()) throw StateError('Cleanup failed');
    stdout.writeln('Storage checks passed');
  } finally {
    await dir.delete(recursive: true);
  }
}
