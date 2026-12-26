import 'dart:io';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'storage.dart';

Future<bool> makeClip(
  String input,
  String output, {
  bool clean = false,
  Duration? start,
  Duration? end,
}) async {
  try {
    final task = await FFmpegKit.executeWithArguments([
      '-nostdin',
      '-y',
      '-i',
      input,
      if (start != null && end != null) ...[
        '-ss',
        (start.inMilliseconds / 1000).toString(),
        '-t',
        ((end - start).inMilliseconds / 1000).toString(),
      ],
      '-vn',
      '-ac',
      '1',
      '-ar',
      '16000',
      if (clean) ...[
        '-af',
        'highpass=f=75,afftdn=nr=6:nf=-45,dynaudnorm=f=150:g=7:p=0.92:m=5:b=1',
      ],
      '-c:a',
      'pcm_s16le',
      output,
    ]);
    if (ReturnCode.isSuccess(await task.getReturnCode()) &&
        await File(output).length() > 44)
      return true;
  } catch (_) {
    /* Use original audio if conversion fails. */
  }
  await discard(File(output));
  return false;
}
