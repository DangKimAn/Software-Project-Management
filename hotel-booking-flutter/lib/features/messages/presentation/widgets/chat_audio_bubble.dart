import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/media/app_media_helper.dart';

/// Compact Facebook Messenger style voice message bubble.
/// Matches Messenger's minimalist pill design: [ ▶ ]  [ | · · | | | | | · | | | ]  [ 0:03 ]
class ChatAudioBubble extends StatefulWidget {
  final String audioUrl;
  final bool isMe;
  final String? caption;
  @visibleForTesting
  final AudioPlayer? player;

  const ChatAudioBubble({
    super.key,
    required this.audioUrl,
    required this.isMe,
    this.caption,
    this.player,
  });

  /// Ensures only one audio message plays at a time across the entire chat
  static AudioPlayer? _activePlayer;

  /// Infers an audio MIME type from [url] path extension (ignoring query string).
  static String? inferMimeType(String url) {
    final lower = url.toLowerCase().split('?').first;
    if (lower.endsWith('.webm')) return 'audio/webm';
    if (lower.endsWith('.wav')) return 'audio/wav';
    if (lower.endsWith('.m4a') || lower.endsWith('.mp4')) return 'audio/mp4';
    if (lower.endsWith('.mp3')) return 'audio/mpeg';
    if (lower.endsWith('.ogg') || lower.endsWith('.opus')) return 'audio/ogg';
    return null;
  }

  /// Giải thuật bóc tách thời lượng ghi âm từ chú thích tin nhắn dạng `(MM:SS)` hoặc `(M:SS)` khi trình phát chưa đọc xong metadata.
  static Duration? parseDurationFromCaption(String? caption) {
    if (caption == null || caption.trim().isEmpty) return null;
    final match = RegExp(r'\((\d{1,2}):(\d{2})\)').firstMatch(caption);
    if (match == null) return null;
    final mins = int.tryParse(match.group(1) ?? '');
    final secs = int.tryParse(match.group(2) ?? '');
    if (mins == null || secs == null || secs >= 60) return null;
    return Duration(minutes: mins, seconds: secs);
  }

  @override
  State<ChatAudioBubble> createState() => _ChatAudioBubbleState();
}

class _ChatAudioBubbleState extends State<ChatAudioBubble> {
  late final AudioPlayer _player;
  PlayerState _playerState = PlayerState.stopped;
  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  bool _isLoading = false;
  bool _hasError = false;

  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<Duration>? _positionSub;

  // Waveform bars pattern matching Facebook Messenger voice note
  static const List<double> _waveformHeights = [
    18.0,
    4.0,
    4.0,
    18.0,
    18.0,
    15.0,
    12.0,
    7.0,
    4.0,
    12.0,
    15.0,
    12.0,
  ];

