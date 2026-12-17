import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/pages_ui.dart';

String formatDuration(Duration d) {
  final m = d.inMinutes, s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// Enregistrement terminé.
class Recording {
  Recording(this.file, this.duration);
  final File file;
  final Duration duration;
}

/// Feuille d'enregistrement d'une note audio. Rien n'est envoyé ailleurs :
/// le fichier devient une pièce jointe de la page (synchronisée comme les autres).
Future<Recording?> recordAudio(BuildContext context) =>
    showAdaptivePanel<Recording>(context, width: 420, builder: (c) => const _RecorderPanel());

class _RecorderPanel extends StatefulWidget {
  const _RecorderPanel();
  @override
  State<_RecorderPanel> createState() => _RecorderPanelState();
}

class _RecorderPanelState extends State<_RecorderPanel> {
  final _rec = AudioRecorder();
  String? _path;
  bool _recording = false;
  bool _paused = false;
  Duration _elapsed = Duration.zero;
  Timer? _timer;
  double _level = 0;
  StreamSubscription<Amplitude>? _amp;
  String? _error;

  @override
  void dispose() {
    _timer?.cancel();
    _amp?.cancel();
    if (_recording) {
      unawaited(_rec.stop().then((p) {
        if (p != null) File(p).delete().ignore();
      }));
    }
    _rec.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      if (!await _rec.hasPermission()) {
        setState(() => _error = 'Autorisez l\'accès au micro pour enregistrer.');
        return;
      }
      final aac = await _rec.isEncoderSupported(AudioEncoder.aacLc);
      final dir = Directory(p.join((await getTemporaryDirectory()).path, 'enregistrements'));
      await dir.create(recursive: true);
      final now = DateTime.now();
      final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
      final path = p.join(dir.path, 'Note audio $stamp.${aac ? 'm4a' : 'wav'}');
      await _rec.start(
        RecordConfig(encoder: aac ? AudioEncoder.aacLc : AudioEncoder.wav, bitRate: 64000, sampleRate: 44100, numChannels: 1),
        path: path,
      );
      _path = path;
      _amp = _rec.onAmplitudeChanged(const Duration(milliseconds: 120)).listen((a) {
        if (mounted) setState(() => _level = ((a.current + 50) / 50).clamp(0.0, 1.0));
      });
      _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (mounted && !_paused) setState(() => _elapsed += const Duration(milliseconds: 250));
      });
      setState(() {
        _recording = true;
        _error = null;
      });
    } catch (e) {
      setState(() => _error = 'Enregistrement impossible : $e');
    }
  }

  Future<void> _togglePause() async {
    if (_paused) {
      await _rec.resume();
    } else {
      await _rec.pause();
    }
    setState(() => _paused = !_paused);
  }

  Future<void> _stop() async {
    _timer?.cancel();
    await _amp?.cancel();
    final path = await _rec.stop() ?? _path;
    _recording = false;
    if (!mounted) return;
    if (path == null || !File(path).existsSync() || File(path).lengthSync() == 0) {
      setState(() => _error = 'Aucun son enregistré.');
      return;
    }
    Navigator.of(context).pop(Recording(File(path), _elapsed));
  }

  @override
  Widget build(BuildContext context) {
    final nn = context.nn;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Note audio', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        const SizedBox(height: 22),
        Text(formatDuration(_elapsed),
            style: const TextStyle(fontFamily: kFontMono, fontSize: 40, fontFeatures: [FontFeature.tabularFigures()])),
        const SizedBox(height: 12),
        // Niveau du micro : rangée de points façon Nothing.
        SizedBox(
          height: 14,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < 16; i++)
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _recording && !_paused && i / 16 < _level ? NColors.red : nn.line,
                ),
              ),
          ]),
        ),
        const SizedBox(height: 24),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (_recording)
            IconButton.outlined(
              tooltip: _paused ? 'Reprendre' : 'Pause',
              onPressed: _togglePause,
              icon: Icon(_paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
            ),
          const SizedBox(width: 18),
          SizedBox(
            width: 76,
            height: 76,
            child: FilledButton(
              key: const ValueKey('record-button'),
              style: FilledButton.styleFrom(backgroundColor: NColors.red, foregroundColor: Colors.white, shape: const CircleBorder()),
              onPressed: _recording ? _stop : _start,
              child: Icon(_recording ? Icons.stop_rounded : Icons.mic_rounded, size: 34),
            ),
          ),
          const SizedBox(width: 18 + 48),
        ]),
        const SizedBox(height: 14),
        Text(
          _recording ? 'Touchez ■ pour terminer et ajouter à la page' : 'Touchez le micro pour commencer',
          style: TextStyle(color: nn.mid, fontSize: 13),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: redText(context), fontSize: 13)),
        ],
      ]),
    );
  }
}

/// Lecteur d'une note audio dans la page.
class AudioBlockView extends StatefulWidget {
  const AudioBlockView({super.key, required this.path, required this.name, required this.duration});
  final String? path;
  final String name;
  final Duration duration;
  @override
  State<AudioBlockView> createState() => _AudioBlockViewState();
}

class _AudioBlockViewState extends State<AudioBlockView> {
  AudioPlayer? _player;
  PlayerState _state = PlayerState.stopped;
  Duration _pos = Duration.zero;
  Duration? _len;
  final List<StreamSubscription<Object?>> _subs = [];

