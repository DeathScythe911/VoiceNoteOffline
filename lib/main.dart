import 'dart:async';
import 'storage.dart';
import 'engines.dart';
import 'trini.dart';
import 'voice_audio.dart';
import 'wave.dart';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:share_plus/share_plus.dart';
import 'package:whisper_ggml/whisper_ggml.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const VoiceNoteApp());
}

class VoiceNoteApp extends StatelessWidget {
  const VoiceNoteApp({super.key, this.preview = false});
  final bool preview;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFFC8B6FF);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'VoiceNote Offline',
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'DM Sans',
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF101016),
        colorScheme: ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
          surface: const Color(0xFF191921),
        ),
        cardTheme: const CardThemeData(
          color: Color(0xFF191921),
          elevation: 0,
          margin: EdgeInsets.zero,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF20202C),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      home: TranscriptionScreen(preview: preview),
    );
  }
}

class TranscriptionScreen extends StatefulWidget {
  const TranscriptionScreen({super.key, this.preview = false});
  final bool preview;

  @override
  State<TranscriptionScreen> createState() => _TranscriptionScreenState();
}

class _TranscriptionScreenState extends State<TranscriptionScreen>
    with WidgetsBindingObserver {
  bool _filter = true;
  bool _checking = false;
  Timer? _idle;
  bool _cold = false;
  Future<void> _released = Future.value();

  void _release() {
    _idle?.cancel();
    _cold = true;
    _released = _whisper.releaseModel().catchError((Object _) {});
  }

  @override
  void didHaveMemoryPressure() => _release();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _idle?.isActive == true) {
      _idle?.cancel();
      _idle = Timer(const Duration(seconds: 20), _release);
    }
  }

  Future<String> _speechModel() async {
    final file = File(
      path.join((await getApplicationSupportDirectory()).path, 'voice-v6.bin'),
    );
    if (!await looksLikeModel(file, 885098)) {
      final data = await rootBundle.load('assets/models/voice-v6.bin');
      await install(
        Stream.value(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        ),
        file,
        885098,
      );
    }
    return file.path;
  }

  int get _minimum => switch (_modelSize) {
    'pro' || 'max' => 524016715,
    'compact' => 190085487,
    'tiny' => 77691713,
    'small' => 487601967,
    'medium' => 1533763059,
    'large' => 3095033483,
    _ => 147951465,
  };

  static const _accent = Color(0xFFC8B6FF);
  static const _supportedAudioExtensions = <String>{
    '.opus',
    '.ogg',
    '.oga',
    '.m4a',
    '.mp3',
    '.wav',
    '.aac',
    '.amr',
    '.3gp',
    '.mp4',
    '.flac',
    '.webm',
  };
  static const _onlineAudioExtensions = <String>{
    '.opus',
    '.ogg',
    '.oga',
    '.m4a',
    '.mp3',
    '.wav',
    '.mp4',
    '.flac',
    '.webm',
  };

  final WhisperController _whisper = WhisperController();
  final TextEditingController _text = TextEditingController();
  final TextEditingController _apiKey = TextEditingController();
  final TextEditingController _vocabulary = TextEditingController();
  StreamSubscription<List<SharedMediaFile>>? _shareSubscription;

  File? _audio;
  String _displayName = '';
  String _mode = 'offline';
  String _modelSize = 'base';
  String _onlineModel = 'whisper-large-v3-turbo';
  String _language = 'auto';
  bool _modelReady = false;
  bool _busy = false;
  bool _allowUpload = false;
  bool _triniHints = false;
  bool _showKey = false;
  int _progress = 0;
  String _status = '';

  WhisperModel get _model => switch (_modelSize) {
    'tiny' => WhisperModel.tiny,
    'small' || 'compact' => WhisperModel.small,
    'medium' => WhisperModel.medium,
    'pro' || 'max' || 'large' => WhisperModel.large,
    _ => WhisperModel.base,
  };

  bool get _pro => _modelSize == 'pro' || _modelSize == 'max';
  bool _neural = false, _speakers = false, _hasAccent = false;
  String _other = '',
      _labels = '',
      _nextLabels = '',
      _nextOther = '',
      _baseline = '';
  String get _modelFile => _pro
      ? 'accento-q4.bin'
      : _modelSize == 'compact'
      ? _qName
      : _modelSize == 'large'
      ? 'ggml-large-v3.bin'
      : 'ggml-$_modelSize.bin';

  final _rules = TextEditingController();
  bool _standard = false, _clean = true, _retry = true;
  bool _saving = false;
  String _raw = '', _alternative = '';
  String _savedHints = '', _savedRules = '';
  bool get _trini =>
      (_local && _pro) ||
      _triniHints && (_language == 'en' || _language == 'auto');
  String get _prompt =>
      hintText(_vocabulary.text, _local && _trini ? _rules.text : '', _trini);
  Future<File> _preferences() async => File(
    path.join((await getApplicationSupportDirectory()).path, 'trini.json'),
  );
  Future<void> _loadPreferences() async {
    try {
      final file = await _preferences();
      if (!await file.exists()) return;
      final prefs =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      if (!mounted || _busy || _settings) return;
      setState(() {
        _triniHints = prefs['enabled'] == true;
        _neural = prefs['neural'] == true;
        _speakers = prefs['speakers'] == true;
        _clean = prefs['clean'] != false;
        _retry = prefs['retry'] != false;
        _standard = prefs['standard'] == true;
        _savedHints = _vocabulary.text = prefs['words'] as String? ?? '';
        _savedRules = _rules.text = prefs['rules'] as String? ?? '';
      });
    } catch (_) {
      if (mounted) _showError('Could not load saved vocabulary.');
    }
  }

  Future<void> _savePreferences() async {
    if (_saving) return;
    if (_rules.text
        .split('\n')
        .any((line) => line.trim().isNotEmpty && entries(line).isEmpty)) {
      _showError('Use one correction per line, such as Dee Bay => Debe.');
      return;
    }
    final words = _vocabulary.text, rules = _rules.text;
    if (widget.preview) {
      _back();
      return;
    }
    setState(() => _saving = true);
    try {
      final file = await _preferences();
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'words': words,
          'rules': rules,
          'enabled': _triniHints,
          'clean': _clean,
          'neural': _neural,
          'speakers': _speakers,
          'retry': _retry,
          'standard': _standard,
        }),
        flush: true,
      );
      await tmp.rename(file.path);
      _savedHints = words;
      _savedRules = rules;
      if (mounted && _settings) _back();
    } catch (_) {
      if (mounted) _showError('Unable to save settings on this phone.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static const _qName = 'ggml-small-q5_1.bin';
  Future<String> _qPath() async =>
      path.join(await WhisperController.getModelDir(), _qName);
  Future<String> _location(WhisperModel selected) => _pro
      ? _assetPath(_modelFile)
      : _modelSize == 'compact'
      ? _qPath()
      : _whisper.getPath(selected);

  Future<String> _assetPath(String name) async =>
      path.join(await WhisperController.getModelDir(), name);
  Future<String> _asset(String name) async {
    final file = File(await _assetPath(name));
    if (!await file.exists()) {
      final bytes = await rootBundle.load('assets/models/$name');
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        flush: true,
      );
      await tmp.rename(file.path);
    }
    return file.path;
  }

  Future<String> _localText() async {
    _idle?.cancel();
    await _released;
    _cold = false;
    final warm = ['tiny', 'base', 'small', 'compact'].contains(_modelSize);
    final source = _audio!.path;
    final cleanPath = '$source.clean.wav';
    final retryPath = '$source.retry.wav';
    var input = source;
    final filtered = '$source.gt.wav';
    final prompt = _prompt;
    final lang = _trini ? 'en' : _language;
    final engine = Whisper(model: _model);
    try {
      final vad = _filter ? await _speechModel() : null;
      if (_neural || _speakers || _modelSize == 'max') {
        if (!await makeClip(
          source,
          cleanPath,
          clean: !_neural && _trini && _clean,
        ))
          throw const FormatException('Unable to prepare audio');
        input = cleanPath;
        if (await File(cleanPath).length() > 32000 * 1800)
          throw const FormatException(
            'Use a clip under 30 minutes for advanced tools.',
          );
        if (_neural) {
          try {
            await enhance(await _asset('denoise.onnx'), cleanPath, filtered);
            input = filtered;
          } catch (_) {
            _extra += ' Noise removal unavailable.';
          }
        }
      } else if (_trini && _clean) {
        if (mounted)
          setState(
            () => _status = 'Balancing speech and reducing background noise…',
          );
        if (await makeClip(source, cleanPath, clean: true))
          input = cleanPath;
        else
          _extra = ' Used original audio because cleanup was unavailable.';
      }
      if (mounted) setState(() => _status = 'Transcribing on this device…');
      final result = await engine.transcribe(
        modelPath: await _location(_model),
        transcribeRequest: TranscribeRequest(
          audio: input,
          language: lang,
          initialPrompt: prompt.isEmpty ? null : prompt,
          noContext: true,
          maxContext: 64,
          isNoTimestamps: !(_speakers || (_trini && _retry)),
          suppressNonSpeechTokens: true,
          keepModelLoaded: warm,
          vadModelPath: vad,
          vadSpeechPadMs: vad == null ? null : 300,
        ),
        onProgress: (percent) {
          if (mounted && _busy && percent > _progress)
            setState(() => _progress = percent.clamp(0, 100));
        },
      );
      final original = result.text.trim();
      final parts = result.segments ?? const <WhisperTranscribeSegment>[];
      final dir = await WhisperController.getModelDir();
      if (_modelSize == 'max' && original.isNotEmpty) {
        if (mounted)
          setState(() {
            _status = 'Comparing with Parakeet…';
            _progress = 0;
          });
        try {
          await _whisper.releaseModel();
          _nextOther = await secondPass(dir, input);
          if (_nextOther.isEmpty) _extra += ' Parakeet found no speech.';
        } catch (_) {
          _extra += ' Parakeet unavailable. Kept Accento.';
        }
      }
      if (_speakers && parts.isNotEmpty) {
        try {
          await _asset('segment.onnx');
          await _asset('speaker.onnx');
          _nextLabels = await labelSpeakers(dir, cleanPath, [
            for (final p in parts)
              (
                p.fromTs.inMilliseconds / 1000,
                p.toTs.inMilliseconds / 1000,
                p.text,
              ),
          ]);
        } catch (_) {
          _extra += ' Speaker estimates unavailable.';
        }
      }
      if (!_trini ||
          !_retry ||
          !['tiny', 'base'].contains(_modelSize) ||
          parts.isEmpty ||
          original.isEmpty)
        return original;
      final candidates = [
        for (var i = 0; i < parts.length; i++)
          if (parts[i].toTs > parts[i].fromTs &&
              parts[i].toTs - parts[i].fromTs <= const Duration(seconds: 30) &&
              flagged(parts[i].text, parts[i].toTs - parts[i].fromTs))
            i,
      ].take(3);
      if (candidates.isEmpty) return original;
      try {
        if (mounted)
          setState(() {
            _status = 'Checking unclear sections with Small…';
            _progress = 0;
          });
        await _whisper.releaseModel();
        final q = File(await _qPath());
        if (!await looksLikeModel(q, 190085487)) {
          final data = await rootBundle.load('assets/models/$_qName');
          await install(
            Stream.value(
              data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            ),
            q,
            190085487,
            expected: 190085487,
          );
        }
        final texts = parts.map((p) => p.text).toList();
        var changed = false;
        for (final i in candidates) {
          final p = parts[i];
          if (!await makeClip(source, retryPath, start: p.fromTs, end: p.toTs))
            continue;
          final pass = await const Whisper(model: WhisperModel.small)
              .transcribe(
                modelPath: q.path,
                transcribeRequest: TranscribeRequest(
                  audio: retryPath,
                  language: 'en',
                  initialPrompt: prompt,
                  noContext: true,
                  isNoTimestamps: true,
                  suppressNonSpeechTokens: true,
                  keepModelLoaded: true,
                ),
              );
          final next = pass.text.trim();
          if (next.isNotEmpty &&
              next != p.text.trim() &&
              !flagged(next, p.toTs - p.fromTs)) {
            texts[i] = ' $next';
            changed = true;
          }
        }
        if (changed) {
          _pending = texts.join().trim();
          _extra += ' Alternative available for review.';
        }
      } catch (_) {
        _extra += ' Kept the first pass because the retry was unavailable.';
      }
      return original;
    } finally {
      for (final f in [
        filtered,
        '$filtered.wav',
        cleanPath,
        '$cleanPath.wav',
        retryPath,
        '$retryPath.wav',
        '$source.wav',
      ]) {
        await discard(File(f));
      }
      if (warm) {
        if (!mounted || _cold) {
          _release();
        } else {
          _idle = Timer(const Duration(seconds: 60), _release);
        }
      }
    }
  }

  String _pending = '', _extra = '';
  Future<void> _learn() async {
    final choices = suggestions(
      _baseline,
      _text.text,
      '${_vocabulary.text}, Chaguanas, Debe, Penal, Tunapuna, Arima, Maracas, Couva, Scarborough',
    );
    if (choices.isEmpty) {
      _showError('Edit a word or short phrase first, then tap Learn.');
      return;
    }
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(
            title: Text('Remember one correction'),
            subtitle: Text(
              'Edits and similar-sounding names. Tap to save a rule on this phone for future Trini transcripts.',
            ),
          ),
          for (final c in choices)
            ListTile(title: Text(c), onTap: () => Navigator.pop(ctx, c)),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    _rules.text = '${_rules.text.trim()}\n$choice'.trim();
    await _savePreferences();
    if (mounted && _rules.text == _savedRules)
      setState(() => _status = 'Saved • $choice');
  }

  Future<void> _compare() async {
    final versions = {
      'Original': _raw,
      if (_other.isNotEmpty) 'Parakeet': _other,
      if (_labels.isNotEmpty) 'Estimated speakers': _labels,
      'Dialect': renderWords(_raw, _rules.text, false),
      'Standard English': renderWords(_raw, _rules.text, true),
      if (_alternative.isNotEmpty) 'Small retry': _alternative,
    };
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: _panel,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Compare versions',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const Text('Using a version replaces your current edits.'),
              if (_other.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Text(
                  'Words to review • Accento ↔ Parakeet',
                  style: TextStyle(color: _accent),
                ),
                const Text(
                  'Disagreements are clues, not confidence scores. Showing up to 50.',
                ),
                SelectableText(disagreements(_raw, _other).join('\n')),
              ],
              for (final item in versions.entries) ...[
                const Divider(height: 30),
                Text(
                  item.key,
                  style: const TextStyle(
                    color: _accent,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                SelectableText(item.value),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, item.value),
                  child: const Text('Use this version'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (choice != null && mounted && !_busy && _raw == versions['Original'])
      setState(() => _text.text = _baseline = choice);
  }

  @override
  void initState() {
    super.initState();

    if (widget.preview) {
      _modelReady = true;
      return;
    }
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadPreferences());
    _shareSubscription = ReceiveSharingIntent.instance.getMediaStream().listen(
      (files) {
        if (files.isNotEmpty) unawaited(_acceptSharedAudio(files));
      },
      onError: (Object error) =>
          _showError('Unable to receive shared audio: $error'),
    );
    unawaited(_loadInitialShare());
    unawaited(_refreshModel());
  }

  Future<void> _loadInitialShare() async {
    try {
      final files = await ReceiveSharingIntent.instance.getInitialMedia();
      if (files.isNotEmpty) await _acceptSharedAudio(files);
    } catch (error) {
      _showError('Unable to open WhatsApp audio: $error');
    } finally {
      ReceiveSharingIntent.instance.reset();
    }
  }

  Future<void> _acceptSharedAudio(List<SharedMediaFile> files) async {
    for (final item in files) {
      final incoming = item.path;
      final extension = path.extension(incoming).toLowerCase();
      if (incoming.isNotEmpty &&
          (_supportedAudioExtensions.contains(extension) ||
              (item.type == SharedMediaType.file && extension.isEmpty))) {
        await _importAudio(incoming);
        return;
      }
    }
    _showError('Share an audio file from WhatsApp, not a link or text.');
  }

  Future<void> _pickAudio() async {
    if (_busy) return;
    try {
      final choice = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: false,
        withData: false,
      );
      if (choice == null || choice.files.isEmpty) return;
      final selected = choice.files.single;
      if (selected.path == null) {
        _showError('Could not read that file. Save it locally first.');
        return;
      }
      await _importAudio(selected.path!, name: selected.name);
    } catch (error) {
      _showError('Could not open audio: $error');
    }
  }

  Future<void> _importAudio(String source, {String? name}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = 'Opening audio locally…';
    });
    try {
      final sourcePath = source.startsWith('file://')
          ? Uri.parse(source).toFilePath()
          : source;
      if (sourcePath.startsWith('content://')) {
        throw const FormatException(
          'The sharing app supplied a content URI. Save audio to Files, '
          'then use Pick audio.',
        );
      }
      final original = File(sourcePath);
      if (!await original.exists()) {
        throw const FileSystemException('Shared audio is not accessible.');
      }
      final temp = await getTemporaryDirectory();
      final ext = path.extension(name ?? sourcePath).toLowerCase();
      final safeExt = RegExp(r'^\.[a-z0-9]{1,7}$').hasMatch(ext)
          ? ext
          : '.audio';
      final copyPath = path.join(
        temp.path,
        'voicenote_${DateTime.now().microsecondsSinceEpoch}$safeExt',
      );
      final copy = await original.copy(copyPath);
      if (!mounted) {
        await discard(copy);
        return;
      }
      unawaited(discard(_audio));
      _allowUpload = false;
      setState(() {
        _settings = false;
        _expanded = false;
        _audio = copy;
        _displayName = name ?? path.basename(sourcePath);
        _text.clear();
        _other = _labels = _raw = '';
        _alternative = '';
        _progress = 0;
        _status = _mode == 'offline'
            ? 'Audio ready. Transcription will stay on your phone.'
            : 'Audio ready. Online upload requires your permission.';
      });
    } catch (error) {
      _showError('Could not import audio: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _copyBundledModelIfPresent(
    WhisperModel selected,
    String fileName,
  ) async {
    final destination = File(await _location(selected));
    if (await looksLikeModel(destination, _minimum)) return true;

    try {
      final bytes = await rootBundle.load('assets/models/$fileName');
      await install(
        Stream.value(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        ),
        destination,
        _minimum,
        expected: bytes.lengthInBytes,
      );
      return true;
    } on FlutterError {
      return false;
    }
  }

  Future<void> _refreshModel() async {
    final selected = _model;
    final name = _modelFile;
    setState(() => _checking = true);
    try {
      _hasAccent =
          _pro && await looksLikeModel(File(await _assetPath(name)), _minimum);
      final installed = _pro
          ? _hasAccent &&
                (_modelSize != 'max' ||
                    await ready(await WhisperController.getModelDir()))
          : await _copyBundledModelIfPresent(selected, name);
      if (!mounted || selected != _model) return;
      setState(() => _modelReady = installed);
    } catch (error) {
      if (!mounted) return;
      setState(() => _modelReady = false);
      _showError('Could not check offline model: $error');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _downloadFreeModel() async {
    if (_busy || _modelReady || _checking) return;
    final selected = _model;
    setState(() {
      _busy = true;
      _progress = 0;
      _status = 'Downloading model. Use Wi-Fi and keep enough free storage…';
    });
    try {
      if (_pro) {
        await downloadPack(await WhisperController.getModelDir(), (percent) {
          if (mounted && percent != _progress)
            setState(() => _progress = percent);
        });
        if (mounted)
          setState(() {
            _modelReady = true;
            _status = 'Both engines ready offline.';
          });
        return;
      }
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 25);
      try {
        final response = await (await client.getUrl(
          _modelSize == 'compact'
              ? selected.modelUri.resolve(_qName)
              : selected.modelUri,
        )).close().timeout(const Duration(seconds: 40));
        if (response.statusCode != 200)
          throw HttpException('HTTP ${response.statusCode}');
        final total = response.contentLength;
        int received = 0;
        await install(
          response.timeout(const Duration(seconds: 45)).map((chunk) {
            received += chunk.length;
            final percent = total > 0 ? received * 100 ~/ total : 0;
            if (mounted && percent != _progress)
              setState(() => _progress = percent);
            return chunk;
          }),
          File(await _location(selected)),
          _minimum,
          expected: total > 0 ? total : null,
        );
      } finally {
        client.close(force: true);
      }
      if (!mounted) return;
      setState(() {
        _modelReady = true;
        _status = 'Offline model installed. Audio stays on your phone.';
      });
    } catch (error) {
      _showError('Model download failed. Try Wi-Fi or import a model: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importModel() async {
    if (_busy) return;
    try {
      final selection = await FilePicker.platform.pickFiles(type: FileType.any);
      if (selection == null || selection.files.isEmpty) return;
      final chosen = selection.files.single;
      if (chosen.path == null) {
        throw const FileSystemException('No local model path.');
      }
      if (!_pro && chosen.name.toLowerCase() != _modelFile) {
        throw FormatException('Select $_modelFile from whisper.cpp.');
      }
      setState(() {
        _busy = true;
        _status = 'Importing model from local storage…';
      });
      final source = File(chosen.path!);
      if (!await source.exists() || await source.length() < 1000000) {
        throw const FormatException('The model file appears incomplete.');
      }
      if (_pro) await verifyPack(source, accentoHash);
      final target = File(await _location(_model));
      await target.parent.create(recursive: true);
      await install(
        source.openRead(),
        target,
        _minimum,
        expected: await source.length(),
      );
      if (!mounted) return;
      setState(() {
        _hasAccent = _pro;
        _modelReady = _modelSize != 'max';
        _status = 'Offline model imported.';
      });
    } catch (error) {
      _showError('Could not import model: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String> _transcribeOnline(File audio) async {
    final key = _apiKey.text.trim();
    if (key.isEmpty) {
      throw const FormatException('Enter your free Groq API key first.');
    }
    if (!_allowUpload) {
      throw const FormatException('Allow this audio to be uploaded first.');
    }
    final ext = path.extension(audio.path).toLowerCase();
    if (!_onlineAudioExtensions.contains(ext)) {
      throw const FormatException(
        'This format is not supported online. Export as OGG, M4A, MP3 or WAV.',
      );
    }
    if (await audio.length() > 25000000) {
      throw const FormatException(
        'The free Groq tier accepts files up to 25 MB. '
        'Choose a smaller recording.',
      );
    }
    final mediaType = switch (ext) {
      '.opus' || '.ogg' || '.oga' => MediaType('audio', 'ogg'),
      '.m4a' || '.mp4' => MediaType('audio', 'mp4'),
      '.flac' => MediaType('audio', 'flac'),
      '.webm' => MediaType('audio', 'webm'),
      '.wav' => MediaType('audio', 'wav'),
      _ => MediaType('audio', 'mpeg'),
    };
    // Some providers accept Ogg/Opus audio but not the .opus extension.
    final uploadName = ext == '.opus'
        ? '${path.basenameWithoutExtension(audio.path)}.ogg'
        : ext == '.oga'
        ? '${path.basenameWithoutExtension(audio.path)}.ogg'
        : path.basename(audio.path);
    final client = http.Client();
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.https('api.groq.com', '/openai/v1/audio/transcriptions'),
      );
      request.headers['Authorization'] = 'Bearer $key';
      request.fields['model'] = _onlineModel;
      request.fields['response_format'] = 'json';
      if (_language != 'auto') request.fields['language'] = _language;
      if (_prompt.isNotEmpty) request.fields['prompt'] = _prompt;
      request.files.add(
        await http.MultipartFile.fromPath(
          'file',
          audio.path,
          filename: uploadName,
          contentType: mediaType,
        ),
      );
      final streamed = await client
          .send(request)
          .timeout(const Duration(minutes: 4));
      final body = await streamed.stream.bytesToString().timeout(
        const Duration(minutes: 4),
      );
      if (streamed.statusCode != 200) {
        if (streamed.statusCode == 401 || streamed.statusCode == 403) {
          throw const FormatException(
            'Groq rejected the API key. Check your free key.',
          );
        }
        if (streamed.statusCode == 429) {
          throw const FormatException(
            'Free online rate limit reached. '
            'Try later or use the offline model.',
          );
        }
        if (streamed.statusCode == 413) {
          throw const FormatException(
            'Audio too large for the online service.',
          );
        }
        throw FormatException(
          'Online service returned HTTP '
          '${streamed.statusCode}. Check the audio format and try again.',
        );
      }
      final result = jsonDecode(body);
      if (result is! Map || result['text'] is! String) {
        throw const FormatException(
          'Online service returned an invalid transcript.',
        );
      }
      return (result['text'] as String).trim();
    } finally {
      client.close();
    }
  }

  Future<void> _transcribe() async {
    if (_busy || _audio == null) return;
    if (_mode == 'offline' && !_modelReady) {
      _showError('Install an offline model first.');
      return;
    }
    if (_mode == 'online' && (!_allowUpload || _apiKey.text.trim().isEmpty)) {
      _showError('Enter your free Groq key and allow this upload first.');
      return;
    }
    setState(() {
      _busy = true;
      _progress = 0;
      _status = _mode == 'offline'
          ? 'Transcribing locally. No audio is uploaded.'
          : 'Uploading the selected audio to Groq over HTTPS…';
    });
    try {
      final timer = Stopwatch()..start();
      String transcript;
      _nextLabels = _nextOther = _pending = '';
      _extra = '';
      if (_mode == 'online') {
        transcript = await _transcribeOnline(_audio!);
      } else {
        transcript = await _localText();
      }
      if (!mounted) return;
      setState(() {
        if (transcript.isNotEmpty) {
          _other = _nextOther;
          _labels = _nextLabels;
          _raw = _trini || _labels.isNotEmpty ? transcript : '';
          _alternative = _pending;
          _text.text = _baseline = _trini
              ? renderWords(transcript, _rules.text, _standard)
              : transcript;
        }
        _progress = 100;
        _status = transcript.isEmpty
            ? 'No speech detected. Try turning off the speech filter. Previous text kept.'
            : 'Done in ${(timer.elapsedMilliseconds / 1000).toStringAsFixed(1)} s. Edit, copy or share your transcript.$_extra';
      });
    } catch (error) {
      _showError('Transcription failed: $error');
    } finally {
      if (_mode == 'offline') {
        await discard(File('${_audio!.path}.wav'));
      } else {
        _allowUpload = false;
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _status = message);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 5)),
    );
  }

  Future<void> _copyText() async {
    if (_text.text.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _text.text));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Transcript copied.')));
  }

  Future<void> _shareText(BuildContext buttonContext) async {
    if (_text.text.trim().isEmpty) return;
    final renderBox = buttonContext.findRenderObject();
    final box = renderBox is RenderBox ? renderBox : null;
    await SharePlus.instance.share(
      ShareParams(
        text: _text.text,
        sharePositionOrigin: box == null
            ? null
            : (box.localToGlobal(Offset.zero) & box.size),
      ),
    );
  }

  @override
  void dispose() {
    _shareSubscription?.cancel();
    _text.dispose();
    _apiKey.clear();
    _apiKey.dispose();
    _vocabulary.dispose();
    _rules.dispose();
    WidgetsBinding.instance.removeObserver(this);
    if (!widget.preview) _release();
    unawaited(discard(_audio));
    super.dispose();
  }

  bool _settings = false;
  bool _expanded = false;
  static const _muted = Color(0xFFB2AFC6);
  static const _panel = Color(0xFF191921);
  static const _line = Color(0xFF30303D);
  static const _languages = {
    'auto': 'Auto-detect',
    'en': 'English',
    'es': 'Spanish',
    'fr': 'French',
    'hi': 'Hindi',
    'pt': 'Portuguese',
  };
  static const _models = {
    'tiny': 'Tiny',
    'pro': 'Trini Pro',
    'max': 'Maximum',
    'base': 'Fast',
    'compact': 'Balanced',
    'small': 'Small',
    'medium': 'Medium',
    'large': 'Large V3',
  };
  bool get _local => _mode == 'offline';
  bool get _needsModel => _local && !_modelReady;

  void _openSettings(bool show) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _settings = show;
      _showKey = false;
    });
  }

  Widget _bar() => Row(
    children: [
      if (_settings || _expanded)
        IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: _back,
        )
      else
        const VoiceMark(),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          _settings
              ? 'Settings'
              : _expanded
              ? 'Transcript'
              : 'VoiceNote',
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 23,
            letterSpacing: -.9,
          ),
        ),
      ),
      if (!_settings && !_expanded) ...[
        Material(
          color: _local ? const Color(0xFF142B26) : const Color(0xFF302640),
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            onTap: () => _openSettings(true),
            borderRadius: BorderRadius.circular(22),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _local ? Icons.lock_outline_rounded : Icons.cloud_outlined,
                    size: 14,
                    color: _local ? const Color(0xFF8AEAC5) : _accent,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    _local ? 'Offline' : 'Groq',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: _local ? const Color(0xFF8AEAC5) : _accent,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: 'Settings',
          onPressed: () => _openSettings(true),
          icon: const Icon(Icons.tune_rounded),
        ),
      ],
    ],
  );

  void _back() {
    if (_settings && !_saving) {
      _vocabulary.text = _savedHints;
      _rules.text = _savedRules;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _settings = false;
      _expanded = false;
      _showKey = false;
    });
  }

  Widget _tile(IconData icon, String label, String value, VoidCallback tap) =>
      Expanded(
        child: Material(
          color: _panel,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            onTap: _busy ? null : tap,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(icon, size: 17, color: _accent),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          label,
                          style: const TextStyle(fontSize: 13, color: _muted),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          value,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: _muted,
                        size: 20,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Future<void> _chooseLanguage() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: _panel,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Spoken language',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              for (final entry in _languages.entries)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  title: Text(entry.value),
                  selected: _language == entry.key,
                  trailing: _language == entry.key
                      ? const Icon(Icons.check_rounded)
                      : null,
                  onTap: () => Navigator.pop(ctx, entry.key),
                ),
            ],
          ),
        ),
      ),
    );
    if (_local && _pro) {
      _showError(
        'Accento uses English. Select another model to switch languages.',
      );
      return;
    }
    if (mounted && choice != null && !_busy) setState(() => _language = choice);
  }

  Widget _hero() {
    final has = _audio != null;
    final setup =
        has && (_needsModel || (!_local && _apiKey.text.trim().isEmpty));
    final blocked = _busy || (has && _local && _checking);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xFF443861)),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF28224C), Color(0xFF221C35), Color(0xFF191826)],
        ),
      ),
      child: Column(
        children: [
          const RepaintBoundary(
            child: CustomPaint(
              painter: Ribbon(),
              size: Size(double.infinity, 142),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(21, 0, 21, 22),
            child: Column(
              children: [
                Text(
                  has ? _displayName : 'Add a voice note',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: has ? 20 : 26,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -.7,
                  ),
                ),
                const SizedBox(height: 6),
                if (!has)
                  const Text(
                    'Choose a recording or share a voice note from WhatsApp.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFFC7C1DC),
                      fontSize: 14,
                      height: 1.45,
                    ),
                  )
                else
                  TextButton.icon(
                    onPressed: _busy ? null : _pickAudio,
                    icon: const Icon(Icons.swap_horiz_rounded, size: 19),
                    label: const Text('Change recording'),
                  ),
                if (has && !_local)
                  CheckboxListTile(
                    value: _allowUpload,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text(
                      'Allow Groq to receive this recording and vocabulary hints.',
                      style: TextStyle(fontSize: 14),
                    ),
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _allowUpload = v ?? false),
                  ),
                SizedBox(height: has ? 6 : 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: blocked
                        ? null
                        : !has
                        ? _pickAudio
                        : setup
                        ? () => _openSettings(true)
                        : (!_local && !_allowUpload)
                        ? null
                        : _transcribe,
                    style: FilledButton.styleFrom(
                      backgroundColor: _accent,
                      foregroundColor: const Color(0xFF211836),
                      minimumSize: const Size(0, 54),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(17),
                      ),
                    ),
                    icon: Icon(
                      !has
                          ? Icons.folder_open_rounded
                          : setup
                          ? Icons.tune_rounded
                          : _local
                          ? Icons.graphic_eq_rounded
                          : Icons.cloud_upload_outlined,
                    ),
                    label: Text(
                      _busy
                          ? 'Working…'
                          : !has
                          ? 'Choose audio'
                          : setup
                          ? (_checking && _local
                                ? 'Preparing model…'
                                : 'Finish setup')
                          : _local
                          ? 'Transcribe offline'
                          : 'Upload to Groq',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _feedback() => Column(
    children: [
      if (_busy)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: LinearProgressIndicator(
            value: _progress > 0 ? _progress / 100 : null,
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      if (_status.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Semantics(
            liveRegion: true,
            child: Text(
              _status,
              textAlign: TextAlign.center,
              style: const TextStyle(color: _muted, fontSize: 13, height: 1.45),
            ),
          ),
        ),
    ],
  );

  Widget _editor() => Container(
    decoration: BoxDecoration(
      color: _panel,
      border: Border.all(color: _line),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 7, 7, 0),
          child: Row(
            children: [
              if (!_expanded)
                const Expanded(
                  child: Text(
                    'Transcript',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -.4,
                    ),
                  ),
                )
              else
                const Spacer(),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _text,
                builder: (_, v, child) {
                  final n = RegExp(r'\S+').allMatches(v.text).length;
                  return Text(
                    '$n ${n == 1 ? 'word' : 'words'}',
                    style: const TextStyle(color: _muted, fontSize: 13),
                  );
                },
              ),
              IconButton(
                tooltip: _expanded ? 'Collapse' : 'Expand',
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: Icon(
                  _expanded
                      ? Icons.close_fullscreen_rounded
                      : Icons.open_in_full_rounded,
                  color: _muted,
                  size: 19,
                ),
              ),
            ],
          ),
        ),
        TextField(
          controller: _text,
          readOnly: _busy,
          minLines: _expanded ? 12 : 4,
          maxLines: _expanded ? null : 9,
          style: const TextStyle(fontSize: 16, height: 1.55),
          decoration: const InputDecoration(
            filled: false,
            border: InputBorder.none,
            contentPadding: EdgeInsets.fromLTRB(18, 6, 18, 18),
            hintStyle: TextStyle(color: Color(0xFF9895A9), height: 1.55),
            hintText: 'Your transcript will appear here.',
          ),
        ),
        const Divider(height: 1, color: _line),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _text,
          builder: (_, v, child) {
            final ready = v.text.trim().isNotEmpty;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: ready ? _copyText : null,
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Copy'),
                    ),
                  ),
                  Container(height: 18, width: 1, color: _line),
                  Expanded(
                    child: Builder(
                      builder: (ctx) => TextButton.icon(
                        onPressed: ready ? () => _shareText(ctx) : null,
                        icon: const Icon(Icons.ios_share_rounded, size: 18),
                        label: const Text('Share'),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_settings && !_expanded,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) _back();
    },
    child: Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                  child: _bar(),
                ),
                Expanded(
                  child: ListView(
                    key: ValueKey((_settings, _expanded)),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
                    children: [
                      if (_settings)
                        ..._options()
                      else ...[
                        if (!_expanded) ...[
                          _hero(),
                          if (_busy || _status.isNotEmpty) _feedback(),
                          const SizedBox(height: 14),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _tile(
                                Icons.translate_rounded,
                                'Language',
                                _languages[_language]!,
                                _chooseLanguage,
                              ),
                              const SizedBox(width: 12),
                              _tile(
                                Icons.memory_rounded,
                                'Model',
                                _local
                                    ? _models[_modelSize]!
                                    : (_onlineModel.endsWith('turbo')
                                          ? 'Turbo'
                                          : 'Large V3'),
                                () => _openSettings(true),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                        ],
                        if (_raw.isNotEmpty && _local && _trini)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: _busy || _saving ? null : _learn,
                              child: const Text('Learn a correction'),
                            ),
                          ),
                        if (_raw.isNotEmpty)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: _busy ? null : _compare,
                              icon: const Icon(Icons.compare_arrows_rounded),
                              label: const Text('Compare versions'),
                            ),
                          ),
                        _editor(),
                        if (!_expanded)
                          Padding(
                            padding: const EdgeInsets.only(top: 18),
                            child: Text(
                              _local
                                  ? 'Audio stays on this device.'
                                  : 'Online mode uses Groq with your permission.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                color: _muted,
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _options() => [
    const Text(
      'Transcription',
      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 19),
    ),
    const SizedBox(height: 8),
    const SizedBox(height: 12),
    DropdownButtonFormField<String>(
      isExpanded: true,
      initialValue: _mode,
      decoration: const InputDecoration(labelText: 'Processing mode'),
      items: const [
        DropdownMenuItem(
          value: 'offline',
          child: Text('Offline • on this device'),
        ),
        DropdownMenuItem(
          value: 'online',
          child: Text('Online • Groq free tier'),
        ),
      ],
      onChanged: _busy
          ? null
          : (value) {
              if (value != null)
                setState(() {
                  _mode = value;
                  _allowUpload = false;
                  if (value == 'online') _release();
                  _status = value == 'offline'
                      ? 'Offline selected. No audio is uploaded.'
                      : 'Online selected. Audio is only sent when you tap Transcribe.';
                });
            },
    ),
    const SizedBox(height: 14),
    if (_mode == 'offline') ...[
      DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue: _modelSize,
        decoration: const InputDecoration(labelText: 'Offline Whisper model'),
        items: const [
          DropdownMenuItem(
            value: 'tiny',
            child: Text('Tiny • fastest • ~75 MB'),
          ),
          DropdownMenuItem(value: 'base', child: Text('Fast • Base')),
          DropdownMenuItem(
            value: 'compact',
            child: Text('Balanced • Small Q5'),
          ),
          DropdownMenuItem(value: 'pro', child: Text('Trini Pro • Accento Q4')),
          DropdownMenuItem(
            value: 'max',
            child: Text('Maximum • Accento + Parakeet'),
          ),
          DropdownMenuItem(value: 'small', child: Text('Small • ~466 MB')),
          DropdownMenuItem(value: 'medium', child: Text('Medium • ~1.5 GB')),
          DropdownMenuItem(
            value: 'large',
            child: Text('Large V3 • ~3 GB • high RAM'),
          ),
        ],
        onChanged: _busy || _checking
            ? null
            : (value) {
                if (value == null || value == _modelSize) return;
                _release();
                setState(() {
                  _modelSize = value;
                  if (_pro) {
                    _language = 'en';
                    _triniHints = true;
                  }
                  _modelReady = false;
                });
                unawaited(_refreshModel());
              },
      ),
      const SizedBox(height: 10),
      Text(
        _checking
            ? 'Preparing offline model…'
            : _modelReady
            ? 'Ready for offline use'
            : _pro
            ? (_hasAccent
                  ? 'Add Parakeet once over Wi-Fi (661 MB).'
                  : 'Import accento-q4.bin (524 MB) from Files. Maximum also needs Parakeet.')
            : 'Not installed — download once on Wi-Fi or import from Files.',
        style: TextStyle(
          color: _modelReady ? const Color(0xFF8AEAC5) : _muted,
          fontSize: 13,
        ),
      ),
      const SizedBox(height: 12),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Skip silence'),
        subtitle: const Text('Turn off if quiet words get cut off.'),
        value: _filter,
        onChanged: _busy ? null : (v) => setState(() => _filter = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Neural noise reduction'),
        subtitle: const Text(
          'For noisy clips under 30 min. Overrides basic cleanup.',
        ),
        value: _neural,
        onChanged: _busy ? null : (v) => setState(() => _neural = v),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Estimate speakers'),
        subtitle: const Text('One label per segment in Compare • under 30 min'),
        value: _speakers,
        onChanged: _busy ? null : (v) => setState(() => _speakers = v),
      ),
      if (_pro)
        const Text(
          'English only • High memory use. Maximum compares both engines for clips under 30 min.',
        ),
      if (_modelSize == 'medium' || _modelSize == 'large') ...[
        const SizedBox(height: 7),
        const Text(
          'Large offline models may be very slow or crash '
          'on phones with insufficient RAM. Try Small first.',
          style: TextStyle(color: Color(0xFFFFCC7A)),
        ),
      ],
      if (!_modelReady && !_checking) ...[
        const SizedBox(height: 12),
        if (!_pro || _hasAccent)
          FilledButton.icon(
            onPressed: _busy ? null : _downloadFreeModel,
            icon: const Icon(Icons.download_rounded),
            label: const Text('Download free offline model'),
          ),
        if (!_pro || !_hasAccent)
          TextButton.icon(
            onPressed: _busy ? null : _importModel,
            icon: const Icon(Icons.folder_open_rounded),
            label: const Text('Import model from Files'),
          ),
      ],
    ] else ...[
      DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue: _onlineModel,
        decoration: const InputDecoration(labelText: 'Online Whisper model'),
        items: const [
          DropdownMenuItem(
            value: 'whisper-large-v3-turbo',
            child: Text('Large V3 Turbo • faster'),
          ),
          DropdownMenuItem(
            value: 'whisper-large-v3',
            child: Text('Large V3 • accuracy priority'),
          ),
        ],
        onChanged: _busy
            ? null
            : (value) {
                if (value != null) setState(() => _onlineModel = value);
              },
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _apiKey,
        enabled: !_busy,
        obscureText: !_showKey,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: 'Your free Groq API key',
          hintText: 'gsk_…',
          suffixIcon: IconButton(
            onPressed: () => setState(() => _showKey = !_showKey),
            icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
          ),
        ),
      ),
      const SizedBox(height: 8),
      const Text(
        'Free tier has rate and file-size limits. Your key '
        'is kept in memory only, not saved or included in transcripts. '
        'No paid subscription is required for free-tier use.',
        style: TextStyle(color: Color(0xFFB8C7CD), fontSize: 12),
      ),
      const SizedBox(height: 7),
      TextButton(
        onPressed: () => launchGroqInfo(),
        child: const Text('How to get a free Groq key'),
      ),
    ],
    if (_busy || _checking) _feedback(),
    const Divider(height: 36),
    const Text(
      'Vocabulary',
      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 19),
    ),
    const SizedBox(height: 6),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: _triniHints || (_local && _pro),
      title: const Text('Trini mode'),
      subtitle: const Text(
        'Trinidad & Tobago English. Choose English or Auto-detect to use local expressions and place names.',
      ),
      onChanged: _busy || (_local && _pro)
          ? null
          : (value) {
              setState(() => _triniHints = value);
            },
    ),
    const SizedBox(height: 14),
    if (_triniHints) ...[
      DropdownButtonFormField<bool>(
        initialValue: _standard,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Writing style'),
        items: const [
          DropdownMenuItem(value: false, child: Text('Keep dialect')),
          DropdownMenuItem(value: true, child: Text('Standard English')),
        ],
        onChanged: _busy ? null : (v) => setState(() => _standard = v ?? false),
      ),
      const SizedBox(height: 8),
      const Text(
        'Standard English expands common phrases. Compare versions to review the original.',
        style: TextStyle(color: _muted),
      ),
      if (_local) ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _clean,
          title: const Text('Clean up speech'),
          subtitle: const Text('Reduce steady noise and balance quiet voices.'),
          onChanged: _busy ? null : (v) => setState(() => _clean = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _retry,
          title: const Text('Review unclear speech'),
          subtitle: const Text(
            'Tiny and Base can retry up to three short, repeated or unusually sparse sections with Small Q5.',
          ),
          onChanged: _busy ? null : (v) => setState(() => _retry = v),
        ),
      ],
      const SizedBox(height: 12),
      TextField(
        controller: _rules,
        enabled: !_busy && !_saving,
        minLines: 2,
        maxLines: 6,
        maxLength: 2500,
        decoration: const InputDecoration(
          labelText: 'Personal corrections',
          hintText: 'Dee Bay => Debe',
        ),
      ),
      const Text(
        'One phrase => spelling per line. Rules stay on this device. Tap Done to save. Clear the box and save to forget them.',
        style: TextStyle(color: _muted),
      ),
      const SizedBox(height: 18),
    ],
    TextField(
      controller: _vocabulary,
      enabled: !_busy && !_saving,
      maxLength: 240,
      maxLines: 2,
      decoration: const InputDecoration(
        labelText: 'Names or vocabulary hints (optional)',
        hintText: 'e.g. Maracas, Chaguanas, UWI',
      ),
    ),
    const Text(
      'Saved vocabulary hints are sent with audio if you approve online transcription.',
      style: TextStyle(color: _muted),
    ),
    const SizedBox(height: 22),
    FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: _accent,
        foregroundColor: const Color(0xFF211836),
        minimumSize: const Size(0, 52),
      ),
      onPressed: _saving || _busy ? null : _savePreferences,
      child: const Text(
        'Done',
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
      ),
    ),
  ];
  void launchGroqInfo() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Free online transcription'),
        content: const Text(
          'Open https://console.groq.com/keys in your browser, '
          'create a free Groq account and an API key, and paste the key here. '
          'The free tier has usage limits, and future terms can change. '
          'Audio uploaded online is processed by Groq. Never share your key.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}
