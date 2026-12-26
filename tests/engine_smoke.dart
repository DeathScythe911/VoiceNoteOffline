import '../lib/engines.dart';

Future<void> main() async {
  final label = await labelSpeakers(".", "cleaned.wav", [(0.0, 11.0, "test")]);
  if (!label.contains("Speaker 1")) throw Exception("Missing label");
  await enhance('denoise.onnx', 'cleaned.wav', 'filter.wav');
  final text = await secondPass('parakeet', 'filter.wav');
  if (!text.toLowerCase().contains('country'))
    throw Exception('Recognition failed');
}