  AudioPlayer _ensure() {
    final existing = _player;
    if (existing != null) return existing;
    final pl = AudioPlayer();
    _subs
      ..add(pl.onPlayerStateChanged.listen((s) {
        if (mounted) setState(() => _state = s);
      }))
      ..add(pl.onPositionChanged.listen((d) {
        if (mounted) setState(() => _pos = d);
      }))
      ..add(pl.onDurationChanged.listen((d) {
        if (mounted) setState(() => _len = d);
      }))
      ..add(pl.onPlayerComplete.listen((_) {
        if (mounted) setState(() => _pos = Duration.zero);
      }));
    _player = pl;
    return pl;
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    final path = widget.path;
    if (path == null || !File(path).existsSync()) {
      toast(context, 'Fichier audio pas encore reçu sur cet appareil');
      return;
    }
    final pl = _ensure();
    try {
      if (_state == PlayerState.playing) {
        await pl.pause();
      } else if (_state == PlayerState.paused) {
        await pl.resume();
      } else {
        await pl.play(DeviceFileSource(path));
      }
    } catch (e) {
      if (mounted) toast(context, 'Lecture impossible : $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final nn = context.nn;
    final total = (_len != null && _len! > Duration.zero) ? _len! : widget.duration;
    final playing = _state == PlayerState.playing;
    final frac = total.inMilliseconds > 0 ? (_pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0) : 0.0;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
      decoration: BoxDecoration(color: nn.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: nn.line)),
      child: Row(children: [
        IconButton.filled(
          key: const ValueKey('audio-play'),
          style: IconButton.styleFrom(backgroundColor: NColors.red, foregroundColor: Colors.white),
          tooltip: playing ? 'Pause' : 'Écouter',
          onPressed: _toggle,
          icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500)),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: SliderComponentShape.noOverlay,
                activeTrackColor: NColors.red,
                thumbColor: NColors.red,
                inactiveTrackColor: nn.line,
              ),
              child: Slider(
                value: frac,
                onChanged: _player == null || total == Duration.zero
                    ? null
                    : (v) => _player!.seek(Duration(milliseconds: (v * total.inMilliseconds).round())),
              ),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        Text('${formatDuration(_pos)} / ${formatDuration(total)}',
            style: TextStyle(fontFamily: kFontMono, fontSize: 12, color: nn.mid, fontFeatures: const [FontFeature.tabularFigures()])),
      ]),
    );
  }
}

/// Dictée : texte reconnu par la reconnaissance vocale du système, ou null.
Future<String?> dictate(BuildContext context) =>
    showAdaptivePanel<String>(context, width: 460, builder: (c) => const _DictationPanel());

class _DictationPanel extends StatefulWidget {
  const _DictationPanel();
  @override
  State<_DictationPanel> createState() => _DictationPanelState();
}

class _DictationPanelState extends State<_DictationPanel> {
  final _stt = SpeechToText();
  String _text = '';
  bool _listening = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  @override
  void dispose() {
    _stt.cancel();
    super.dispose();
  }

  Future<void> _begin() async {
    try {
      final ok = await _stt.initialize(
        onStatus: (s) {
          if (mounted) setState(() => _listening = s == 'listening');
        },
        onError: (e) {
          if (mounted) setState(() => _error = e.errorMsg == 'error_no_match' ? 'Rien compris, réessayez.' : 'Erreur : ${e.errorMsg}');
        },
      );
      if (!ok) {
        setState(() => _error = Platform.isWindows
            ? 'Dictée indisponible ici. Sous Windows, appuyez sur Windows + H dans le texte pour dicter.'
            : 'Reconnaissance vocale indisponible sur cet appareil (autorisez le micro).');
        return;
      }
      final locales = await _stt.locales();
      final fr = locales.where((l) => l.localeId.toLowerCase().startsWith('fr')).firstOrNull;
      await _stt.listen(
        onResult: (r) {
          if (mounted) setState(() => _text = r.recognizedWords);
        },
        localeId: fr?.localeId,
        listenFor: const Duration(minutes: 2),
        pauseFor: const Duration(seconds: 4),
        listenOptions: SpeechListenOptions(partialResults: true, listenMode: ListenMode.dictation),
      );
    } catch (e) {
      setState(() => _error = Platform.isWindows
          ? 'Dictée indisponible ici. Sous Windows, appuyez sur Windows + H dans le texte pour dicter.'
          : 'Dictée impossible : $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final nn = context.nn;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.mic_rounded, color: _listening ? NColors.red : nn.mid),
          const SizedBox(width: 10),
          Text(_listening ? 'Je vous écoute…' : 'Dictée', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        ]),
        const SizedBox(height: 16),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 80, maxHeight: 260),
          child: SingleChildScrollView(
            child: Text(
              _text.isEmpty ? (_error == null ? 'Parlez : le texte apparaît ici.' : '') : _text,
              style: TextStyle(fontSize: 16, height: 1.45, color: _text.isEmpty ? nn.mid : nn.fg),
            ),
          ),
        ),
        if (_error != null) Text(_error!, style: TextStyle(color: redText(context), fontSize: 13)),
        const SizedBox(height: 16),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Annuler')),
          if (!_listening && _error == null && _text.isEmpty)
            TextButton(onPressed: _begin, child: const Text('Recommencer')),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: NColors.red, foregroundColor: Colors.white),
            onPressed: _text.trim().isEmpty
                ? null
                : () async {
                    await _stt.stop();
                    if (context.mounted) Navigator.of(context).pop(_text.trim());
                  },
            child: const Text('Insérer'),
          ),
        ]),
      ]),
    );
  }
}