  @override
  void initState() {
    super.initState();
    _player = widget.player ?? AudioPlayer();

    _stateSub = _player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() {
        _playerState = state;
        _isLoading = false;
        if (state == PlayerState.completed || state == PlayerState.stopped) {
          _position = Duration.zero;
        }
      });
    });

    _durationSub = _player.onDurationChanged.listen((d) {
      if (!mounted) return;
      setState(() {
        _duration = d;
      });
    });

    _positionSub = _player.onPositionChanged.listen((p) {
      if (!mounted) return;
      setState(() {
        _position = p;
      });
    });
  }

  @override
  void didUpdateWidget(covariant ChatAudioBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.audioUrl != widget.audioUrl) {
      if (ChatAudioBubble._activePlayer == _player) {
        ChatAudioBubble._activePlayer = null;
      }
      unawaited(_player.stop().catchError((_) {}));
      _playerState = PlayerState.stopped;
      _duration = Duration.zero;
      _position = Duration.zero;
      _isLoading = false;
      _hasError = false;
    }
  }

  @override
  void dispose() {
    if (ChatAudioBubble._activePlayer == _player) {
      ChatAudioBubble._activePlayer = null;
    }
    _stateSub?.cancel();
    _durationSub?.cancel();
    _positionSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  Source _createSource(String url) {
    final trimmed = url.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      final webSafeUrl = AppMediaHelper.resolveWebR2ProxyUrl(trimmed);
      return UrlSource(
        webSafeUrl,
        mimeType: ChatAudioBubble.inferMimeType(webSafeUrl),
      );
    } else if (trimmed.startsWith('asset')) {
      return AssetSource(trimmed.replaceFirst('assets/', ''));
    } else if (kIsWeb || trimmed.startsWith('/')) {
      final resolved =
          AppMediaHelper.sanitizeAndResolveNetworkUrl(trimmed) ?? trimmed;
      return UrlSource(
        resolved,
        mimeType: ChatAudioBubble.inferMimeType(resolved),
      );
    } else {
      return DeviceFileSource(trimmed);
    }
  }

  Future<void> _togglePlay() async {
    if (_playerState == PlayerState.playing) {
      await _player.pause();
    } else {
      // Pause any other voice message currently playing
      if (ChatAudioBubble._activePlayer != null &&
          ChatAudioBubble._activePlayer != _player) {
        try {
          await ChatAudioBubble._activePlayer?.pause();
        } catch (_) {}
      }
      ChatAudioBubble._activePlayer = _player;

      setState(() {
        _isLoading = true;
        _hasError = false;
      });

      try {
        if (_playerState == PlayerState.paused) {
          await _player.resume();
        } else {
          final source = _createSource(widget.audioUrl);
          await _player.play(source);
        }
      } catch (e) {
        debugPrint('[ChatAudioBubble] Failed to play ${widget.audioUrl}: $e');
        if (mounted) {
          setState(() {
            _isLoading = false;
            _hasError = true;
          });
        }
      }
    }
  }

  void _seekToFraction(double frac) {
    if (_duration.inMilliseconds > 0) {
      final targetMs = (_duration.inMilliseconds * frac).toInt();
      _player.seek(Duration(milliseconds: targetMs));
    }
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isMe = widget.isMe;
    final isPlaying = _playerState == PlayerState.playing;

    final fallbackDuration =
        ChatAudioBubble.parseDurationFromCaption(widget.caption);
    final effectiveDuration = _duration > Duration.zero
        ? _duration
        : (fallbackDuration ?? Duration.zero);

    final displayTime = _hasError
        ? 'Lỗi phát'
        : (isPlaying || _position > Duration.zero
            ? _formatDuration(_position)
            : _formatDuration(effectiveDuration));

    final progress = (_duration.inMilliseconds > 0)
        ? (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    final primaryColor = isMe ? Colors.white : AppColors.primary;
    final secondaryColor =
        isMe ? Colors.white.withValues(alpha: 0.38) : const Color(0xFFCBD5E1);

    return InkWell(
      onTap: _togglePlay,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: isMe ? AppColors.primary : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // 1. Play / Pause triangle glyph (no extra borders, just like Messenger)
            SizedBox(
              width: 22,
              height: 22,
              child: Center(
                child: _isLoading
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor:
                              AlwaysStoppedAnimation<Color>(primaryColor),
                        ),
                      )
                    : Icon(
                        isPlaying ? LucideIcons.pause : LucideIcons.play,
                        size: 17,
                        color: primaryColor,
                      ),
              ),
            ),
            const SizedBox(width: 8),

            // 2. Waveform bars (compact: 12 bars, tap/scrub to seek)
            GestureDetector(
              onTapDown: (details) {
                final box = context.findRenderObject() as RenderBox?;
                if (box != null) {
                  // Fraction based on touch inside waveform
                  _seekToFraction(
                      details.localPosition.dx.clamp(0.0, 65.0) / 65.0);
                }
              },
              child: SizedBox(
                height: 22,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: List.generate(_waveformHeights.length, (idx) {
                    final barHeight = _waveformHeights[idx];
                    final barProgress = (idx + 1) / _waveformHeights.length;
                    final isPassed = progress >= barProgress;

                    return Container(
                      margin: EdgeInsets.only(
                        right: idx < _waveformHeights.length - 1 ? 2.5 : 0,
                      ),
                      width: 2.8,
                      height: barHeight,
                      decoration: BoxDecoration(
                        color: isPassed ? primaryColor : secondaryColor,
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    );
                  }),
                ),
              ),
            ),
            const SizedBox(width: 8),

            // 3. Compact duration text (e.g. 0:03)
            Text(
              displayTime,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: primaryColor,
                letterSpacing: 0.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
