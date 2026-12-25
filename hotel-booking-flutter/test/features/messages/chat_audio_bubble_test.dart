import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hotel_booking_flutter/features/messages/presentation/widgets/chat_audio_bubble.dart';

class _FailingAudioPlayer extends Fake implements AudioPlayer {
  final StreamController<PlayerState> _stateCtrl =
      StreamController<PlayerState>.broadcast();
  final StreamController<Duration> _durationCtrl =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> _positionCtrl =
      StreamController<Duration>.broadcast();

  Source? lastPlayedSource;

  @override
  Stream<PlayerState> get onPlayerStateChanged => _stateCtrl.stream;

  @override
  Stream<Duration> get onDurationChanged => _durationCtrl.stream;

  @override
  Stream<Duration> get onPositionChanged => _positionCtrl.stream;

  @override
  Future<void> play(
    Source source, {
    double? volume,
    double? balance,
    AudioContext? ctx,
    Duration? position,
    PlayerMode? mode,
  }) async {
    lastPlayedSource = source;
    throw StateError('Simulated audio load failure');
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> dispose() async {
    await _stateCtrl.close();
    await _durationCtrl.close();
    await _positionCtrl.close();
  }
}

void main() {
  group('ChatAudioBubble.inferMimeType', () {
    test('infers standard audio MIME types and ignores query strings', () {
      expect(
        ChatAudioBubble.inferMimeType('https://cdn.example.com/voice.webm?v=1'),
        equals('audio/webm'),
      );
      expect(
        ChatAudioBubble.inferMimeType('https://cdn.example.com/voice.wav'),
        equals('audio/wav'),
      );
      expect(
        ChatAudioBubble.inferMimeType('https://cdn.example.com/voice.m4a'),
        equals('audio/mp4'),
      );
      expect(
        ChatAudioBubble.inferMimeType('https://cdn.example.com/voice.mp3'),
        equals('audio/mpeg'),
      );
      expect(
        ChatAudioBubble.inferMimeType('https://cdn.example.com/voice.ogg'),
        equals('audio/ogg'),
      );
      expect(
        ChatAudioBubble.inferMimeType('https://cdn.example.com/voice.opus'),
        equals('audio/ogg'),
      );
      expect(
        ChatAudioBubble.inferMimeType('https://cdn.example.com/unknown.bin'),
        isNull,
      );
    });
  });

  group('ChatAudioBubble widget', () {
    testWidgets(
        'renders pill UI, passes inferred mimeType, and shows Lỗi phát when playback fails',
        (tester) async {
      final fakePlayer = _FailingAudioPlayer();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatAudioBubble(
              audioUrl: 'https://pub-test.r2.dev/chat/sample.webm',
              isMe: true,
              caption: 'Tin nhắn thoại (00:05)',
              player: fakePlayer,
            ),
          ),
        ),
      );

      expect(find.text('0:05'), findsOneWidget);

      await tester.tap(find.text('0:05'));
      await tester.pumpAndSettle();

      expect(fakePlayer.lastPlayedSource, isA<UrlSource>());
      expect(
        (fakePlayer.lastPlayedSource as UrlSource).mimeType,
        equals('audio/webm'),
      );
      expect(find.text('Lỗi phát'), findsOneWidget);
    });
  });
}
