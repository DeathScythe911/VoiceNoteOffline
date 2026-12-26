import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as s;

const accentoHash =
    '39018d6ca8e61d40b53fbf1541f0e63756de54f3677c8364a9701903fa5a8779';
const files = {
  'encoder.int8.onnx': (
    652282309,
    '928beda4b0aeebed5f577a60d7047a798228073fc3d32782ed3e7526f5760353',
  ),
  'joiner.int8.onnx': (
    1739080,
    '77a29f3e5ac7d37074e0af465391b80f314015d5b97f0f90c6c7767f1d56f428',
  ),
  'tokens.txt': (
    9384,
    'ec182b70dd42113aff6c5372c75cac58c952443eb22322f57bbd7f53977d497d',
  ),
  'decoder.int8.onnx': (
    7257753,
    '4d097bae3bac5c96018d5293ba39f1b657296102b142affda40378f38b020f41',
  ),
};
Future<void> verifyPack(File file, String hash) async {
  if ((await sha256.bind(file.openRead()).first).toString() != hash)
    throw const FormatException('Model checksum mismatch');
}

Future<bool> ready(String dir) async {
  for (final f in files.entries) {
    final dest = File('$dir/${f.key}');
    if (!await dest.exists() || await dest.length() != f.value.$1) return false;
  }
  return true;
}

Future<void> downloadPack(String dir, void Function(int) progress) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
  int bytes = 0;
  final total = files.values.fold<int>(0, (a, b) => a + b.$1);
  try {
    await Directory(dir).create(recursive: true);
    for (final f in files.entries) {
      final dest = File('$dir/${f.key}');
      if (await dest.exists() && await dest.length() == f.value.$1) {
        try {
          await verifyPack(dest, f.value.$2);
          bytes += f.value.$1;
          continue;
        } on FormatException {
          await dest.delete();
        }
      }
      final tmp = File('${dest.path}.part');
      try {
        final req = await client.getUrl(
          Uri.parse(
            'https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8/resolve/main/${f.key}',
          ),
        );
        final response = await req.close().timeout(const Duration(seconds: 60));
        if (response.statusCode != 200)
          throw HttpException('Model server returned ${response.statusCode}');
        await response
            .timeout(const Duration(seconds: 60))
            .map((chunk) {
              bytes += chunk.length;
              if (bytes > total)
                throw const FormatException('Unexpected file size');
              progress(bytes * 100 ~/ total);
              return chunk;
            })
            .pipe(tmp.openWrite());
        await verifyPack(tmp, f.value.$2);
        await tmp.rename(dest.path);
      } finally {
        if (await tmp.exists()) await tmp.delete();
      }
    }
  } finally {
    client.close(force: true);
  }
}

Future<String> secondPass(String dir, String wav) => Isolate.run(() {
  s.initBindings();
  final audio = s.readWave(wav);
  final model = s.OfflineRecognizer(
    s.OfflineRecognizerConfig(
      model: s.OfflineModelConfig(
        transducer: s.OfflineTransducerModelConfig(
          encoder: '$dir/encoder.int8.onnx',
          decoder: '$dir/decoder.int8.onnx',
          joiner: '$dir/joiner.int8.onnx',
        ),
        tokens: '$dir/tokens.txt',
        modelType: 'nemo_transducer',
        numThreads: 3,
        debug: false,
      ),
    ),
  );
  try {
    final results = <String>[];
    final samples = audio.samples;
    for (int start = 0; start < samples.length;) {
      int end = min(start + 400000, samples.length);
      if (end < samples.length) {
        double best = double.infinity;
        for (int p = end - 64000; p < start + 400000; p += 800) {
          double energy = 0;
          for (int i = p; i < p + 800; i++) {
            energy += samples[i].abs();
          }
          if (energy < best) {
            best = energy;
            end = p + 400;
          }
        }
      }
      final stream = model.createStream();
      try {
        stream.acceptWaveform(
          samples: Float32List.sublistView(samples, start, end),
          sampleRate: 16000,
        );
        model.decode(stream);
        results.add(model.getResult(stream).text.trim());
      } finally {
        stream.free();
      }
      start = end;
    }
    return results.join(' ').trim();
  } finally {
    model.free();
  }
});
Future<void> enhance(String file, String wav, String output) => Isolate.run(() {
  s.initBindings();
  final audio = s.readWave(wav);
  final model = s.OfflineSpeechDenoiser(
    s.OfflineSpeechDenoiserConfig(
      model: s.OfflineSpeechDenoiserModelConfig(
        gtcrn: s.OfflineSpeechDenoiserGtcrnModelConfig(model: file),
        debug: false,
      ),
    ),
  );
  try {
    final x = model.run(samples: audio.samples, sampleRate: 16000);
    if (!s.writeWave(
      filename: output,
      samples: x.samples,
      sampleRate: x.sampleRate,
    ))
      throw Exception('Cannot save filtered audio');
  } finally {
    model.free();
  }
});
Future<String> labelSpeakers(
  String dir,
  String wav,
  List<(double, double, String)> lines,
) => Isolate.run(() {
  s.initBindings();
  final audio = s.readWave(wav);
  final model = s.OfflineSpeakerDiarization(
    s.OfflineSpeakerDiarizationConfig(
      segmentation: s.OfflineSpeakerSegmentationModelConfig(
        pyannote: s.OfflineSpeakerSegmentationPyannoteModelConfig(
          model: '$dir/segment.onnx',
        ),
        debug: false,
      ),
      embedding: s.SpeakerEmbeddingExtractorConfig(
        model: '$dir/speaker.onnx',
        debug: false,
      ),
      clustering: const s.FastClusteringConfig(),
    ),
  );
  try {
    final turns = model.process(samples: audio.samples);
    if (turns.isEmpty) return '';
    final names = <int, int>{};
    return lines
        .map((line) {
          final times = <int, double>{};
          for (final t in turns) {
            final overlap = min(t.end, line.$2) - max(t.start, line.$1);
            if (overlap > 0)
              times[t.speaker] = (times[t.speaker] ?? 0) + overlap;
          }
          final id = times.isEmpty
              ? '?'
              : names.putIfAbsent(
                  times.keys.reduce((a, b) => times[a]! >= times[b]! ? a : b),
                  () => names.length + 1,
                );
          return 'Speaker $id  ·  ${line.$3.trim()}';
        })
        .join('\n\n');
  } finally {
    model.free();
  }
});
