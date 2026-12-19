import 'package:audio_service/audio_service.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'speech_cleaner.dart';

class AudioArticleItem {
  final String id;
  final String title;
  final String spokenText;
  AudioArticleItem({required this.id, required this.title, required this.spokenText});
}

class TtsQueueHandler extends BaseAudioHandler with QueueHandler {
  final FlutterTts _tts = FlutterTts();
  List<AudioArticleItem> _items = [];
  int _currentIndex = 0;
  double _speed = 1.0;

  TtsQueueHandler() {
    _initTts();
  }

  Future<void> _initTts() async {
    await _tts.setLanguage('en-US');
    await _tts.setPitch(1.0);
    await _tts.setSpeechRate(0.5);

    _tts.setCompletionHandler(() async {
      if (_currentIndex + 1 < _items.length) {
        _currentIndex++;
        await _speakCurrent();
      } else {
        await stop();
      }
    });
  }

  Future<void> playSingle(AudioArticleItem item) async {
    await playQueue([item], startIndex: 0);
  }

  Future<void> playQueue(List<AudioArticleItem> items, {int startIndex = 0}) async {
    if (items.isEmpty) return;
    _items = items;
    _currentIndex = startIndex.clamp(0, items.length - 1);
    await _speakCurrent();
  }

  Future<void> _speakCurrent() async {
    final current = _items[_currentIndex];
    mediaItem.add(MediaItem(
      id: current.id,
      title: current.title,
      artist: 'AI Dev Pulse (${_speed}x)',
    ));

    playbackState.add(playbackState.value.copyWith(
      controls: [
        MediaControl.skipToPrevious,
        MediaControl.pause,
        MediaControl.stop,
        MediaControl.skipToNext,
      ],
      playing: true,
      processingState: AudioProcessingState.ready,
    ));

    await _tts.stop();
    await _tts.speak(SpeechCleaner.sanitizeForTts('${current.title}. ${current.spokenText}'));
  }

  Future<void> setPlaybackSpeed(double multiplier) async {
    _speed = multiplier;
    final ttsRate = (0.5 * multiplier).clamp(0.4, 0.85);
    await _tts.setSpeechRate(ttsRate);
    if (playbackState.value.playing) {
      await _speakCurrent();
    }
  }

  @override
  Future<void> pause() async {
    await _tts.stop();
    playbackState.add(playbackState.value.copyWith(
      controls: [MediaControl.play, MediaControl.stop, MediaControl.skipToNext],
      playing: false,
    ));
  }

  @override
  Future<void> play() async => _speakCurrent();

  @override
  Future<void> skipToNext() async {
    if (_currentIndex + 1 < _items.length) {
      _currentIndex++;
      await _speakCurrent();
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (_currentIndex > 0) {
      _currentIndex--;
      await _speakCurrent();
    }
  }

  @override
  Future<void> stop() async {
    await _tts.stop();
    playbackState.add(playbackState.value.copyWith(
      playing: false,
      processingState: AudioProcessingState.idle,
    ));
  }
}