import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api.dart';
import '../app_state.dart';
import '../devices.dart';
import '../strings.dart';
import '../widgets.dart';

/// Voice notes and photos are sent to AI services abroad, so the patient agrees first (SRS 8.3). Asked once.
Future<bool> agreeToAi(BuildContext context) async {
  final app = AppState.of(context);
  if (app.aiConsent) return true;
  return await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.auto_awesome),
          title: Text(S.of(c)('ai_title')),
          scrollable: true,
          content: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [
            Text(S.of(c)('ai_text')),
            ActionButton(
              label: S.of(c)('ai_agree'),
              onPressed: () async {
                await app.setAiConsent(true);
                if (c.mounted) Navigator.pop(c, true);
              },
            ),
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.of(c)('ai_no'))),
          ]),
        ),
      ) ??
      false;
}

/// What came back: a draft, or only the text when the fields could not be filled in (FR-09).
typedef VoiceResult = ({Map<String, dynamic>? draft, String? transcript});

/// Records at once, stops on "Done" or after 60 seconds, and waits for the draft.
class VoiceDialog extends StatefulWidget {
  const VoiceDialog({super.key});
  static const limit = 60; // seconds (FR-AIX-001)

  @override
  State<VoiceDialog> createState() => _VoiceDialogState();
}

class _VoiceDialogState extends State<VoiceDialog> {
  VoiceRecorder? _recorder;
  Timer? _timer;
  int _seconds = 0;
  bool _recording = false, _started = false;
  String? _error, _transcript;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _start();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _recorder?.dispose().ignore(); // closing the window also stops the microphone
    super.dispose();
  }

  Future<void> _start() async {
    final recorder = _recorder = AppState.of(context).devices.recorder();
    setState(() {
      _timer = null;
      _error = _transcript = null;
      _seconds = 0;
    });
    var allowed = false;
    try {
      allowed = await recorder.start();
    } catch (_) {
      // no microphone, or it is used by another app
    }
    if (!mounted) return;
    if (!allowed) return setState(() => _error = 'no_microphone');
    setState(() => _recording = true);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _seconds++);
      if (_seconds >= VoiceDialog.limit) _stop();
    });
  }

  Future<void> _stop() async {
    if (!_recording) return;
    _timer?.cancel();
    setState(() => _recording = false);
    final api = AppState.of(context).api, nav = Navigator.of(context);
    try {
      final sound = await _recorder!.stop();
      final j = await api.readVoice(sound);
      if (mounted) nav.pop<VoiceResult>((draft: j, transcript: j['transcript'] as String));
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.code;
        _transcript = e.transcript;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'audio_unreadable');
    }
  }

  Future<void> _again() async {
    await _recorder?.dispose();
    if (mounted) await _start();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context), t = Theme.of(context).textTheme;
    final time = '${_seconds ~/ 60}:${(_seconds % 60).toString().padLeft(2, '0')}';
    return AlertDialog(
      title: Text(s('voice')),
      scrollable: true,
      content: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [
        const SizedBox(width: 400),
        if (_error case final code?) ...[
          Text(s.error(code)),
          if (_transcript != null) Text('“$_transcript”', style: t.bodyLarge),
          FilledButton(onPressed: _again, child: Text(s('record_again'))),
          OutlinedButton(
              onPressed: () => Navigator.pop<VoiceResult>(context, (draft: null, transcript: _transcript)),
              child: Text(s('type_instead'))),
        ] else if (_recording) ...[
          Text(s('voice_help')),
          Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, children: [
            Icon(Icons.mic, color: Theme.of(context).colorScheme.error, semanticLabel: s('recording')),
            Text(ltr('$time / 1:00'), style: t.headlineSmall),
          ]),
          FilledButton.icon(onPressed: _stop, icon: const Icon(Icons.stop), label: Text(s('done'))),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(s('cancel'))),
        ] else ...[
          const Center(child: CircularProgressIndicator()),
          Text(s(_seconds > 0 || _timer != null ? 'understanding' : 'mic_wait'), textAlign: TextAlign.center),
        ],
      ]),
    );
  }
}

/// Camera or gallery, then reads the meter. Null = cancelled or the patient prefers to type.
class PhotoDialog extends StatefulWidget {
  const PhotoDialog({super.key});
  @override
  State<PhotoDialog> createState() => _PhotoDialogState();
}

class _PhotoDialogState extends State<PhotoDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _take({required bool camera}) async {
    final app = AppState.of(context), nav = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final Uint8List? image = await app.devices.photo(camera: camera);
      if (image != null) {
        // a photo from the gallery may be old: the server then reads the time stored in it
        final j = await app.api.readMeterPhoto(image, camera ? DateTime.now() : null);
        if (mounted) nav.pop(j);
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.code);
    } catch (_) {
      if (mounted) setState(() => _error = 'no_camera');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      title: Text(s('photo')),
      scrollable: true,
      content: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [
        const SizedBox(width: 400),
        if (_busy) ...[
          const Center(child: CircularProgressIndicator()),
          Text(s('reading_photo'), textAlign: TextAlign.center),
        ] else ...[
          Text(_error == null ? s('photo_help') : s.error(_error!)),
          FilledButton.icon(
              onPressed: () => _take(camera: true), icon: const Icon(Icons.photo_camera), label: Text(s('take_photo'))),
          OutlinedButton.icon(
              onPressed: () => _take(camera: false), icon: const Icon(Icons.photo_library_outlined), label: Text(s('choose_photo'))),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(s('type_instead'))),
        ],
      ]),
    );
  }
}
