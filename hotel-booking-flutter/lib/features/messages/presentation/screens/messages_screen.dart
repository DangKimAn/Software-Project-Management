import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
// CONFLICT-RESOLVED: Điều phối kết nối Socket, tải tệp R2 & truy vấn hội thoại qua `MessagesViewModel`,
// hỗ trợ đa ngôn ngữ `l10n` từ develop và thay thế toàn bộ Emoji chức năng bằng `LucideIcons` theo FLUTTER_RULES.md.
import '../../../../app/di/providers.dart';
import '../../../../l10n/l10n.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radii.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../../../../core/errors/app_failure.dart';
import '../../../../shared/animations/fade_slide_in.dart';
import '../../../../shared/animations/source_animations.dart';
import '../../../../shared/widgets/app_chat_expressions.dart';
import '../../../../shared/widgets/app_empty_view.dart';
import '../../../../shared/widgets/app_error_view.dart';
import '../../../../shared/widgets/app_header.dart';
import '../../../../shared/widgets/app_image.dart';
import '../../../../shared/widgets/report_violation_dialog.dart';
import '../../../auth/domain/entities/user.dart';
import '../../../auth/presentation/view_models/auth_notifier.dart';
// CONFLICT-RESOLVED: Giữ `MessagesViewModel` chuẩn MVVM của HEAD kết hợp dịch vụ ghi âm và các widget bong bóng ảnh/thoại từ develop.
import '../../services/chat_voice_recorder_service.dart';
import '../view_models/messages_view_model.dart';
import '../widgets/chat_audio_bubble.dart';
import '../widgets/chat_image_bubble.dart';
import '../widgets/chat_time_divider.dart';
import '../widgets/messenger_voice_recorder_bar.dart';

/// Phân loại vai trò cổng giao diện đang mở màn hình trò chuyện (`guest`, `host`, `admin`).
enum _ChatPortalRole { guest, host, admin }

/// Màn hình trò chuyện trực tuyến hợp nhất theo phong cách Messenger dùng chung cho
/// Khách hàng (`/messages`, `/tin-nhan`), Chủ nhà (`isHostPortal` là `true`) và Quản trị viên (`isAdminPortal` là `true`).
///
/// Quản lý đồng bộ hai chiều giữa luồng sự kiện Socket.IO thời gian thực và REST API:
/// - Hiển thị bong bóng tin nhắn lạc quan tức thì khi người dùng bấm gửi và đối soát qua `ChatMessageItem.mergeAndSortMessages`.
/// - Tự động kết nối lại, nạp bù lịch sử bị nhỡ khi khôi phục ứng dụng hoặc rớt mạng tạm thời.
/// - Bảo toàn bản nháp văn bản, vị trí cuộn và số lượng tin nhắn mới bên dưới cho từng cuộc trò chuyện độc lập.
class MessagesScreen extends ConsumerStatefulWidget {
  /// Mã cuộc trò chuyện cần tự động chọn và mở ngay khi vào màn hình (nếu có).
  final String? initialConversationId;

  /// Cho biết màn hình đang được nhúng trong Cổng Chủ nhà để áp dụng phạm vi quyền chủ nhà.
  final bool isHostPortal;

  /// Cho biết màn hình đang được nhúng trong Cổng Quản trị viên hệ thống.
  final bool isAdminPortal;

  /// Khởi tạo `MessagesScreen`.
  const MessagesScreen({
    super.key,
    this.initialConversationId,
    this.isHostPortal = false,
    this.isAdminPortal = false,
  });

  @override
  ConsumerState<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends ConsumerState<MessagesScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  // CONFLICT-RESOLVED: Loại bỏ hằng số chuỗi trả lời nhanh tĩnh và danh sách Emoji cảm xúc thô vì đã dùng `AppLocalizations` động (từ develop) và `AppChatExpressions` dựa trên `LucideIcons` (từ HEAD).

  String? _selectedConversationId;
  String? _activeUserId;

  final Map<String, List<ChatMessageItem>> _messagesByConversation = {};
  final Map<String, MessagesPaginationMeta> _paginationByConversation = {};
  final Map<String, AppFailure> _messagesErrorByConversation = {};
  final Map<String, bool> _loadingMessagesByConversation = {};
  final Map<String, bool> _loadingHistoryByConversation = {};
  final Map<String, String> _draftsByConversation = {};
  final Map<String, double> _scrollOffsetByConversation = {};
  final Map<String, int> _unreadBelowByConversation = {};
  final Map<String, String> _typingUserByConversation = {};
  final Map<String, Timer> _typingTimers = {};
  final Map<String, DateTime> _lastTypingSentAt = {};
  final Map<String, ConversationItem> _conversationOverrides = {};
  final Map<String, String> _messageReactions = {};
  final Set<String> _expandedTimestampKeys = {};

  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _imagePicker = ImagePicker();

  late final AnimationController _timestampDragCtrl;
  double _horizontalDragOffset = 0.0;
  bool _showTimestampsPinned = false;
  String? _reactionActiveMsgKey;
  bool _isRecordingVoice = false;
  bool _isVoiceActionBusy = false;
  int _voiceRecordingSeconds = 0;
  Timer? _voiceTimer;
  // CONFLICT-RESOLVED: Giữ bộ ghi âm thực `ChatVoiceRecorderService` từ develop và mã biểu cảm không dùng Emoji (`'like'`) của HEAD.
  final ChatVoiceRecorderService _voiceRecorder = ChatVoiceRecorderService();
  String _chatQuickEmoji = 'like';

  bool _isSwitchingConversation = false;
  bool _isUserNearBottom = true;
  bool _isSplitViewLayout = false;
  int _localMessageSequence = 0;

  static const int _maxChatUploadBytes = 25 * 1024 * 1024;

  // Giải thuật suy luận kiểu MIME ảnh thực tế từ đuôi tên tệp (ưu tiên PNG/WebP/GIF, mặc định JPEG).
  static String _inferImageMimeType(String filename) {
    final lower = filename.trim().toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }

  // Giải thuật định dạng thời lượng ghi âm chuẩn `MM:SS` (ví dụ 75 giây -> `01:15`, tránh `00:75`).
  static String _formatVoiceDurationMmSs(int totalSeconds) {
    final safeSeconds = totalSeconds < 1 ? 1 : totalSeconds;
    final mins = (safeSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (safeSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  bool get _isEmbeddedPortal => widget.isHostPortal || widget.isAdminPortal;

  StreamSubscription<Map<String, dynamic>>? _socketMessageSub;
  StreamSubscription<Map<String, dynamic>>? _socketErrorSub;
  StreamSubscription<Map<String, dynamic>>? _socketTypingSub;
  StreamSubscription<Map<String, dynamic>>? _socketReactionSub;
  StreamSubscription<void>? _reconnectSub;
  MessagesViewModel? _cachedVm;

  List<ChatMessageItem> get _activeMessages {
    final id = _selectedConversationId;
    if (id == null || id.isEmpty) return const [];
    return _messagesByConversation[id] ?? const [];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timestampDragCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _selectedConversationId = widget.initialConversationId?.trim();
    _inputCtrl.addListener(_onInputChanged);
    _scrollController.addListener(_onScrollChanged);

    final vm = ref.read(messagesViewModelProvider);
    _cachedVm = vm;
    unawaited(vm.connectSocket());
    _socketMessageSub = vm.onMessageNew.listen(_onSocketMessage);
    _socketErrorSub = vm.onConversationError.listen(_onSocketError);
    _socketTypingSub = vm.onTyping.listen(_onSocketTyping);
    _socketReactionSub = vm.onMessageReaction.listen(_onSocketReaction);
    _reconnectSub = vm.onConnected.listen((_) => _onSocketReconnected());

    if (_selectedConversationId != null &&
        _selectedConversationId!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selectedConversationId != null) {
          _selectConversation(_selectedConversationId!);
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant MessagesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextConvId = widget.initialConversationId?.trim();
    final prevConvId = oldWidget.initialConversationId?.trim();
    if (nextConvId != prevConvId &&
        nextConvId != null &&
        nextConvId.isNotEmpty &&
        _selectedConversationId != nextConvId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _selectConversation(nextConvId);
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (state == AppLifecycleState.resumed) {
      final user = ref.read(authNotifierProvider).valueOrNull;
      if (user != null) {
        unawaited(ref.read(messagesViewModelProvider).connectSocket());
        _onSocketReconnected();
      }
    }
  }

  void _onInputChanged() {
    if (_isSwitchingConversation) return;
    final convId = _selectedConversationId;
    if (convId == null || convId.isEmpty) return;
    final currentText = _inputCtrl.text;
    if (currentText.isEmpty) {
      _draftsByConversation.remove(convId);
      _stopTypingIfNeeded(convId);
    } else {
      _draftsByConversation[convId] = currentText;
      _maybeEmitTyping(convId);
    }
  }

  // Giải thuật tiết lưu tín hiệu đang gõ văn bản (`typing` throttling) và phát tín hiệu dừng gõ tường minh:
  // Chỉ phát sự kiện `isTyping: true` tối đa 1 lần mỗi 2 giây trên cùng một `conversationId`;
  // khi xóa trắng ô nhập, gửi tin hoặc chuyển hội thoại thì gọi `_stopTypingIfNeeded` để tắt ngay trạng thái đang gõ ở máy đối phương.
  void _maybeEmitTyping(String conversationId) {
    final now = DateTime.now();
    final lastSent = _lastTypingSentAt[conversationId];
    if (lastSent != null &&
        now.difference(lastSent) < const Duration(seconds: 2)) {
      return;
    }
    _lastTypingSentAt[conversationId] = now;
    ref
        .read(messagesViewModelProvider)
        .sendTyping(conversationId, isTyping: true);
  }

  void _stopTypingIfNeeded(String conversationId) {
    if (_lastTypingSentAt.remove(conversationId) != null) {
      ref
          .read(messagesViewModelProvider)
          .sendTyping(conversationId, isTyping: false);
    }
  }

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final nearBottom = (pos.maxScrollExtent - pos.pixels) <= 120.0;
    final convId = _selectedConversationId;
    if (convId != null && convId.isNotEmpty) {
      _scrollOffsetByConversation[convId] = pos.pixels;
      if (nearBottom && (_unreadBelowByConversation[convId] ?? 0) > 0) {
        setState(() {
          _unreadBelowByConversation[convId] = 0;
        });
      }
    }
    _isUserNearBottom = nearBottom;
  }

  bool get _checkIsNearBottom {
    if (!_scrollController.hasClients) return _isUserNearBottom;
    final pos = _scrollController.position;
    return (pos.maxScrollExtent - pos.pixels) <= 120.0;
  }

  void _scrollToBottom({bool animate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      final disableAnimations =
          MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (animate && !disableAnimations) {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scrollController.jumpTo(target);
      }
      _isUserNearBottom = true;
      final convId = _selectedConversationId;
      if (convId != null) {
        _scrollOffsetByConversation[convId] = target;
        _unreadBelowByConversation[convId] = 0;
      }
    });
  }

  void _restoreOrInitScrollForConversation(
    String conversationId, {
    required bool hadSavedOffset,
    double? savedOffset,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _selectedConversationId != conversationId ||
          !_scrollController.hasClients) {
        return;
      }
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (hadSavedOffset && savedOffset != null) {
        final clamped = savedOffset.clamp(0.0, maxExtent);
        _scrollController.jumpTo(clamped);
        _isUserNearBottom = (maxExtent - clamped) <= 120.0;
      } else {
        _scrollController.jumpTo(maxExtent);
        _isUserNearBottom = true;
        _scrollOffsetByConversation[conversationId] = maxExtent;
      }
    });
  }

  void _clearStateForSessionChange() {
    if (_selectedConversationId != null &&
        _selectedConversationId!.isNotEmpty) {
      ref
          .read(messagesViewModelProvider)
          .leaveConversation(_selectedConversationId!);
    }
    for (final timer in _typingTimers.values) {
      timer.cancel();
    }
    _typingTimers.clear();
    _typingUserByConversation.clear();
    _messagesByConversation.clear();
    _paginationByConversation.clear();
    _messagesErrorByConversation.clear();
    _loadingMessagesByConversation.clear();
    _loadingHistoryByConversation.clear();
    _draftsByConversation.clear();
    _scrollOffsetByConversation.clear();
    _unreadBelowByConversation.clear();
    _conversationOverrides.clear();
    _messageReactions.clear();
    _expandedTimestampKeys.clear();
    _reactionActiveMsgKey = null;
    _voiceTimer?.cancel();
    unawaited(_voiceRecorder.cancel());
    _isRecordingVoice = false;
    _voiceRecordingSeconds = 0;
    _isSwitchingConversation = true;
    _inputCtrl.clear();
    _isSwitchingConversation = false;
    _selectedConversationId = null;
  }

  // Giải thuật đồng bộ bù sau khi kết nối lại Socket.IO (`_onSocketReconnected`):
  // Làm mới danh sách hộp thư và tải bù trang tin nhắn mới nhất của hội thoại đang mở,
  // hợp nhất qua `mergeAndSortMessages` để không làm mất các bong bóng lạc quan đang chờ gửi.
  void _onSocketReconnected() {
    if (!mounted) return;
    ref.invalidate(conversationsListProvider);
    final activeId = _selectedConversationId;
    if (activeId != null && activeId.isNotEmpty) {
      unawaited(_refreshActiveConversationMessages(activeId));
    }
  }

  Future<void> _refreshActiveConversationMessages(String conversationId) async {
    final currentUserId = ref.read(authNotifierProvider).valueOrNull?.id ?? '';
    if (!_isAuthorizedToAccessConversation(conversationId, currentUserId)) {
      return;
    }

    try {
      final result = await ref
          .read(messagesViewModelProvider)
          .getMessagesPaginated(conversationId);
      if (!mounted) return;
      final wasNearBottom =
          _selectedConversationId == conversationId && _checkIsNearBottom;
      setState(() {
        final existing = _messagesByConversation[conversationId] ?? const [];
        _messagesByConversation[conversationId] =
            ChatMessageItem.mergeAndSortMessages(
          existing,
          result.items,
          conversationId: conversationId,
        );
        final prevMeta = _paginationByConversation[conversationId];
        if (prevMeta == null || result.pagination.page >= prevMeta.page) {
          _paginationByConversation[conversationId] = result.pagination;
        }
        _messagesErrorByConversation.remove(conversationId);
      });
      if (_selectedConversationId == conversationId && wasNearBottom) {
        _scrollToBottom(animate: false);
      }
    } catch (_) {
      // Preserve already loaded messages on background reconnect refresh failure
    }
  }

  // Giải thuật xử lý lỗi phân quyền từ kênh Socket.IO (`conversation:error`):
  // Khi máy chủ từ chối quyền truy cập (`forbidden` / `unauthorized`), lập tức rời phòng lắng nghe,
  // xóa bộ nhớ đệm tin nhắn của hội thoại đó và gán `AuthFailure(403)`.
  void _onSocketError(Map<String, dynamic> payload) {
    if (!mounted) return;
    final convId = payload['conversationId']?.toString().trim() ?? '';
    final rawMessage = payload['message']?.toString().trim() ?? '';
    if (convId.isEmpty) return;

    final isForbidden = rawMessage.toLowerCase().contains('forbidden') ||
        rawMessage.toLowerCase().contains('unauthorized');
    if (isForbidden) {
      ref.read(messagesViewModelProvider).leaveConversation(convId);
      setState(() {
        _messagesByConversation.remove(convId);
        _loadingMessagesByConversation[convId] = false;
        _messagesErrorByConversation[convId] = const AuthFailure(
          'Bạn không có quyền truy cập cuộc trò chuyện này.',
          'FORBIDDEN',
          403,
        );
      });
    }
  }

  // Giải thuật hiển thị chỉ báo đối phương đang nhập văn bản tự động tắt sau 4 giây nếu không có xung mới.
  void _onSocketTyping(Map<String, dynamic> payload) {
    if (!mounted) return;
    final convId = payload['conversationId']?.toString().trim() ?? '';
    if (convId.isEmpty) return;

    final currentUserId = ref.read(authNotifierProvider).valueOrNull?.id ?? '';
    final senderId =
        (payload['userId'] ?? payload['senderId'] ?? '').toString().trim();
    if (senderId.isNotEmpty && senderId == currentUserId) return;

    final isTyping = payload['isTyping'] != false;
    final senderName =
        (payload['userName'] ?? payload['fullName'] ?? 'Đối phương')
            .toString()
            .trim();

    _typingTimers[convId]?.cancel();
    if (!isTyping) {
      if (_typingUserByConversation.containsKey(convId)) {
        setState(() {
          _typingUserByConversation.remove(convId);
        });
      }
      return;
    }

    setState(() {
      _typingUserByConversation[convId] =
          senderName.isNotEmpty ? senderName : 'Đối phương';
    });

    _typingTimers[convId] = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      setState(() {
        _typingUserByConversation.remove(convId);
      });
    });
  }

  // Giải thuật đồng bộ biểu cảm tin nhắn thời gian thực (`message:reaction`):
  // Cập nhật hoặc gỡ biểu cảm trên bong bóng tin nhắn tương ứng ngay khi đối phương thao tác.
  void _onSocketReaction(Map<String, dynamic> payload) {
    if (!mounted) return;
    final msgId = (payload['messageId'] ?? '').toString().trim();
    if (msgId.isEmpty) return;
    final reaction = (payload['reaction'] ?? '').toString().trim();
    setState(() {
      if (reaction.isEmpty) {
        _messageReactions.remove(msgId);
      } else {
        _messageReactions[msgId] = reaction;
      }
    });
  }

  // Giải thuật xử lý tin nhắn thời gian thực từ Socket.IO (`message:new`) và đối soát lạc quan:
  // Bước 1: Giải mã `SocketMessageEnvelope`, xác thực quyền thành viên (`canAccess` & `senderUserId`/`receiverUserId`).
  // Bước 2: Gọi `ChatMessageItem.mergeAndSortMessages` để khử trùng lặp với phản hồi HTTP `POST`
  //         và thu hồi bong bóng lạc quan đang chờ gửi (`isPending`) nếu là tin nhắn của chính mình phản xạ về.
  // Bước 3: Cập nhật tóm tắt hội thoại (`lastMessage`, `unreadCount`), tăng bộ đếm tin chưa đọc phía dưới
  //         nếu người dùng đang cuộn xem lịch sử cũ, hoặc tự động cuộn xuống đáy và gọi `_markReadQuietly`.
  void _onSocketMessage(Map<String, dynamic> payload) {
    if (!mounted) return;
    final envelope = SocketMessageEnvelope.fromJson(payload);
    final msg = envelope.message;
    if (msg == null || msg.id.isEmpty) return;

    final convId = envelope.conversationId.isNotEmpty
        ? envelope.conversationId
        : msg.conversationId;
    if (convId.isEmpty) return;

    final currentUserId = ref.read(authNotifierProvider).valueOrNull?.id ?? '';
    if (currentUserId.isEmpty) return;

    // Enforce thread authorization: ignore events for conversations belonging to another guest/host pair
    final patchConv = envelope.conversation;
    if (patchConv != null &&
        !patchConv.canAccess(currentUserId,
            isHostPortal: widget.isHostPortal)) {
      return;
    }
    if (envelope.receiverUserId != null &&
        envelope.senderUserId != null &&
        envelope.receiverUserId != currentUserId &&
        envelope.senderUserId != currentUserId) {
      return;
    }
    if (!_isAuthorizedToAccessConversation(convId, currentUserId)) {
      return;
    }

    final isSelectedConv = convId == _selectedConversationId;
    final wasNearBottom = isSelectedConv && _checkIsNearBottom;
    final isFromMe = msg.senderId.isNotEmpty && msg.senderId == currentUserId;

    final existingMsgs = _messagesByConversation[convId] ?? const [];
    final alreadyHadMessage = existingMsgs.any((m) => m.id == msg.id);

    final baseList =
        ref.read(conversationsListProvider).valueOrNull ?? const [];
    final existingConv = _conversationOverrides[convId] ??
        baseList.where((c) => c.id == convId).firstOrNull ??
        patchConv;

    setState(() {
      _typingUserByConversation.remove(convId);
      _messagesByConversation[convId] = ChatMessageItem.mergeAndSortMessages(
        existingMsgs,
        [msg],
        conversationId: convId,
      );

      if (isSelectedConv && !wasNearBottom && !isFromMe && !alreadyHadMessage) {
        _unreadBelowByConversation[convId] =
            (_unreadBelowByConversation[convId] ?? 0) + 1;
      }

      if (existingConv != null) {
        final nextUnread = isSelectedConv
            ? 0
            : (!isFromMe && !alreadyHadMessage
                ? existingConv.unreadCount + 1
                : existingConv.unreadCount);
        _conversationOverrides[convId] = existingConv.copyWith(
          lastMessage: msg.content,
          lastMessageAt: msg.createdAt,
          updatedAt: msg.createdAt,
          unreadCount: nextUnread,
        );
      }
    });

    if (isSelectedConv && (wasNearBottom || isFromMe)) {
      _scrollToBottom(animate: true);
    }

    if (isSelectedConv && !isFromMe) {
      unawaited(_markReadQuietly(convId));
    }
    if (existingConv == null) {
      ref.invalidate(conversationsListProvider);
    }
  }

  bool _isAuthorizedToAccessConversation(
    String conversationId,
    String currentUserId,
  ) {
    if (currentUserId.trim().isEmpty) return false;
    final baseList =
        ref.read(conversationsListProvider).valueOrNull ?? const [];
    final known = _conversationOverrides[conversationId] ??
        baseList.where((c) => c.id == conversationId).firstOrNull;
    if (known != null) {
      return known.canAccess(
        currentUserId,
        isHostPortal: widget.isHostPortal,
      );
    }
    return true;
  }

  // Giải thuật kiểm tra màn hình trò chuyện có đang hiển thị thực tế ở tiền cảnh hay không
  // để ngăn việc tự động đánh dấu đã đọc (`markRead`) khi ứng dụng chạy nền hoặc tab bị ẩn trong IndexedStack.
  bool get _isForegroundVisible {
    if (!mounted) return false;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return false;
    }
    return TickerMode.valuesOf(context).enabled;
  }

  Future<void> _markReadQuietly(String conversationId) async {
    final trimmedId = conversationId.trim();
    if (trimmedId.isEmpty ||
        !_isForegroundVisible ||
        _selectedConversationId != trimmedId) {
      return;
    }
    try {
      final res = await ref
          .read(messagesViewModelProvider)
          .markConversationRead(trimmedId);
      if (!mounted) return;
      final baseList =
          ref.read(conversationsListProvider).valueOrNull ?? const [];
      final existing = _conversationOverrides[trimmedId] ??
          baseList.where((c) => c.id == trimmedId).firstOrNull;
      if (existing != null) {
        setState(() {
          _conversationOverrides[trimmedId] = existing.copyWith(
            unreadCount: res.unreadCount,
          );
        });
      }
      ref.invalidate(conversationsListProvider);
    } catch (_) {
      // Non-fatal if read receipt fails
    }
  }

  void _saveDraftAndScrollBeforeLeaving(String? oldConversationId) {
    if (oldConversationId == null || oldConversationId.isEmpty) return;
    final text = _inputCtrl.text;
    if (text.isEmpty) {
      _draftsByConversation.remove(oldConversationId);
    } else {
      _draftsByConversation[oldConversationId] = text;
    }
    if (_scrollController.hasClients) {
      _scrollOffsetByConversation[oldConversationId] =
          _scrollController.position.pixels;
    }
  }

  void _loadDraftForConversation(String? nextConversationId) {
    _isSwitchingConversation = true;
    final draft = nextConversationId != null
        ? (_draftsByConversation[nextConversationId] ?? '')
        : '';
    _inputCtrl.value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    );
    _isSwitchingConversation = false;
  }

  void _cancelActiveVoiceRecordingQuietly() {
    if (!_isRecordingVoice) return;
    _voiceTimer?.cancel();
    unawaited(_voiceRecorder.cancel());
    _isRecordingVoice = false;
    _voiceRecordingSeconds = 0;
  }

  void _leaveActiveConversationToInbox() {
    final prevId = _selectedConversationId;
    _saveDraftAndScrollBeforeLeaving(prevId);
    _cancelActiveVoiceRecordingQuietly();
    if (prevId != null && prevId.isNotEmpty) {
      ref.read(messagesViewModelProvider).leaveConversation(prevId);
    }
    setState(() {
      _selectedConversationId = null;
    });
    if (!_isEmbeddedPortal) {
      final router = GoRouter.maybeOf(context);
      final currentUri = router?.routeInformationProvider.value.uri;
      if (currentUri != null &&
          currentUri.queryParameters.containsKey('conversationId')) {
        router!.go(currentUri.path);
      }
    }
  }

  // Giải thuật chuyển đổi cuộc trò chuyện đang mở (`_selectConversation`):
  // Hủy phiên ghi âm đang dang dở (tránh gửi nhầm sang hội thoại mới), lưu bản nháp và vị trí cuộn của hội thoại cũ,
  // rời phòng Socket cũ, kiểm tra quyền truy cập hội thoại mới, khôi phục bản nháp & bộ nhớ đệm tức thì,
  // tham gia phòng Socket mới, tải trang đầu lịch sử và đánh dấu đã đọc nếu hội thoại vẫn đang ở tiền cảnh.
  Future<void> _selectConversation(
    String conversationId, {
    bool forceReload = false,
  }) async {
    final trimmedId = conversationId.trim();
    if (!mounted || trimmedId.isEmpty) return;

    final prevId = _selectedConversationId;
    if (prevId != null && prevId != trimmedId) {
      _stopTypingIfNeeded(prevId);
      _saveDraftAndScrollBeforeLeaving(prevId);
      _cancelActiveVoiceRecordingQuietly();
      ref.read(messagesViewModelProvider).leaveConversation(prevId);
    }

    _loadDraftForConversation(trimmedId);
    final hadSavedOffset = _scrollOffsetByConversation.containsKey(trimmedId);
    final savedOffset = _scrollOffsetByConversation[trimmedId];

    final currentUserId = ref.read(authNotifierProvider).valueOrNull?.id ?? '';
    if (!_isAuthorizedToAccessConversation(trimmedId, currentUserId)) {
      ref.read(messagesViewModelProvider).leaveConversation(trimmedId);
      setState(() {
        _selectedConversationId = trimmedId;
        _loadingMessagesByConversation[trimmedId] = false;
        _messagesByConversation.remove(trimmedId);
        _messagesErrorByConversation[trimmedId] = const AuthFailure(
          'Bạn không có quyền truy cập cuộc trò chuyện này.',
          'FORBIDDEN',
          403,
        );
      });
      return;
    }

    final existingCached = _messagesByConversation[trimmedId];
    final showFullLoading =
        forceReload || existingCached == null || existingCached.isEmpty;

    setState(() {
      _selectedConversationId = trimmedId;
      _messagesErrorByConversation.remove(trimmedId);
      if (showFullLoading) {
        _loadingMessagesByConversation[trimmedId] = true;
      }
      final baseList =
          ref.read(conversationsListProvider).valueOrNull ?? const [];
      final existingConv = _conversationOverrides[trimmedId] ??
          baseList.where((c) => c.id == trimmedId).firstOrNull;
      if (existingConv != null && existingConv.unreadCount > 0) {
        _conversationOverrides[trimmedId] =
            existingConv.copyWith(unreadCount: 0);
      }
    });

    if (!showFullLoading && existingCached.isNotEmpty) {
      _restoreOrInitScrollForConversation(
        trimmedId,
        hadSavedOffset: hadSavedOffset,
        savedOffset: savedOffset,
      );
    }

    final vm = ref.read(messagesViewModelProvider);
    vm.joinConversation(trimmedId);

    try {
      final paginated = await ref
          .read(messagesViewModelProvider)
          .getMessagesPaginated(trimmedId);
      if (!mounted) return;
      setState(() {
        final currentMsgs = _messagesByConversation[trimmedId] ?? const [];
        _messagesByConversation[trimmedId] =
            ChatMessageItem.mergeAndSortMessages(
          currentMsgs,
          paginated.items,
          conversationId: trimmedId,
        );
        _paginationByConversation[trimmedId] = paginated.pagination;
        _loadingMessagesByConversation[trimmedId] = false;
        _messagesErrorByConversation.remove(trimmedId);
      });
      if (_selectedConversationId == trimmedId) {
        _restoreOrInitScrollForConversation(
          trimmedId,
          hadSavedOffset: hadSavedOffset,
          savedOffset: savedOffset,
        );
      }
      await _markReadQuietly(trimmedId);
    } catch (e) {
      if (!mounted) return;
      final failure = MessagesViewModel.mapError(e);
      if (failure is AuthFailure || failure is NotFoundFailure) {
        vm.leaveConversation(trimmedId);
      }
      setState(() {
        _loadingMessagesByConversation[trimmedId] = false;
        _messagesErrorByConversation[trimmedId] = failure;
      });
    }
  }

  // Giải thuật phân trang ngược tải thêm tin nhắn cũ (`_loadMoreHistory`) giữ nguyên điểm neo cuộn:
  // Ghi nhận `beforeMaxExtent` và `beforePixels` trước khi ghép tin nhắn cũ bằng `prependOlderMessages`,
  // sau khi khung hình dựng xong thì bù trừ độ chênh lệch chiều cao `delta = afterMaxExtent - beforeMaxExtent`
  // vào vị trí cuộn để khung nhìn của người dùng không bị giật nhảy lên đầu trang.
  Future<void> _loadMoreHistory(String conversationId) async {
    if (_loadingHistoryByConversation[conversationId] == true) return;
    final meta = _paginationByConversation[conversationId];
    if (meta == null || !meta.hasNext) return;

    setState(() {
      _loadingHistoryByConversation[conversationId] = true;
    });

    final beforeMaxExtent = _scrollController.hasClients
        ? _scrollController.position.maxScrollExtent
        : 0.0;
    final beforePixels =
        _scrollController.hasClients ? _scrollController.position.pixels : 0.0;

    try {
      final nextPage = meta.page + 1;
      final result =
          await ref.read(messagesViewModelProvider).getMessagesPaginated(
                conversationId,
                page: nextPage,
                limit: meta.limit,
              );
      if (!mounted) return;
      setState(() {
        final existing = _messagesByConversation[conversationId] ?? const [];
        _messagesByConversation[conversationId] =
            ChatMessageItem.prependOlderMessages(
          result.items,
          existing,
          conversationId: conversationId,
        );
        _paginationByConversation[conversationId] = result.pagination;
        _loadingHistoryByConversation[conversationId] = false;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _selectedConversationId != conversationId ||
            !_scrollController.hasClients) {
          return;
        }
        final afterMaxExtent = _scrollController.position.maxScrollExtent;
        final delta = math.max(0.0, afterMaxExtent - beforeMaxExtent);
        final target = (beforePixels + delta).clamp(0.0, afterMaxExtent);
        _scrollController.jumpTo(target);
        _scrollOffsetByConversation[conversationId] = target;
      });
    } catch (e) {
      if (!mounted) return;
      final failure = MessagesViewModel.mapError(e);
      setState(() {
        _loadingHistoryByConversation[conversationId] = false;
      });
      AppToast.show(context, failure.message, type: AppToastType.error);
    }
  }

  Future<void> _sendMessage() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    await _sendDirectContent(text, clearInput: true);
  }

  // Giải thuật khởi tạo bong bóng tin nhắn lạc quan (Optimistic UI Send):
  // Chấp nhận `conversationId` đích chụp cố định trước các thao tác bất đồng bộ (upload ảnh/ghi âm)
  // để tuyệt đối không gửi nhầm tin nhắn sang hội thoại mới nếu người dùng vừa đổi cuộc trò chuyện.
  Future<void> _sendDirectContent(
    String rawContent, {
    String? conversationId,
    bool clearInput = false,
    String messageType = 'text',
    List<Map<String, dynamic>>? attachments,
  }) async {
    final convId = (conversationId ?? _selectedConversationId)?.trim();
    final text = rawContent.trim();
    if (convId == null ||
        convId.isEmpty ||
        (text.isEmpty && (attachments == null || attachments.isEmpty))) {
      return;
    }

    final currentUserId = ref.read(authNotifierProvider).valueOrNull?.id ?? '';
    if (currentUserId.isEmpty) return;

    if (!_isAuthorizedToAccessConversation(convId, currentUserId)) {
      AppToast.show(
        context,
        'Bạn không có quyền gửi tin nhắn trong cuộc trò chuyện này.',
        type: AppToastType.error,
      );
      return;
    }

    final localId =
        'local_${DateTime.now().microsecondsSinceEpoch}_${++_localMessageSequence}';
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final pendingMessage = ChatMessageItem(
      id: localId,
      localId: localId,
      conversationId: convId,
      senderId: currentUserId,
      content: text,
      messageType: messageType,
      attachments: attachments != null
          ? attachments
              .map((a) => (a['url'] ?? '').toString())
              .where((s) => s.isNotEmpty)
              .toList()
          : const [],
      createdAt: nowIso,
      status: MessageDeliveryStatus.sending,
    );

    if (clearInput && convId == _selectedConversationId) {
      _stopTypingIfNeeded(convId);
      _isSwitchingConversation = true;
      _inputCtrl.clear();
      _isSwitchingConversation = false;
      _draftsByConversation.remove(convId);
    }

    setState(() {
      final currentList = _messagesByConversation[convId] ?? const [];
      _messagesByConversation[convId] = ChatMessageItem.mergeAndSortMessages(
        currentList,
        [pendingMessage],
        conversationId: convId,
      );
    });
    if (convId == _selectedConversationId) {
      _scrollToBottom(animate: true);
    }

    await _dispatchMessageRequest(
      conversationId: convId,
      localId: localId,
      content: text,
      messageType: messageType,
      attachments: attachments,
    );
  }

  _ChatPortalRole _resolveChatRole(User? user, ConversationItem conv) {
    if (widget.isAdminPortal || (user?.isAdmin ?? false)) {
      return _ChatPortalRole.admin;
    }
    if (widget.isHostPortal && (user?.isHost ?? false)) {
      return _ChatPortalRole.host;
    }
    final uid = user?.id.trim() ?? '';
    if ((user?.isHost ?? false) &&
        uid.isNotEmpty &&
        conv.hostId.trim().isNotEmpty) {
      return conv.hostId.trim() == uid
          ? _ChatPortalRole.host
          : _ChatPortalRole.guest;
    }
    return _ChatPortalRole.guest;
  }

  AppLocalizations get _currentL10n =>
      lookupAppLocalizations(Locale(ref.read(localeProvider)));

  List<String> _quickRepliesForRole(_ChatPortalRole role,
      [AppLocalizations? l10n]) {
    final loc = l10n ?? _currentL10n;
    switch (role) {
      case _ChatPortalRole.admin:
        return [
          loc.chatQuickReplyAdmin1,
          loc.chatQuickReplyAdmin2,
          loc.chatQuickReplyAdmin3,
          loc.chatQuickReplyAdmin4,
        ];
      case _ChatPortalRole.host:
        return [
          loc.chatQuickReplyHost1,
          loc.chatQuickReplyHost2,
          loc.chatQuickReplyHost3,
          loc.chatQuickReplyHost4,
        ];
      case _ChatPortalRole.guest:
        return [
          loc.chatQuickReplyGuest1,
          loc.chatQuickReplyGuest2,
          loc.chatQuickReplyGuest3,
          loc.chatQuickReplyGuest4,
        ];
    }
  }

  void _applyQuickReply(String text) {
    _inputCtrl.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _inputFocusNode.requestFocus();
  }

  Future<void> _openCameraChat() async {
    final targetConvId = _selectedConversationId;
    final targetUserId = ref.read(authNotifierProvider).valueOrNull?.id;
    if (targetConvId == null ||
        targetConvId.isEmpty ||
        targetUserId == null ||
        targetUserId.isEmpty) {
      return;
    }
    final l10n = _currentL10n;
    try {
      final file = await _imagePicker.pickImage(
        source: ImageSource.camera,
        imageQuality: 82,
      );
      if (!mounted || file == null) return;
      if (ref.read(authNotifierProvider).valueOrNull?.id != targetUserId) {
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty || bytes.length > _maxChatUploadBytes) {
        AppToast.show(
          context,
          'Tệp ảnh không hợp lệ hoặc vượt quá giới hạn 25 MB.',
          type: AppToastType.warning,
        );
        return;
      }
      final filename = file.name.isNotEmpty
          ? file.name
          : 'camera_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final contentType = _inferImageMimeType(filename);
      AppToast.show(
        context,
        l10n.chatToastUploadingPhoto,
        type: AppToastType.info,
      );
      final result = await ref.read(messagesViewModelProvider).uploadChatMedia(
            bytes: bytes,
            filename: filename,
            contentType: contentType,
          );
      if (!mounted ||
          ref.read(authNotifierProvider).valueOrNull?.id != targetUserId) {
        return;
      }
      await _sendDirectContent(
        '',
        conversationId: targetConvId,
        messageType: 'image',
        attachments: [
          {
            'url': result.publicUrl,
            'type': contentType,
            'name': filename,
          }
        ],
      );
    } catch (e) {
      if (!mounted) return;
      final failure = MessagesViewModel.mapError(e);
      AppToast.show(context, failure.message, type: AppToastType.error);
    }
  }

  Future<void> _pickAndSendChatImage() async {
    final targetConvId = _selectedConversationId;
    final targetUserId = ref.read(authNotifierProvider).valueOrNull?.id;
    if (targetConvId == null ||
        targetConvId.isEmpty ||
        targetUserId == null ||
        targetUserId.isEmpty) {
      return;
    }
    final l10n = _currentL10n;
    try {
      final file = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );
      if (!mounted || file == null) return;
      if (ref.read(authNotifierProvider).valueOrNull?.id != targetUserId) {
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty || bytes.length > _maxChatUploadBytes) {
        AppToast.show(
          context,
          'Tệp ảnh không hợp lệ hoặc vượt quá giới hạn 25 MB.',
          type: AppToastType.warning,
        );
        return;
      }
      final filename = file.name.isNotEmpty
          ? file.name
          : 'gallery_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final contentType = _inferImageMimeType(filename);
      AppToast.show(
        context,
        l10n.chatToastUploadingPhoto,
        type: AppToastType.info,
      );
      final result = await ref.read(messagesViewModelProvider).uploadChatMedia(
            bytes: bytes,
            filename: filename,
            contentType: contentType,
          );
      if (!mounted ||
          ref.read(authNotifierProvider).valueOrNull?.id != targetUserId) {
        return;
      }
      await _sendDirectContent(
        '',
        conversationId: targetConvId,
        messageType: 'image',
        attachments: [
          {
            'url': result.publicUrl,
            'type': contentType,
            'name': filename,
          }
        ],
      );
    } catch (e) {
      if (!mounted) return;
      final failure = MessagesViewModel.mapError(e);
      AppToast.show(context, failure.message, type: AppToastType.error);
    }
  }

  Future<void> _toggleVoiceRecording() async {
    if (_isVoiceActionBusy) return;
    final targetConvId = _selectedConversationId;
    final targetUserId = ref.read(authNotifierProvider).valueOrNull?.id;
    if (targetConvId == null ||
        targetConvId.isEmpty ||
        targetUserId == null ||
        targetUserId.isEmpty) {
      return;
    }
    final l10n = _currentL10n;
    if (_isRecordingVoice) {
      _isVoiceActionBusy = true;
      final sec = _voiceRecordingSeconds;
      _voiceTimer?.cancel();
      setState(() {
        _isRecordingVoice = false;
        _voiceRecordingSeconds = 0;
      });
      unawaited(() async {
        try {
          if (!mounted) return;
          AppToast.show(
            context,
            l10n.chatToastUploadingVoice,
            type: AppToastType.info,
          );

          final recordedResult = await _voiceRecorder.stop();
          if (recordedResult == null || recordedResult.bytes.isEmpty) {
            if (!mounted) return;
            AppToast.show(
              context,
              l10n.chatToastMicNoAudio,
              type: AppToastType.warning,
            );
            return;
          }
          if (recordedResult.bytes.length > _maxChatUploadBytes) {
            if (!mounted) return;
            AppToast.show(
              context,
              'Bản ghi âm vượt quá giới hạn dung lượng 25 MB.',
              type: AppToastType.warning,
            );
            return;
          }

          final Uint8List audioBytes = recordedResult.bytes;
          final String filename = recordedResult.filename;
          final String contentType = recordedResult.contentType;
          final int recordedSeconds = recordedResult.durationSeconds > 0
              ? recordedResult.durationSeconds
              : (sec > 0 ? sec : 1);

          final result =
              await ref.read(messagesViewModelProvider).uploadChatMedia(
                    bytes: audioBytes,
                    filename: filename,
                    contentType: contentType,
                  );
          if (!mounted ||
              ref.read(authNotifierProvider).valueOrNull?.id != targetUserId) {
            return;
          }
          await _sendDirectContent(
            '${_currentL10n.chatVoiceMessage} (${_formatVoiceDurationMmSs(recordedSeconds)})',
            conversationId: targetConvId,
            messageType: 'file',
            attachments: [
              {
                'url': result.publicUrl,
                'type': contentType,
                'name': filename,
              }
            ],
          );
        } catch (e) {
          if (!mounted) return;
          final failure = MessagesViewModel.mapError(e);
          AppToast.show(
            context,
            'Tải âm thanh lên R2 thất bại: ${failure.message}',
            type: AppToastType.error,
          );
        } finally {
          _isVoiceActionBusy = false;
        }
      }());
    } else {
      _isVoiceActionBusy = true;
      try {
        final started = await _voiceRecorder.start();
        if (!started) {
          if (!mounted) return;
          AppToast.show(
            context,
            'Không thể truy cập Micro. Vui lòng cấp quyền Microphone trên trình duyệt / thiết bị.',
            type: AppToastType.warning,
          );
          return;
        }
        if (!mounted || _selectedConversationId != targetConvId) {
          unawaited(_voiceRecorder.cancel());
          return;
        }

        setState(() {
          _isRecordingVoice = true;
          _voiceRecordingSeconds = 0;
        });
        _voiceTimer?.cancel();
        _voiceTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
          if (!mounted) {
            timer.cancel();
            return;
          }
          setState(() {
            _voiceRecordingSeconds++;
          });
        });
      } finally {
        _isVoiceActionBusy = false;
      }
    }
  }

  // CONFLICT-RESOLVED: Sử dụng các mẫu câu phản hồi nhanh đa ngôn ngữ `AppLocalizations` từ develop kết hợp `LucideIcons` của HEAD.
  void _showChatMoreOptions(
    _ChatPortalRole role,
    ConversationItem conv, [
    AppLocalizations? l10n,
  ]) {
    final loc = l10n ?? _currentL10n;
    final templates =
        <({IconData icon, String title, String subtitle, String content})>[
      switch (role) {
        _ChatPortalRole.admin => (
            icon: LucideIcons.shieldCheck,
            title: loc.chatTplAdminDocsTitle,
            subtitle: loc.chatTplAdminDocsSubtitle,
            content: loc.chatTplAdminDocsContent,
          ),
        _ChatPortalRole.host => (
            icon: LucideIcons.mapPin,
            title: loc.chatTplHostLocationTitle,
            subtitle: loc.chatTplHostLocationSubtitle,
            content: loc.chatTplHostLocationContent(conv.listingTitle),
          ),
        _ChatPortalRole.guest => (
            icon: LucideIcons.calendarCheck,
            title: loc.chatTplGuestInquiryTitle,
            subtitle: loc.chatTplGuestInquirySubtitle,
            content: loc.chatTplGuestInquiryContent,
          ),
      },
      switch (role) {
        _ChatPortalRole.admin => (
            icon: LucideIcons.clipboardCheck,
            title: loc.chatTplAdminReviewTitle,
            subtitle: loc.chatTplAdminReviewSubtitle,
            content: loc.chatTplAdminReviewContent,
          ),
        _ChatPortalRole.host => (
            icon: LucideIcons.clock,
            title: loc.chatTplHostCheckinTitle,
            subtitle: loc.chatTplHostCheckinSubtitle,
            content: loc.chatTplHostCheckinContent,
          ),
        _ChatPortalRole.guest => (
            icon: LucideIcons.clock,
            title: loc.chatTplGuestCheckinTitle,
            subtitle: loc.chatTplGuestCheckinSubtitle,
            content: loc.chatTplGuestCheckinContent,
          ),
      },
      switch (role) {
        _ChatPortalRole.admin => (
            icon: LucideIcons.lifeBuoy,
            title: loc.chatTplAdminPolicyTitle,
            subtitle: loc.chatTplAdminPolicySubtitle,
            content: loc.chatTplAdminPolicyContent,
          ),
        _ChatPortalRole.host => (
            icon: LucideIcons.fileText,
            title: loc.chatTplHostHouseRulesTitle,
            subtitle: loc.chatTplHostHouseRulesSubtitle,
            content: loc.chatTplHostHouseRulesContent,
          ),
        _ChatPortalRole.guest => (
            icon: LucideIcons.flame,
            title: loc.chatTplGuestAmenitiesTitle,
            subtitle: loc.chatTplGuestAmenitiesSubtitle,
            content: loc.chatTplGuestAmenitiesContent,
          ),
      },
    ];

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surfaceBase,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        LucideIcons.plus,
                        size: 18,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        loc.chatExtensionsAndTemplatesTitle,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        unawaited(_openCameraChat());
                      },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 44),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(LucideIcons.camera, size: 16),
                      label: Text(loc.chatCamera),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        unawaited(_pickAndSendChatImage());
                      },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 44),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(LucideIcons.image, size: 16),
                      label: Text(loc.chatGalleryLabel),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _toggleVoiceRecording();
                      },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 44),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(LucideIcons.mic, size: 16),
                      label: Text(loc.chatVoiceMessage),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Divider(height: 1, color: AppColors.borderSoft),
                const SizedBox(height: 6),
                for (final tpl in templates)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: Icon(tpl.icon, color: AppColors.primary, size: 20),
                    title: Text(
                      tpl.title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textStrong,
                      ),
                    ),
                    subtitle: Text(
                      tpl.subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      unawaited(_sendDirectContent(tpl.content));
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showEmojiSelector([AppLocalizations? l10n]) {
    final loc = l10n ?? _currentL10n;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surfaceBase,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  loc.chatSelectEmojiTitle,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 15),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: kAppChatExpressionTokens.map((item) {
                    return ActionChip(
                      avatar: Icon(
                        item.icon,
                        size: 18,
                        color: AppColors.primary,
                      ),
                      label: Text(item.label),
                      onPressed: () {
                        Navigator.pop(ctx);
                        final current = _inputCtrl.text;
                        final next = current.isEmpty
                            ? item.sendText
                            : '$current ${item.sendText}';
                        _inputCtrl.value = TextEditingValue(
                          text: next,
                          selection:
                              TextSelection.collapsed(offset: next.length),
                        );
                        _inputFocusNode.requestFocus();
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _chooseQuickEmoji([AppLocalizations? l10n]) {
    final loc = l10n ?? _currentL10n;
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text(loc.chatSelectQuickEmojiTitle),
          content: Wrap(
            spacing: 12,
            runSpacing: 10,
            children: kAppQuickChatOptions.map((item) {
              final isSelected = _chatQuickEmoji == item.code;
              return Tooltip(
                message: item.label,
                child: InkWell(
                  onTap: () {
                    setState(() => _chatQuickEmoji = item.code);
                    Navigator.pop(ctx);
                  },
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color:
                          isSelected ? AppColors.brandSoft : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      item.icon,
                      size: 24,
                      color:
                          isSelected ? AppColors.primary : AppColors.iconStrong,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      },
    );
  }

  Future<void> _retryFailedMessage(ChatMessageItem failedMsg) async {
    final convId = failedMsg.conversationId;
    final localId = failedMsg.localId ?? failedMsg.id;

    setState(() {
      final currentList = _messagesByConversation[convId] ?? const [];
      _messagesByConversation[convId] = currentList.map((m) {
        if (m.id == failedMsg.id || m.localId == localId) {
          return m.copyWith(
            status: MessageDeliveryStatus.sending,
            clearError: true,
          );
        }
        return m;
      }).toList();
    });

    await _dispatchMessageRequest(
      conversationId: convId,
      localId: localId,
      content: failedMsg.content,
      messageType: failedMsg.messageType,
      attachments: failedMsg.attachments.map((u) => {'url': u}).toList(),
    );
  }

  void _removeFailedMessage(ChatMessageItem failedMsg) {
    final convId = failedMsg.conversationId;
    setState(() {
      final currentList = _messagesByConversation[convId] ?? const [];
      _messagesByConversation[convId] = currentList
          .where((m) => m.id != failedMsg.id && m.localId != failedMsg.id)
          .toList();
    });
  }

  // Giải thuật gửi tin nhắn qua HTTP và đối soát hai chiều với Socket.IO (`_dispatchMessageRequest`):
  // - Khi `sendMessage` thành công: gắn `localId` vào bản ghi trả về và gọi `mergeAndSortMessages(..., replaceLocalId: localId)`
  //   để thay thế bong bóng tạm bằng bản ghi chuẩn của máy chủ (hoặc hợp nhất êm nếu sự kiện Socket.IO đã đến trước).
  // - Khi gặp lỗi mạng/máy chủ: chuyển trạng thái bong bóng tương ứng sang `MessageDeliveryStatus.failed` để cho phép gửi lại.
  Future<void> _dispatchMessageRequest({
    required String conversationId,
    required String localId,
    required String content,
    String messageType = 'text',
    List<Map<String, dynamic>>? attachments,
  }) async {
    try {
      final sent = await ref.read(messagesViewModelProvider).sendMessage(
            conversationId: conversationId,
            content: content,
            messageType: messageType,
            attachments: attachments,
          );
      if (!mounted) return;
      final confirmed = sent.copyWith(
        status: MessageDeliveryStatus.sent,
        localId: localId,
      );
      final baseList =
          ref.read(conversationsListProvider).valueOrNull ?? const [];
      final existing = _conversationOverrides[conversationId] ??
          baseList.where((c) => c.id == conversationId).firstOrNull;
      setState(() {
        final currentList = _messagesByConversation[conversationId] ?? const [];
        _messagesByConversation[conversationId] =
            ChatMessageItem.mergeAndSortMessages(
          currentList,
          [confirmed],
          conversationId: conversationId,
          replaceLocalId: localId,
        );

        if (existing != null) {
          _conversationOverrides[conversationId] = existing.copyWith(
            lastMessage: confirmed.content,
            lastMessageAt: confirmed.createdAt,
            updatedAt: confirmed.createdAt,
            unreadCount: 0,
          );
        }
      });
      if (_selectedConversationId == conversationId && _checkIsNearBottom) {
        _scrollToBottom(animate: false);
      }
      if (existing == null) {
        ref.invalidate(conversationsListProvider);
      }
    } catch (e) {
      if (!mounted) return;
      final failure = MessagesViewModel.mapError(e);
      setState(() {
        final currentList = _messagesByConversation[conversationId] ?? const [];
        _messagesByConversation[conversationId] = currentList.map((m) {
          if (m.id == localId || m.localId == localId) {
            return m.copyWith(
              status: MessageDeliveryStatus.failed,
              errorMessage: failure.message,
            );
          }
          return m;
        }).toList();
      });
      AppToast.show(context, failure.message, type: AppToastType.error);
    }
  }

  // Giải thuật tổng hợp danh sách hội thoại hiển thị (`_effectiveConversations`):
  // Lọc các hội thoại người dùng được phép truy cập theo vai trò cổng, áp dụng các bản vá thời gian thực
  // từ `_conversationOverrides` và sắp xếp giảm dần theo thời điểm hoạt động mới nhất (`lastMessageAt` / `updatedAt`).
  List<ConversationItem> _effectiveConversations(
    List<ConversationItem> rawList,
    String currentUserId,
  ) {
    final authorized = rawList.where((item) {
      return item.canAccess(
        currentUserId,
        isHostPortal: widget.isHostPortal,
      );
    });

    final merged = authorized.map((item) {
      final override = _conversationOverrides[item.id];
      if (override == null) return item;
      final serverTime =
          DateTime.tryParse(item.lastMessageAt ?? item.updatedAt ?? '');
      final overrideTime =
          DateTime.tryParse(override.lastMessageAt ?? override.updatedAt ?? '');
      // Ưu tiên dữ liệu máy chủ mới hơn bản vá cục bộ để không giữ trạng thái cũ sau pull-to-refresh/reconnect.
      if (serverTime != null &&
          overrideTime != null &&
          serverTime.isAfter(overrideTime)) {
        return item;
      }
      return item.copyWith(
        lastMessage: override.lastMessage ?? item.lastMessage,
        lastMessageAt: override.lastMessageAt ?? item.lastMessageAt,
        updatedAt: override.updatedAt ?? item.updatedAt,
        unreadCount: override.unreadCount,
        otherParticipantName:
            item.otherParticipantName ?? override.otherParticipantName,
        otherParticipantAvatar:
            item.otherParticipantAvatar ?? override.otherParticipantAvatar,
      );
    }).toList();

    merged.sort((a, b) {
      final tA = DateTime.tryParse(a.lastMessageAt ?? a.updatedAt ?? '');
      final tB = DateTime.tryParse(b.lastMessageAt ?? b.updatedAt ?? '');
      if (tA != null && tB != null) {
        return tB.compareTo(tA);
      }
      if (tA != null && tB == null) return -1;
      if (tA == null && tB != null) return 1;
      return 0;
    });
    return merged;
  }

  String _errorTitleFor(Object error, [AppLocalizations? l10n]) {
    final loc = l10n ?? _currentL10n;
    if (error is NetworkFailure) return loc.chatErrorNetwork;
    if (error is AuthFailure) {
      return error.statusCode == 403
          ? loc.chatErrorForbidden
          : loc.chatErrorUnauthorized;
    }
    if (error is NotFoundFailure) return loc.chatErrorNotFound;
    if (error is RateLimitFailure) return loc.chatErrorRateLimit;
    if (error is ServerFailure) return loc.chatErrorServer;
    if (error is ValidationFailure) return loc.chatErrorValidation;
    return loc.chatErrorGeneric;
  }

  String _formatTimestamp(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    final dt = DateTime.tryParse(raw.trim())?.toLocal();
    if (dt == null) return '';
    final now = DateTime.now();
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return '${twoDigits(dt.hour)}:${twoDigits(dt.minute)}';
    }
    return '${twoDigits(dt.day)}/${twoDigits(dt.month)} ${twoDigits(dt.hour)}:${twoDigits(dt.minute)}';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_selectedConversationId != null &&
        _selectedConversationId!.isNotEmpty) {
      _cachedVm?.leaveConversation(_selectedConversationId!);
    }
    for (final timer in _typingTimers.values) {
      timer.cancel();
    }
    _typingTimers.clear();
    _voiceTimer?.cancel();
    _voiceRecorder.dispose();
    _socketMessageSub?.cancel();
    _socketErrorSub?.cancel();
    _socketTypingSub?.cancel();
    _socketReactionSub?.cancel();
    _reconnectSub?.cancel();
    _inputCtrl.removeListener(_onInputChanged);
    _scrollController.removeListener(_onScrollChanged);
    _timestampDragCtrl.dispose();
    _inputFocusNode.dispose();
    _inputCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = lookupAppLocalizations(Locale(ref.watch(localeProvider)));
    ref.listen<AsyncValue<User?>>(authNotifierProvider, (prev, next) {
      final prevUser = prev?.valueOrNull;
      final nextUser = next.valueOrNull;
      if (nextUser == null ||
          (prevUser != null && prevUser.id != nextUser.id)) {
        _clearStateForSessionChange();
      }
    });

    final user = ref.watch(authNotifierProvider).valueOrNull;
    if (user == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          children: [
            if (!_isEmbeddedPortal)
              const AppSearchHeader(currentPath: '/messages'),
            Expanded(
              child: AppEmptyView(
                icon: LucideIcons.messageSquare,
                title: l10n.chatLoginTitle,
                description: l10n.chatLoginDescription,
                actionText: l10n.chatLoginAction,
                onAction: () => context.push('/dang-nhap'),
              ),
            ),
          ],
        ),
      );
    }

    if (_activeUserId != user.id) {
      _activeUserId = user.id;
    }

    final convsAsync = ref.watch(conversationsListProvider);
    final screenWidth = MediaQuery.sizeOf(context).width;

    final bodyContent = convsAsync.when(
      skipLoadingOnRefresh: !convsAsync.hasError,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) {
        final failure = MessagesViewModel.mapError(err);
        return AppErrorView(
          title: _errorTitleFor(failure, l10n),
          message: failure.message,
          onRetry: () {
            ref.invalidate(conversationsListProvider);
            if (_selectedConversationId != null &&
                _selectedConversationId!.isNotEmpty) {
              _selectConversation(_selectedConversationId!, forceReload: true);
            }
          },
        );
      },
      data: (rawConversations) {
        return LayoutBuilder(
          builder: (context, outerConstraints) {
            final isSplitView =
                screenWidth >= 780 && outerConstraints.maxWidth >= 780;
            _isSplitViewLayout = isSplitView;
            final conversations =
                _effectiveConversations(rawConversations, user.id);
            final selectedId = _selectedConversationId;

            // Check if selectedId was in rawConversations but unauthorized for this user
            if (selectedId != null && selectedId.isNotEmpty) {
              final rawMatch =
                  rawConversations.where((c) => c.id == selectedId).firstOrNull;
              if (rawMatch != null &&
                  !rawMatch.canAccess(
                    user.id,
                    isHostPortal: widget.isHostPortal,
                  ) &&
                  _messagesErrorByConversation[selectedId] == null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  ref
                      .read(messagesViewModelProvider)
                      .leaveConversation(selectedId);
                  setState(() {
                    _loadingMessagesByConversation[selectedId] = false;
                    _messagesByConversation.remove(selectedId);
                    _messagesErrorByConversation[selectedId] =
                        const AuthFailure(
                      'Bạn không có quyền truy cập cuộc trò chuyện này.',
                      'FORBIDDEN',
                      403,
                    );
                  });
                });
              }
            }

            final activeConv = selectedId != null
                ? conversations.where((c) => c.id == selectedId).firstOrNull
                : null;
            final selectedError = selectedId != null
                ? _messagesErrorByConversation[selectedId]
                : null;
            final selectedLoading = selectedId != null &&
                (_loadingMessagesByConversation[selectedId] ?? false);

            if (conversations.isEmpty &&
                activeConv == null &&
                selectedError == null &&
                !selectedLoading) {
              if (widget.isAdminPortal || user.isAdmin) {
                return AppEmptyView(
                  icon: LucideIcons.messageSquare,
                  title: l10n.chatEmptyAdminTitle,
                  description: l10n.chatEmptyAdminDesc,
                  actionText: GoRouter.maybeOf(context) != null
                      ? l10n.chatEmptyAdminAction
                      : null,
                  onAction: GoRouter.maybeOf(context) != null
                      ? () => context.go('/admin/nguoi-dung')
                      : null,
                );
              }
              if (widget.isHostPortal || user.isHost) {
                return AppEmptyView(
                  icon: LucideIcons.messageSquare,
                  title: l10n.chatEmptyHostTitle,
                  description: l10n.chatEmptyHostDesc,
                );
              }
              return AppEmptyView(
                icon: LucideIcons.messageSquare,
                title: l10n.chatEmptyGuestTitle,
                description: l10n.chatEmptyGuestDesc,
                actionText: l10n.chatEmptyGuestAction,
                onAction: () => context.push('/search'),
              );
            }

            // Auto-select first conversation on desktop split view when none is selected
            if (isSplitView &&
                _selectedConversationId == null &&
                conversations.isNotEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _selectedConversationId == null) {
                  _selectConversation(conversations.first.id);
                }
              });
            }

            final fallbackConv = (selectedId != null && selectedId.isNotEmpty)
                ? ConversationItem(
                    id: selectedId,
                    listingId: '',
                    listingTitle: l10n.chatAboutListing,
                    guestId: '',
                    guestName: '',
                    hostId: '',
                    hostName: '',
                  )
                : null;

            final effectiveActiveConv = activeConv ??
                ((selectedError != null || selectedLoading)
                    ? fallbackConv
                    : null);

            if (isSplitView) {
              return Row(
                children: [
                  SizedBox(
                    width: 340,
                    child: _buildConversationList(conversations, user.id, l10n),
                  ),
                  const VerticalDivider(width: 1, color: AppColors.border),
                  Expanded(
                    child: effectiveActiveConv == null
                        ? Center(
                            child: Text(l10n.chatSelectConversationPrompt),
                          )
                        : _buildChatPane(
                            effectiveActiveConv,
                            user.id,
                            showBackButton: false,
                            l10n: l10n,
                          ),
                  ),
                ],
              );
            }

            // Mobile view: show either conversation list OR active chat pane
            if (effectiveActiveConv != null) {
              return _buildChatPane(
                effectiveActiveConv,
                user.id,
                showBackButton: true,
                l10n: l10n,
              );
            }
            return _buildConversationList(conversations, user.id, l10n);
          },
        );
      },
    );

    final mainContent = _isEmbeddedPortal
        ? Material(
            color: AppColors.surfaceBase,
            child: bodyContent,
          )
        : Scaffold(
            backgroundColor: AppColors.background,
            body: Column(
              children: [
                const AppSearchHeader(currentPath: '/messages'),
                Expanded(child: bodyContent),
              ],
            ),
          );

    return PopScope(
      canPop: _isSplitViewLayout ||
          screenWidth >= 780 ||
          _selectedConversationId == null,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_selectedConversationId != null) {
          _leaveActiveConversationToInbox();
        }
      },
      child: mainContent,
    );
  }

  Widget _buildParticipantAvatar(String name, String? avatarUrl) {
    final trimmedUrl = avatarUrl?.trim() ?? '';
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'U';
    if (trimmedUrl.isNotEmpty) {
      return ClipOval(
        child: SizedBox(
          width: 40,
          height: 40,
          child: AppImage(url: trimmedUrl),
        ),
      );
    }
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.borderSoft),
      ),
      child: Text(
        initial,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
        ),
      ),
    );
  }

  Widget _buildConversationList(
    List<ConversationItem> conversations,
    String currentUserId, [
    AppLocalizations? l10n,
  ]) {
    final loc = l10n ?? _currentL10n;
    final totalUnread = conversations.fold<int>(
      0,
      (sum, item) => sum + (item.unreadCount > 0 ? item.unreadCount : 0),
    );

    return Container(
      color: AppColors.surfaceBase,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (totalUnread > 0) ...[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s16,
                vertical: AppSpacing.s8,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Container(
                    key: const Key('inbox_total_unread_badge'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: const BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: AppRadii.roundedPill,
                    ),
                    child: Text(
                      totalUnread > 99 ? '99+' : '$totalUnread',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppColors.borderSoft),
          ],
          Expanded(
            child: RefreshIndicator(
              color: AppColors.primary,
              onRefresh: () async {
                setState(() {
                  _conversationOverrides.clear();
                });
                ref.invalidate(conversationsListProvider);
              },
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: conversations.length,
                separatorBuilder: (_, __) =>
                    const Divider(height: 1, color: AppColors.divider),
                // CONFLICT-RESOLVED: Hiển thị tiền tố bản nháp và tóm tắt tin nhắn theo ngôn ngữ hiện hành từ develop.
                itemBuilder: (context, index) {
                  final conv = conversations[index];
                  final isSelected = conv.id == _selectedConversationId;
                  final counterpart = conv.displayNameFor(currentUserId);
                  final timeLabel =
                      _formatTimestamp(conv.lastMessageAt ?? conv.updatedAt);
                  final savedDraft =
                      _draftsByConversation[conv.id]?.trim() ?? '';
                  final hasDraft = savedDraft.isNotEmpty && !isSelected;
                  final previewText = hasDraft
                      ? '${loc.chatDraftPrefix}$savedDraft'
                      : localizeChatPreview(conv.lastMessage, loc: loc);

                  return InkWell(
                    key: ValueKey<String>('conv_tile_${conv.id}'),
                    onTap: () => _selectConversation(conv.id),
                    child: Container(
                      color: AppColors.surfaceBase,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s16,
                        vertical: 14,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildParticipantAvatar(
                            counterpart,
                            conv.displayAvatar,
                          ),
                          const SizedBox(width: AppSpacing.s12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        counterpart,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: AppColors.textStrong,
                                          fontWeight: conv.unreadCount > 0
                                              ? FontWeight.w800
                                              : FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    if (timeLabel.isNotEmpty) ...[
                                      const SizedBox(width: AppSpacing.s8),
                                      Flexible(
                                        flex: 0,
                                        child: Text(
                                          timeLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppColors.textMuted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    if (conv.roleBadgeFor(
                                          currentUserId,
                                          localeCode: loc.localeName,
                                        ) !=
                                        null)
                                      conv.roleBadgeFor(
                                        currentUserId,
                                        localeCode: loc.localeName,
                                      )!,
                                    if (conv.listingTitle.trim().isNotEmpty)
                                      conv.listingTitle.trim(),
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.primary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        previewText,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight:
                                              (conv.unreadCount > 0 || hasDraft)
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                          color: hasDraft
                                              ? AppColors.primary
                                              : (conv.unreadCount > 0
                                                  ? AppColors.textPrimary
                                                  : AppColors.textSecondary),
                                        ),
                                      ),
                                    ),
                                    if (conv.unreadCount > 0) ...[
                                      const SizedBox(width: AppSpacing.s8),
                                      Container(
                                        key: ValueKey<String>(
                                          'unread_badge_${conv.id}',
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: const BoxDecoration(
                                          color: AppColors.primary,
                                          borderRadius: AppRadii.roundedPill,
                                        ),
                                        child: Text(
                                          conv.unreadCount > 99
                                              ? '99+'
                                              : '${conv.unreadCount}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatPane(
    ConversationItem conv,
    String currentUserId, {
    required bool showBackButton,
    AppLocalizations? l10n,
  }) {
    final loc = l10n ?? _currentL10n;
    final user = ref.watch(authNotifierProvider).valueOrNull;
    final chatRole = _resolveChatRole(user, conv);
    final quickReplies = _quickRepliesForRole(chatRole, loc);
    final counterpart = conv.displayNameFor(currentUserId);
    final convId = conv.id;
    final isLoading = _loadingMessagesByConversation[convId] ?? false;
    final error = _messagesErrorByConversation[convId];
    final isForbidden = error is AuthFailure && error.statusCode == 403;
    final messages = _activeMessages;
    final pagination = _paginationByConversation[convId];
    final hasMoreHistory = pagination != null && pagination.hasNext;
    final isLoadingHistory = _loadingHistoryByConversation[convId] ?? false;
    final typingUser = _typingUserByConversation[convId];
    final unreadBelow = _unreadBelowByConversation[convId] ?? 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final paneWidth =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 360.0;
        final paneHeight =
            constraints.maxHeight.isFinite ? constraints.maxHeight : 720.0;
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final isCompactHeader = paneWidth < 400 || textScale > 1.25;
        final isCompactComposer = paneWidth < 375 || textScale > 1.22;
        final bubbleMaxWidth =
            math.min(420.0, math.max(190.0, (paneWidth - 48.0) * 0.78));
        final keyboardInset =
            _isEmbeddedPortal ? MediaQuery.viewInsetsOf(context).bottom : 0.0;
        final availableHeight = paneHeight - keyboardInset;
        final showQuickReplies =
            !isForbidden && quickReplies.isNotEmpty && availableHeight >= 380.0;

        return Container(
          color: AppColors.surfaceBase,
          padding: EdgeInsets.only(bottom: keyboardInset),
          child: Column(
            children: [
              // ── Messenger Chat Header ──
              Container(
                color: AppColors.surfaceBase,
                padding: EdgeInsets.symmetric(
                  horizontal: showBackButton ? AppSpacing.s8 : AppSpacing.s16,
                  vertical: AppSpacing.s8,
                ),
                child: Row(
                  children: [
                    if (showBackButton)
                      Semantics(
                        button: true,
                        label: loc.chatBackToList,
                        child: IconButton(
                          key: const Key('chat_back_button'),
                          onPressed: _leaveActiveConversationToInbox,
                          tooltip: loc.chatBackToList,
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: const Icon(
                            LucideIcons.arrowLeft,
                            size: 20,
                            color: AppColors.iconStrong,
                          ),
                        ),
                      ),
                    _buildParticipantAvatar(counterpart, conv.displayAvatar),
                    const SizedBox(width: AppSpacing.s8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                counterpart,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textStrong,
                                ),
                              ),
                              if (conv.roleBadgeFor(
                                    currentUserId,
                                    localeCode: loc.localeName,
                                  ) !=
                                  null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceMuted,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: AppColors.borderSoft,
                                    ),
                                  ),
                                  child: Text(
                                    conv.roleBadgeFor(
                                      currentUserId,
                                      localeCode: loc.localeName,
                                    )!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.labelSmall.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          Text(
                            conv.listingTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!isCompactHeader)
                      IconButton(
                        key: const Key('chat_toggle_timestamps_btn'),
                        onPressed: () {
                          setState(() {
                            _showTimestampsPinned = !_showTimestampsPinned;
                            if (_showTimestampsPinned) {
                              _timestampDragCtrl.forward();
                            } else {
                              _timestampDragCtrl.reverse();
                            }
                          });
                        },
                        tooltip: _showTimestampsPinned
                            ? loc.chatHideTimestamps
                            : loc.chatShowTimestamps,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        icon: Icon(
                          _showTimestampsPinned
                              ? LucideIcons.clockCheck
                              : LucideIcons.clock,
                          size: 18,
                          color: _showTimestampsPinned
                              ? AppColors.primary
                              : AppColors.iconMuted,
                        ),
                      ),
                    if (!isCompactHeader &&
                        paneWidth >= 520 &&
                        textScale <= 1.15)
                      IconButton(
                        key: const Key('chat_report_violation_btn'),
                        onPressed: () {
                          final rawTargetId =
                              (conv.otherParticipantId?.trim().isNotEmpty ==
                                      true)
                                  ? conv.otherParticipantId!.trim()
                                  : (conv.hostId == currentUserId
                                      ? conv.guestId
                                      : conv.hostId);
                          showReportViolationDialog(
                            context: context,
                            ref: ref,
                            targetType: 'user',
                            targetId: int.tryParse(rawTargetId) ?? 0,
                            targetLabel: counterpart,
                          );
                        },
                        tooltip: 'Báo cáo vi phạm',
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        icon: const Icon(
                          LucideIcons.flag,
                          size: 17,
                          color: AppColors.iconMuted,
                        ),
                      ),
                    if (conv.listingId.isNotEmpty)
                      isCompactHeader
                          ? Semantics(
                              button: true,
                              label: loc.chatViewListing,
                              child: IconButton(
                                key: const Key('view_listing_button'),
                                onPressed: () =>
                                    context.push('/villa/${conv.listingId}'),
                                tooltip: loc.chatViewListing,
                                constraints: const BoxConstraints(
                                  minWidth: 48,
                                  minHeight: 48,
                                ),
                                icon: const Icon(
                                  LucideIcons.externalLink,
                                  size: 18,
                                  color: AppColors.iconStrong,
                                ),
                              ),
                            )
                          : TextButton(
                              key: const Key('view_listing_button'),
                              onPressed: () =>
                                  context.push('/villa/${conv.listingId}'),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                                shape: const StadiumBorder(),
                                foregroundColor: AppColors.textStrong,
                              ),
                              child: Text(loc.chatViewListing),
                            ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.borderSoft),

              // ── Message Body (Messenger Bubbles + Reactions + Swipe Timestamps) ──
              Expanded(
                child: isLoading && messages.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : error != null && messages.isEmpty
                        ? SingleChildScrollView(
                            child: AppErrorView(
                              title: _errorTitleFor(error, loc),
                              message: error.message,
                              onRetry: isForbidden
                                  ? null
                                  : () => _selectConversation(
                                        convId,
                                        forceReload: true,
                                      ),
                            ),
                          )
                        : messages.isEmpty
                            ? Center(
                                child: SingleChildScrollView(
                                  padding: const EdgeInsets.all(AppSpacing.s16),
                                  child: Text(
                                    loc.chatEmptyPrompt,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              )
                            : GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onTap: () {
                                  if (_reactionActiveMsgKey != null) {
                                    setState(
                                      () => _reactionActiveMsgKey = null,
                                    );
                                  }
                                },
                                onHorizontalDragStart: (_) {
                                  _horizontalDragOffset = 0.0;
                                },
                                onHorizontalDragUpdate: (details) {
                                  final dx = details.primaryDelta ?? 0.0;
                                  _horizontalDragOffset += dx;
                                  final progress =
                                      (_horizontalDragOffset.abs() / 55.0)
                                          .clamp(0.0, 1.0);
                                  _timestampDragCtrl.value = progress;
                                },
                                onHorizontalDragEnd: (_) {
                                  if (!_showTimestampsPinned) {
                                    _timestampDragCtrl.animateTo(
                                      0.0,
                                      duration:
                                          const Duration(milliseconds: 220),
                                      curve: Curves.easeOut,
                                    );
                                  }
                                  _horizontalDragOffset = 0.0;
                                },
                                onHorizontalDragCancel: () {
                                  if (!_showTimestampsPinned) {
                                    _timestampDragCtrl.animateTo(
                                      0.0,
                                      duration:
                                          const Duration(milliseconds: 220),
                                      curve: Curves.easeOut,
                                    );
                                  }
                                  _horizontalDragOffset = 0.0;
                                },
                                child: Stack(
                                  children: [
                                    ListView.builder(
                                      key: ValueKey<String>(
                                        'chat_message_list_$convId',
                                      ),
                                      controller: _scrollController,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 12,
                                      ),
                                      itemCount: messages.length +
                                          (hasMoreHistory ? 1 : 0),
                                      itemBuilder: (context, index) {
                                        if (hasMoreHistory && index == 0) {
                                          return Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: AppSpacing.s12,
                                            ),
                                            child: Center(
                                              child: OutlinedButton.icon(
                                                key: const Key(
                                                  'load_more_history_button',
                                                ),
                                                onPressed: isLoadingHistory
                                                    ? null
                                                    : () => _loadMoreHistory(
                                                          convId,
                                                        ),
                                                style: OutlinedButton.styleFrom(
                                                  minimumSize:
                                                      const Size(48, 48),
                                                  shape: const StadiumBorder(),
                                                  side: const BorderSide(
                                                    color: AppColors.border,
                                                  ),
                                                  foregroundColor:
                                                      AppColors.textStrong,
                                                ),
                                                icon: isLoadingHistory
                                                    ? const SizedBox(
                                                        width: 14,
                                                        height: 14,
                                                        child:
                                                            CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                        ),
                                                      )
                                                    : const Icon(
                                                        LucideIcons.clock,
                                                        size: 16,
                                                        color: AppColors
                                                            .iconStrong,
                                                      ),
                                                label: Text(
                                                  isLoadingHistory
                                                      ? loc.chatLoadingHistory
                                                      : loc.chatLoadMoreHistory,
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        }

                                        final msgIndex =
                                            hasMoreHistory ? index - 1 : index;
                                        final msg = messages[msgIndex];
                                        final prevSameSender = msgIndex > 0 &&
                                            messages[msgIndex - 1].senderId ==
                                                msg.senderId;
                                        final nextSameSender = msgIndex <
                                                messages.length - 1 &&
                                            messages[msgIndex + 1].senderId ==
                                                msg.senderId;
                                        final isLastMessage =
                                            msgIndex == messages.length - 1;

                                        final currentDt =
                                            DateTime.tryParse(msg.createdAt);
                                        DateTime? prevDt;
                                        if (msgIndex > 0) {
                                          prevDt = DateTime.tryParse(
                                            messages[msgIndex - 1].createdAt,
                                          );
                                        }

                                        final showTimeDivider =
                                            currentDt != null &&
                                                shouldShowChatTimeDivider(
                                                  currentDt,
                                                  prevDt,
                                                );
                                        final timeDividerLabel =
                                            currentDt != null
                                                ? formatChatTimeDivider(
                                                    currentDt,
                                                    localeCode: ref
                                                        .watch(localeProvider),
                                                  )
                                                : '';

                                        final bubble = _buildMessageBubble(
                                          msg,
                                          currentUserId: currentUserId,
                                          counterpartName: counterpart,
                                          counterpartAvatar: conv.displayAvatar,
                                          maxBubbleWidth: bubbleMaxWidth,
                                          prevSameSender: prevSameSender,
                                          nextSameSender: nextSameSender,
                                          isLastMessage: isLastMessage,
                                          l10n: loc,
                                        );

                                        if (showTimeDivider) {
                                          return Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              ChatTimeDivider(
                                                label: timeDividerLabel,
                                              ),
                                              bubble,
                                            ],
                                          );
                                        }
                                        return bubble;
                                      },
                                    ),
                                    if (unreadBelow > 0)
                                      Positioned(
                                        bottom: AppSpacing.s12,
                                        left: 0,
                                        right: 0,
                                        child: Center(
                                          child: FilledButton.icon(
                                            key: const Key(
                                              'jump_to_bottom_button',
                                            ),
                                            onPressed: () =>
                                                _scrollToBottom(animate: true),
                                            style: FilledButton.styleFrom(
                                              backgroundColor:
                                                  AppColors.primary,
                                              foregroundColor: Colors.white,
                                              minimumSize: const Size(48, 44),
                                              shape: const StadiumBorder(),
                                            ),
                                            icon: const Icon(
                                              LucideIcons.chevronDown,
                                              size: 16,
                                              color: Colors.white,
                                            ),
                                            label: Text(
                                              loc.chatNewMessagesCount(
                                                  unreadBelow),
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
              ),

              // ── Typing Indicator ──
              if (typingUser != null && typingUser.isNotEmpty)
                Container(
                  key: const Key('typing_indicator_banner'),
                  width: double.infinity,
                  color: AppColors.surfaceBase,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s16,
                    vertical: AppSpacing.s4,
                  ),
                  child: Text(
                    loc.chatUserTyping(typingUser),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),

              // ── Role-Aware Quick-Reply Chips ──
              if (showQuickReplies)
                Container(
                  key: const Key('chat_quick_replies_bar'),
                  color: AppColors.surfaceBase,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        for (var i = 0; i < quickReplies.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          _buildQuickReplyChip(quickReplies[i]),
                        ],
                      ],
                    ),
                  ),
                ),

              // ── Unified Messenger Bottom Composer Bar ──
              if (!isForbidden)
                Container(
                  decoration: const BoxDecoration(
                    color: AppColors.surfaceBase,
                    border: Border(
                      top: BorderSide(color: Color(0xFFF1F5F9)),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      child: _isRecordingVoice
                          ? MessengerVoiceRecorderBar(
                              recordingSeconds: _voiceRecordingSeconds,
                              onCancel: () {
                                _voiceTimer?.cancel();
                                unawaited(_voiceRecorder.cancel());
                                setState(() {
                                  _isRecordingVoice = false;
                                  _voiceRecordingSeconds = 0;
                                });
                              },
                              onSend: _toggleVoiceRecording,
                            )
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                // 1. Nút '+' tiện ích mở rộng tròn màu hồng
                                Semantics(
                                  button: true,
                                  label: loc.chatMoreOptions,
                                  child: Tooltip(
                                    message: loc.chatMoreOptions,
                                    child: InkWell(
                                      key: const Key('chat_more_features_btn'),
                                      onTap: () => _showChatMoreOptions(
                                          chatRole, conv, loc),
                                      borderRadius: BorderRadius.circular(24),
                                      child: SizedBox(
                                        width: isCompactComposer ? 40 : 36,
                                        height: 48,
                                        child: Center(
                                          child: Container(
                                            width: 28,
                                            height: 28,
                                            decoration: const BoxDecoration(
                                              color: AppColors.primary,
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(
                                              LucideIcons.plus,
                                              size: 16,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (!isCompactComposer) ...[
                                  const SizedBox(width: 2),
                                  // 2. Nút Máy ảnh (Camera)
                                  IconButton(
                                    key: const Key('chat_camera_btn'),
                                    onPressed: _openCameraChat,
                                    tooltip: loc.chatCamera,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 36,
                                      minHeight: 48,
                                    ),
                                    icon: const Icon(
                                      LucideIcons.camera,
                                      size: 21,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  // 3. Nút Thư viện ảnh (Gallery)
                                  IconButton(
                                    key: const Key('chat_gallery_btn'),
                                    onPressed: _pickAndSendChatImage,
                                    tooltip: loc.chatGallery,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 36,
                                      minHeight: 48,
                                    ),
                                    icon: const Icon(
                                      LucideIcons.image,
                                      size: 21,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  // 4. Nút Micro thu âm
                                  IconButton(
                                    key: const Key('chat_mic_btn'),
                                    onPressed: _toggleVoiceRecording,
                                    tooltip: _isRecordingVoice
                                        ? loc.chatStopRecording
                                        : loc.chatVoiceMessage,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 36,
                                      minHeight: 48,
                                    ),
                                    icon: Icon(
                                      _isRecordingVoice
                                          ? LucideIcons.square
                                          : LucideIcons.mic,
                                      size: 21,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ],
                                const SizedBox(width: 6),

                                // 5. Ô nhập tin nhắn Messenger bo tròn + nút mặt cười
                                Expanded(
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(22),
                                    ),
                                    child: TextField(
                                      key: const Key('chat_message_input'),
                                      controller: _inputCtrl,
                                      focusNode: _inputFocusNode,
                                      textInputAction: TextInputAction.send,
                                      minLines: 1,
                                      maxLines: 4,
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        color: AppColors.textStrong,
                                      ),
                                      decoration: InputDecoration(
                                        hintText: loc.chatInputPlaceholder,
                                        hintStyle: const TextStyle(
                                          color: Color(0xFF94A3B8),
                                          fontSize: 14.5,
                                        ),
                                        border: InputBorder.none,
                                        isDense: true,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 10,
                                        ),
                                        suffixIcon: IconButton(
                                          key:
                                              const Key('chat_input_smile_btn'),
                                          onPressed: () =>
                                              _showEmojiSelector(loc),
                                          tooltip: loc.chatEmojiTooltip,
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 36,
                                            minHeight: 36,
                                          ),
                                          icon: const Icon(
                                            LucideIcons.smile,
                                            size: 20,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ),
                                      onSubmitted: (_) => _sendMessage(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),

                                // 6. Nút Gửi tin nhắn / Cảm xúc nhanh (luôn >= 48x48)
                                ValueListenableBuilder<TextEditingValue>(
                                  valueListenable: _inputCtrl,
                                  builder: (context, value, _) {
                                    final hasText =
                                        value.text.trim().isNotEmpty;
                                    return Semantics(
                                      button: true,
                                      label: hasText
                                          ? loc.chatSendMessage
                                          : loc.chatSendQuickEmoji,
                                      child: Tooltip(
                                        message: hasText
                                            ? loc.chatSendMessage
                                            : loc.chatSendQuickEmojiHint,
                                        child: InkWell(
                                          key: const Key('chat_send_button'),
                                          onTap: () {
                                            if (_inputCtrl.text
                                                .trim()
                                                .isNotEmpty) {
                                              _sendMessage();
                                            } else {
                                              _sendDirectContent(
                                                resolveAppQuickChatOption(
                                                  _chatQuickEmoji,
                                                ).sendText,
                                              );
                                            }
                                          },
                                          onLongPress: hasText
                                              ? null
                                              : () => _chooseQuickEmoji(loc),
                                          borderRadius:
                                              BorderRadius.circular(24),
                                          child: SizedBox(
                                            width: 48,
                                            height: 48,
                                            child: Center(
                                              child: hasText
                                                  ? const Icon(
                                                      LucideIcons.send,
                                                      size: 21,
                                                      color: AppColors.primary,
                                                    )
                                                  : Icon(
                                                      resolveAppQuickChatOption(
                                                        _chatQuickEmoji,
                                                      ).icon,
                                                      size: 21,
                                                      color: AppColors.primary,
                                                    ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildChatSmallAvatar({
    required String name,
    String? avatarUrl,
  }) {
    final trimmedUrl = avatarUrl?.trim() ?? '';
    if (trimmedUrl.isNotEmpty) {
      return ClipOval(
        child: SizedBox(
          width: 28,
          height: 28,
          child: AppImage(url: trimmedUrl),
        ),
      );
    }
    final trimmed = name.trim();
    final letter = trimmed.isNotEmpty ? trimmed[0].toUpperCase() : 'U';
    return Container(
      width: 28,
      height: 28,
      decoration: const BoxDecoration(
        color: Color(0xFFE0E7FF),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        letter,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Color(0xFF4338CA),
        ),
      ),
    );
  }

  Widget _buildReactionPicker(String msgKey) {
    return Container(
      key: ValueKey<String>('reaction_picker_$msgKey'),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: kAppMessengerReactions.map((item) {
          final isSelected = _messageReactions[msgKey] == item.code;
          return Tooltip(
            message: item.label,
            child: InkWell(
              key: ValueKey<String>('reaction_${item.code}_$msgKey'),
              onTap: () {
                final nextReaction = isSelected ? '' : item.code;
                setState(() {
                  if (isSelected) {
                    _messageReactions.remove(msgKey);
                  } else {
                    _messageReactions[msgKey] = item.code;
                  }
                  _reactionActiveMsgKey = null;
                });
                final activeConvId = _selectedConversationId;
                if (activeConvId != null && activeConvId.isNotEmpty) {
                  ref.read(messagesViewModelProvider).sendReaction(
                        activeConvId,
                        messageId: msgKey,
                        reaction: nextReaction,
                      );
                }
              },
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Icon(
                  item.icon,
                  size: 20,
                  color: isSelected ? AppColors.primary : AppColors.iconStrong,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildQuickReplyChip(String text) {
    return InkWell(
      onTap: () => _applyQuickReply(text),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 12.5,
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  String? _getDisplayCaption(String content) {
    final trimmed = content.trim();
    if (trimmed.isEmpty ||
        trimmed == '[image]' ||
        trimmed == '[file]' ||
        trimmed == 'image' ||
        trimmed == 'file' ||
        trimmed == '📷 [Hình ảnh]' ||
        trimmed == '[Hình ảnh]' ||
        trimmed.startsWith('📷 [Ảnh chụp trực tiếp') ||
        trimmed.startsWith('🖼️ [Đã gửi 1 hình ảnh') ||
        trimmed == '📷 [Ảnh chụp trực tiếp từ villa]' ||
        trimmed.startsWith('🎤')) {
      return null;
    }
    return trimmed;
  }

  void _openFullScreenImage(BuildContext context, String imageUrl) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 4.0,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: AppImage(url: imageUrl, fit: BoxFit.contain),
                ),
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: CircleAvatar(
                backgroundColor: Colors.black54,
                child: IconButton(
                  icon:
                      const Icon(LucideIcons.x, color: Colors.white, size: 20),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _isAudioUrl(String url) {
    final lower = url.toLowerCase();
    return lower.endsWith('.wav') ||
        lower.endsWith('.m4a') ||
        lower.endsWith('.mp3') ||
        lower.endsWith('.aac') ||
        lower.endsWith('.ogg') ||
        lower.endsWith('.webm') ||
        lower.contains('/audio/');
  }

  Widget _buildAudioBubble(
    String audioUrl, {
    required bool isMe,
    required String messageId,
    String? caption,
  }) {
    return ChatAudioBubble(
      key: ValueKey<String>('audio_${messageId}_$audioUrl'),
      audioUrl: audioUrl,
      isMe: isMe,
      caption: caption,
    );
  }

  Widget _buildMessageBubble(
    ChatMessageItem msg, {
    required String currentUserId,
    required String counterpartName,
    String? counterpartAvatar,
    required double maxBubbleWidth,
    bool prevSameSender = false,
    bool nextSameSender = false,
    bool isLastMessage = false,
    AppLocalizations? l10n,
  }) {
    final loc = l10n ?? _currentL10n;
    final isMe = msg.senderId == currentUserId;
    final timeLabel = _formatTimestamp(msg.createdAt);
    final stableKey = msg.localId ?? msg.id;
    final serverReactionKey = msg.id;
    final canReact = !msg.isLocalOnly && serverReactionKey.isNotEmpty;
    final selectedReaction =
        canReact ? _messageReactions[serverReactionKey] : null;
    final showReactionPicker =
        canReact && _reactionActiveMsgKey == serverReactionKey;
    final isTimestampExpanded = _expandedTimestampKeys.contains(stableKey);
    final displayCaption = _getDisplayCaption(msg.content);
    final hasAttachments = msg.attachments.isNotEmpty;
    final isImageOnly = hasAttachments &&
        displayCaption == null &&
        msg.attachments.every((u) => !_isAudioUrl(u));
    final isAudioOnly = hasAttachments &&
        displayCaption == null &&
        msg.attachments.length == 1 &&
        _isAudioUrl(msg.attachments.first);

    final bubbleRadius = isMe
        ? BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: Radius.circular(prevSameSender ? 6 : 18),
            bottomLeft: const Radius.circular(18),
            bottomRight: Radius.circular(nextSameSender ? 6 : 4),
          )
        : BorderRadius.only(
            topLeft: Radius.circular(prevSameSender ? 6 : 18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(nextSameSender ? 6 : 4),
            bottomRight: const Radius.circular(18),
          );

    final bgColor = msg.isFailed
        ? AppColors.errorSoft
        : (isMe ? AppColors.primary : const Color(0xFFF1F5F9));
    final textColor = msg.isFailed
        ? AppColors.textStrong
        : (isMe ? Colors.white : AppColors.textStrong);

    return FadeSlideIn(
      key: ValueKey<String>('msg_$stableKey'),
      duration: const Duration(milliseconds: 160),
      beginOffset: const Offset(0, 6),
      child: Padding(
        padding: EdgeInsets.only(
          bottom: selectedReaction != null ? 16 : (nextSameSender ? 3 : 10),
        ),
        child: Column(
          crossAxisAlignment:
              isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (showReactionPicker) _buildReactionPicker(serverReactionKey),
            AnimatedBuilder(
              animation: _timestampDragCtrl,
              builder: (context, child) {
                final dragVal = _timestampDragCtrl.value;
                final showTime = (dragVal > 0.08 || isTimestampExpanded) &&
                    timeLabel.isNotEmpty;
                return Column(
                  crossAxisAlignment:
                      isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  children: [
                    if (showTime)
                      Opacity(
                        opacity:
                            isTimestampExpanded ? 1.0 : dragVal.clamp(0.0, 1.0),
                        child: Padding(
                          padding: EdgeInsets.only(
                            bottom: AppSpacing.s4,
                            left: isMe ? 0 : 36,
                            right: isMe ? AppSpacing.s4 : 0,
                          ),
                          child: Text(
                            timeLabel,
                            style: AppTypography.labelSmall.copyWith(
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                      ),
                    child!,
                  ],
                );
              },
              child: Row(
                mainAxisAlignment:
                    isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (!isMe) ...[
                    if (!nextSameSender)
                      _buildChatSmallAvatar(
                        name: counterpartName,
                        avatarUrl: counterpartAvatar,
                      )
                    else
                      const SizedBox(width: 28),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: GestureDetector(
                      onTap: () {
                        setState(() {
                          if (_reactionActiveMsgKey != null) {
                            _reactionActiveMsgKey = null;
                          } else if (_expandedTimestampKeys
                              .contains(stableKey)) {
                            _expandedTimestampKeys.remove(stableKey);
                          } else {
                            _expandedTimestampKeys.add(stableKey);
                          }
                        });
                      },
                      onLongPress: canReact
                          ? () {
                              setState(() {
                                _reactionActiveMsgKey =
                                    _reactionActiveMsgKey == serverReactionKey
                                        ? null
                                        : serverReactionKey;
                              });
                            }
                          : null,
                      onSecondaryTap: canReact
                          ? () {
                              setState(() {
                                _reactionActiveMsgKey =
                                    _reactionActiveMsgKey == serverReactionKey
                                        ? null
                                        : serverReactionKey;
                              });
                            }
                          : null,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            padding: (isImageOnly || isAudioOnly)
                                ? EdgeInsets.zero
                                : const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                            constraints:
                                BoxConstraints(maxWidth: maxBubbleWidth),
                            decoration: BoxDecoration(
                              color: (isImageOnly || isAudioOnly)
                                  ? Colors.transparent
                                  : bgColor,
                              borderRadius: bubbleRadius,
                              border: msg.isFailed
                                  ? Border.all(color: AppColors.error)
                                  : null,
                            ),
                            child: Column(
                              crossAxisAlignment: isMe
                                  ? CrossAxisAlignment.end
                                  : CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (hasAttachments) ...[
                                  for (final attachmentUrl in msg.attachments)
                                    Padding(
                                      padding: EdgeInsets.only(
                                        bottom: isImageOnly
                                            ? 0
                                            : (displayCaption != null
                                                ? AppSpacing.s8
                                                : 0),
                                      ),
                                      child: _isAudioUrl(attachmentUrl)
                                          ? _buildAudioBubble(
                                              attachmentUrl,
                                              isMe: isMe,
                                              messageId: serverReactionKey,
                                              caption: msg.content,
                                            )
                                          : ChatImageBubble(
                                              imageUrl: attachmentUrl,
                                              borderRadius: bubbleRadius,
                                              maxWidth: maxBubbleWidth,
                                              onTap: () => _openFullScreenImage(
                                                  context, attachmentUrl),
                                            ),
                                    ),
                                ],
                                if (displayCaption != null &&
                                    displayCaption.isNotEmpty)
                                  Text(
                                    displayCaption,
                                    softWrap: true,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      height: 1.38,
                                      color: textColor,
                                    ),
                                  ),
                                if (msg.isFailed) ...[
                                  const SizedBox(height: AppSpacing.s8),
                                  Wrap(
                                    spacing: AppSpacing.s8,
                                    runSpacing: AppSpacing.s4,
                                    alignment: WrapAlignment.end,
                                    children: [
                                      OutlinedButton.icon(
                                        key: ValueKey<String>(
                                          'retry_msg_$stableKey',
                                        ),
                                        onPressed: () =>
                                            _retryFailedMessage(msg),
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(48, 48),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 6,
                                          ),
                                          shape: const StadiumBorder(),
                                          side: const BorderSide(
                                            color: AppColors.textStrong,
                                          ),
                                          foregroundColor: AppColors.textStrong,
                                        ),
                                        icon: const Icon(
                                          LucideIcons.refreshCw,
                                          size: 14,
                                          color: AppColors.iconStrong,
                                        ),
                                        label: Text(
                                          loc.chatRetry,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        key: ValueKey<String>(
                                          'delete_failed_msg_$stableKey',
                                        ),
                                        onPressed: () =>
                                            _removeFailedMessage(msg),
                                        tooltip: loc.chatDeleteFailedMessage,
                                        constraints: const BoxConstraints(
                                          minWidth: 48,
                                          minHeight: 48,
                                        ),
                                        icon: const Icon(
                                          LucideIcons.trash2,
                                          size: 16,
                                          color: AppColors.iconStrong,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (selectedReaction != null)
                            Positioned(
                              bottom: -11,
                              right: isMe ? 8 : null,
                              left: isMe ? null : 8,
                              child: GestureDetector(
                                onTap: () {
                                  setState(
                                    () => _messageReactions
                                        .remove(serverReactionKey),
                                  );
                                  final activeConvId = _selectedConversationId;
                                  if (activeConvId != null &&
                                      activeConvId.isNotEmpty) {
                                    ref
                                        .read(messagesViewModelProvider)
                                        .sendReaction(
                                          activeConvId,
                                          messageId: serverReactionKey,
                                          reaction: '',
                                        );
                                  }
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: const Color(0xFFE2E8F0),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black
                                            .withValues(alpha: 0.08),
                                        blurRadius: 4,
                                        offset: const Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                  child: Builder(
                                    builder: (context) {
                                      final reactionMeta =
                                          resolveAppChatReaction(
                                        selectedReaction,
                                      );
                                      return Icon(
                                        reactionMeta.icon,
                                        key: ValueKey<String>(
                                          'reaction_badge_${reactionMeta.code}_$serverReactionKey',
                                        ),
                                        size: 13,
                                        color: AppColors.primary,
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (isMe && msg.status == MessageDeliveryStatus.sending)
              MessengerStatusIndicator(
                state: MessengerDeliveryState.sending,
                customLabel: loc.chatSending,
                statusKey: ValueKey<String>('msg_status_$stableKey'),
              ),
            if (isMe && msg.status == MessageDeliveryStatus.failed)
              MessengerStatusIndicator(
                state: MessengerDeliveryState.failed,
                customLabel: loc.chatFailed,
                statusKey: ValueKey<String>('msg_status_$stableKey'),
              ),
            if (isMe &&
                isLastMessage &&
                msg.status == MessageDeliveryStatus.sent)
              MessengerStatusIndicator(
                state: (msg.isRead || msg.readAt != null)
                    ? MessengerDeliveryState.seen
                    : MessengerDeliveryState.sent,
                recipientName: counterpartName,
                recipientAvatar: counterpartAvatar,
                customLabel: (msg.isRead || msg.readAt != null)
                    ? (loc.chatSeen.trim().startsWith('•')
                        ? loc.chatSeen.replaceFirst('•', '').trim()
                        : loc.chatSeen.trim())
                    : loc.chatSent,
                statusKey: ValueKey<String>('msg_status_$stableKey'),
              ),
          ],
        ),
      ),
    );
  }
}

/// Màn hình liên hệ và gửi tin nhắn đầu tiên cho Chủ nhà từ trang chi tiết biệt thự (`/villa/:villaId/nhan-tin-host`).
///
/// Hiển thị thông tin tóm tắt của chỗ nghỉ, danh sách câu hỏi gợi ý nhanh và khởi tạo cuộc hội thoại
/// thông qua `MessagesViewModel.startVillaConversationAndSend` trước khi điều hướng sang phòng chat chính.
class HostMessageScreen extends ConsumerStatefulWidget {
  /// Mã định danh biệt thự cần khởi tạo cuộc trò chuyện với Chủ nhà.
  final String villaId;

  /// Khởi tạo `HostMessageScreen`.
  const HostMessageScreen({
    super.key,
    required this.villaId,
  });

  @override
  ConsumerState<HostMessageScreen> createState() => _HostMessageScreenState();
}

class _HostMessageScreenState extends ConsumerState<HostMessageScreen> {
  final TextEditingController _msgCtrl = TextEditingController();
  bool _isSending = false;

  List<String> _quickQuestionsFor(AppLocalizations l10n) => [
        l10n.hostMsgQuestion1,
        l10n.hostMsgQuestion2,
        l10n.hostMsgQuestion3,
        l10n.hostMsgQuestion4,
      ];

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  // Giải thuật kiểm tra đăng nhập, chặn Chủ nhà tự nhắn tin cho chính chỗ nghỉ của mình,
  // tạo hội thoại theo `villaId`, gửi tin nhắn mở đầu và chuyển hướng đúng cổng (Admin -> `/admin/tin-nhan`, người khác -> `/messages`).
  Future<void> _startConversationAndSend({required bool isOwnListing}) async {
    final user = ref.read(authNotifierProvider).valueOrNull;
    if (user == null) {
      final redirect =
          Uri.encodeComponent('/villa/${widget.villaId}/nhan-tin-host');
      await context.push('/dang-nhap?redirectTo=$redirect');
      return;
    }

    if (isOwnListing) {
      AppToast.show(
        context,
        'Bạn là chủ sở hữu chỗ nghỉ này nên không thể tự nhắn tin cho chính mình.',
        type: AppToastType.warning,
      );
      return;
    }

    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;

    setState(() => _isSending = true);
    try {
      final conv = await ref
          .read(messagesViewModelProvider)
          .startVillaConversationAndSend(
            villaId: widget.villaId,
            content: text,
          );
      if (!mounted) return;
      setState(() => _isSending = false);
      if (user.isAdmin) {
        context.go('/admin/tin-nhan?conversationId=${conv.id}');
      } else {
        context.go('/messages?conversationId=${conv.id}');
      }
    } catch (e) {
      if (!mounted) return;
      final failure = MessagesViewModel.mapError(e);
      setState(() => _isSending = false);
      AppToast.show(context, failure.message, type: AppToastType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = lookupAppLocalizations(Locale(ref.watch(localeProvider)));
    final villaAsync = ref.watch(villaDetailProvider(widget.villaId));

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          const AppSearchHeader(currentPath: '/messages'),
          Expanded(
            child: villaAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) {
                final failure = MessagesViewModel.mapError(err);
                return AppErrorView(
                  message: failure.message,
                  onRetry: () =>
                      ref.invalidate(villaDetailProvider(widget.villaId)),
                );
              },
              data: (villa) {
                final currentUser = ref.watch(authNotifierProvider).valueOrNull;
                final isOwnListing = currentUser != null &&
                    villa?.host != null &&
                    villa!.host!.hostId.trim().isNotEmpty &&
                    villa.host!.hostId.trim() == currentUser.id.trim();
                return SingleChildScrollView(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s16,
                          vertical: AppSpacing.s12,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextButton.icon(
                              onPressed: () =>
                                  context.go('/villa/${widget.villaId}'),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.s8,
                                ),
                                minimumSize: const Size(
                                  AppSpacing.touchTarget,
                                  AppSpacing.touchTarget,
                                ),
                                shape: const StadiumBorder(),
                                foregroundColor: AppColors.textStrong,
                              ),
                              icon: const Icon(
                                LucideIcons.arrowLeft,
                                size: 16,
                                color: AppColors.iconStrong,
                              ),
                              label: Text(
                                l10n.hostMsgBackToVilla,
                                style: AppTypography.titleSmall,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.s8),
                            Text(
                              l10n.hostMsgContactTitle,
                              style: AppTypography.displayMedium.copyWith(
                                fontSize: 22,
                                letterSpacing: -0.4,
                              ),
                            ),
                            if (villa != null) ...[
                              const SizedBox(height: AppSpacing.s12),
                              Container(
                                padding: const EdgeInsets.all(AppSpacing.s12),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceBase,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: AppColors.borderSoft,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: SizedBox(
                                        width: 64,
                                        height: 52,
                                        child: AppImage(
                                          url: villa.imageUrls.isNotEmpty
                                              ? villa.imageUrls.first
                                              : 'assets/images/NDT05929-HDR1.jpg',
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.s12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            villa.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.textStrong,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            l10n.hostMsgHostLabel(
                                                villa.host?.fullName ??
                                                    l10n.hostMsgDefaultHost),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.s16),
                            Text(
                              l10n.hostMsgFaqTitle,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textStrong,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.s8),
                            Column(
                              children: _quickQuestionsFor(l10n).map((q) {
                                final isSelected = _msgCtrl.text.trim() == q;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () {
                                      setState(() {
                                        _msgCtrl.value = TextEditingValue(
                                          text: q,
                                          selection: TextSelection.collapsed(
                                            offset: q.length,
                                          ),
                                        );
                                      });
                                    },
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minHeight: 48,
                                      ),
                                      child: Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? AppColors.primary
                                              : AppColors.surfaceBase,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                            color: isSelected
                                                ? AppColors.primary
                                                : AppColors.borderSoft,
                                            width: isSelected ? 1.2 : 1.0,
                                          ),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            Icon(
                                              LucideIcons.messageSquare,
                                              size: 15,
                                              color: isSelected
                                                  ? Colors.white
                                                  : AppColors.iconStrong,
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                q,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  height: 1.35,
                                                  fontWeight: isSelected
                                                      ? FontWeight.w600
                                                      : FontWeight.w500,
                                                  color: isSelected
                                                      ? Colors.white
                                                      : AppColors.textStrong,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: AppSpacing.s12),
                            Text.rich(
                              TextSpan(
                                text: '${l10n.hostMsgInputLabel} ',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textStrong,
                                ),
                                children: const [
                                  TextSpan(
                                    text: '*',
                                    style: TextStyle(color: AppColors.primary),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: AppSpacing.s8),
                            TextField(
                              controller: _msgCtrl,
                              minLines: 3,
                              maxLines: 5,
                              onChanged: (_) => setState(() {}),
                              style: const TextStyle(
                                fontSize: 14,
                                height: 1.45,
                                color: AppColors.textStrong,
                              ),
                              decoration: InputDecoration(
                                hintText: l10n.hostMsgInputPlaceholder,
                                hintStyle: const TextStyle(
                                  fontSize: 13.5,
                                  height: 1.45,
                                  color: AppColors.textMuted,
                                ),
                                filled: true,
                                fillColor: AppColors.surfaceBase,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.s16,
                                  vertical: 14,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                    color: AppColors.borderSoft,
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                    color: AppColors.border,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                    color: AppColors.borderFocus,
                                    width: 1.4,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.s16),
                            if (isOwnListing) ...[
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(AppSpacing.s12),
                                decoration: BoxDecoration(
                                  color: AppColors.warningSoft,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: AppColors.warning),
                                ),
                                child: const Text(
                                  'Đây là chỗ nghỉ thuộc quyền quản lý của bạn. Bạn không thể tự gửi tin nhắn cho chính mình.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: AppColors.textStrong,
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.s12),
                            ],
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: (_isSending || isOwnListing)
                                    ? null
                                    : () => _startConversationAndSend(
                                          isOwnListing: isOwnListing,
                                        ),
                                icon: const Icon(
                                  LucideIcons.send,
                                  size: 16,
                                  color: Colors.white,
                                ),
                                label: Text(
                                  _isSending
                                      ? l10n.hostMsgSendingAction
                                      : l10n.hostMsgSendAction,
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size.fromHeight(48),
                                  shape: const StadiumBorder(),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                    horizontal: AppSpacing.s16,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
