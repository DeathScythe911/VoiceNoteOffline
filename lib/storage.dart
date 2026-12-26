import 'dart:io';

Future<void> discard(File? f) async {
  if (f == null) return;
  try {
    await f.delete();
  } on FileSystemException {
    // The OS can clear cache files before the app does.
  }
}

Future<bool> looksLikeModel(File file, int minimum) async {
  if (!await file.exists() || await file.length() < minimum) return false;
  final header = await file.open();
  try {
    return String.fromCharCodes(await header.read(4)) == 'lmgg';
  } finally {
    await header.close();
  }
}

Future<void> install(
  Stream<List<int>> data,
  File target,
  int minimum, {
  int? expected,
}) async {
  await target.parent.create(recursive: true);
  final temp = File('${target.path}.part');
  try {
    await data.pipe(temp.openWrite());
    if ((expected != null && await temp.length() != expected) ||
        !await looksLikeModel(temp, minimum)) {
      throw const FormatException('Invalid or incomplete Whisper model.');
    }
    await temp.rename(target.path);
  } finally {
    await discard(temp);
  }
}
