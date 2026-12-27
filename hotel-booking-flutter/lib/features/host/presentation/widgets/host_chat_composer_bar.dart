import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_radii.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';

/// Thanh hiển thị trạng thái thu âm tin nhắn thoại của Host chống tràn ngang ở mức phóng chữ 1.3x–2.0x.
class HostVoiceRecordingBar extends StatelessWidget {
  final int recordingSeconds;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  /// Khởi tạo thanh hiển thị trạng thái thu âm tin nhắn thoại của Host.
  const HostVoiceRecordingBar({
    super.key,
    required this.recordingSeconds,
    required this.onCancel,
    required this.onSend,
  });

  /// Dựng thanh thu âm tin nhắn thoại với khả năng co giãn linh hoạt theo cỡ chữ hệ thống.
  @override
  Widget build(BuildContext context) {
    // Giải thuật co giãn thanh thu âm khi phóng chữ 1.3x–2.0x và định dạng chuẩn MM:SS:
    // Đặt nhãn thời gian thu âm trong Expanded kèm TextOverflow.ellipsis và thu gọn khoảng đệm nút Hủy/Gửi để không tràn Row.
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final isScaled = textScale >= 1.3;
    final mins = (recordingSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (recordingSeconds % 60).toString().padLeft(2, '0');

    return Container(
      key: const Key('host_voice_recording_bar'),
      padding: EdgeInsets.symmetric(
        horizontal: isScaled ? AppSpacing.s12 : AppSpacing.s16,
        vertical: AppSpacing.s8,
      ),
      color: AppColors.brandSoft,
      child: Row(
        children: [
          const Icon(LucideIcons.mic, color: AppColors.error, size: 18),
          const SizedBox(width: AppSpacing.s8),
          Expanded(
            child: Text(
              'Đang ghi âm... $mins:$secs',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodyMedium.copyWith(
                fontSize: 13,
                color: AppColors.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.s8),
          Flexible(
            flex: 0,
            child: TextButton(
              key: const Key('host_voice_recording_cancel_btn'),
              style: TextButton.styleFrom(
                minimumSize: const Size(
                  AppSpacing.touchMin,
                  AppSpacing.touchMin,
                ),
                padding: EdgeInsets.symmetric(
                  horizontal: isScaled ? AppSpacing.s8 : AppSpacing.s12,
                  vertical: AppSpacing.s8,
                ),
              ),
              onPressed: onCancel,
              child: Text(
                'Hủy',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.labelMedium.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.s4),
          Flexible(
            flex: 0,
            child: ElevatedButton.icon(
              key: const Key('host_voice_recording_send_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
                minimumSize: const Size(
                  AppSpacing.touchMin,
                  AppSpacing.touchMin,
                ),
                padding: EdgeInsets.symmetric(
                  horizontal: isScaled ? AppSpacing.s12 : AppSpacing.s16,
                  vertical: AppSpacing.s8,
                ),
                elevation: 0,
              ),
              onPressed: onSend,
              icon: const Icon(LucideIcons.send, size: 14),
              label: Text(
                'Gửi',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.labelMedium.copyWith(
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Thanh soạn thảo tin nhắn phong cách Messenger của Host với khả năng giữ độ rộng ô nhập ở mức phóng chữ 1.3x–2.0x.
class HostChatComposerBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isRecordingVoice;
  final bool sendingMessage;
  final String? quickEmoji;
  final IconData quickIcon;
  final VoidCallback onShowMoreOptions;
  final VoidCallback onOpenCamera;
  final VoidCallback onPickGalleryImage;
  final VoidCallback onToggleVoiceRecording;
  final VoidCallback onShowEmojiSelector;
  final VoidCallback onSendQuickEmoji;
  final VoidCallback onChooseQuickEmoji;
  final VoidCallback onSendMessage;

  /// Khởi tạo thanh soạn thảo tin nhắn dành cho Host.
  const HostChatComposerBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.isRecordingVoice,
    required this.sendingMessage,
    this.quickEmoji,
    this.quickIcon = LucideIcons.thumbsUp,
    required this.onShowMoreOptions,
    required this.onOpenCamera,
    required this.onPickGalleryImage,
    required this.onToggleVoiceRecording,
    required this.onShowEmojiSelector,
    required this.onSendQuickEmoji,
    required this.onChooseQuickEmoji,
    required this.onSendMessage,
  });

  /// Dựng thanh công cụ đính kèm, ô nhập tin nhắn và nút gửi/biểu tượng cảm xúc nhanh.
  @override
  Widget build(BuildContext context) {
    // Giải thuật thích ứng thanh soạn thảo tin nhắn bảo toàn vùng chạm >= 44x44dp trên mọi khung nhìn (320dp..desktop):
    // - Khi đủ bề rộng (>= 420dp và textScale < 1.3): xếp 1 hàng ngang gồm 4 nút công cụ (44x44dp), ô nhập liệu và nút gửi (44x44dp).
    // - Khi màn hình hẹp (< 420dp) hoặc phóng chữ lớn (>= 1.3): tách thành bố cục 2 tầng (ô nhập + nút gửi ở trên, dải 4 nút công cụ 44x44dp ở dưới)
    //   giúp giữ nguyên tất cả khóa Widget Key trong cây, không ép nhỏ vùng chạm dưới 44dp và không làm hẹp TextField.
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final useTwoTierLayout = textScale >= 1.3 || constraints.maxWidth < 420;
        const iconSize = 20.0;
        final touchIconStyle = IconButton.styleFrom(
          minimumSize: const Size(AppSpacing.touchMin, AppSpacing.touchMin),
          padding: EdgeInsets.zero,
        );

        final plusBtn = InkWell(
          key: const Key('chat_more_features_btn'),
          onTap: onShowMoreOptions,
          borderRadius: AppRadii.roundedPill,
          child: SizedBox(
            width: AppSpacing.touchMin,
            height: AppSpacing.touchMin,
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
        );

        final cameraBtn = IconButton(
          key: const Key('chat_camera_btn'),
          style: touchIconStyle,
          icon: const Icon(
            LucideIcons.camera,
            size: iconSize,
            color: AppColors.primary,
          ),
          tooltip: 'Chụp ảnh',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(
            minWidth: AppSpacing.touchMin,
            minHeight: AppSpacing.touchMin,
          ),
          onPressed: onOpenCamera,
        );

        final galleryBtn = IconButton(
          key: const Key('chat_gallery_btn'),
          style: touchIconStyle,
          icon: const Icon(
            LucideIcons.image,
            size: iconSize,
            color: AppColors.primary,
          ),
          tooltip: 'Gửi hình ảnh',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(
            minWidth: AppSpacing.touchMin,
            minHeight: AppSpacing.touchMin,
          ),
          onPressed: onPickGalleryImage,
        );

        final micBtn = IconButton(
          key: const Key('chat_mic_btn'),
          style: touchIconStyle,
          icon: Icon(
            isRecordingVoice ? LucideIcons.square : LucideIcons.mic,
            size: iconSize,
            color: isRecordingVoice ? AppColors.error : AppColors.primary,
          ),
          tooltip: isRecordingVoice ? 'Dừng ghi âm' : 'Tin nhắn thoại',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(
            minWidth: AppSpacing.touchMin,
            minHeight: AppSpacing.touchMin,
          ),
          onPressed: onToggleVoiceRecording,
        );

        final inputField = Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 96),
            child: Container(
              decoration: const BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: AppRadii.roundedInput,
              ),
              child: TextField(
                key: const Key('host_message_input'),
                controller: controller,
                focusNode: focusNode,
                textInputAction: TextInputAction.send,
                style: AppTypography.bodyMedium,
                onSubmitted: (_) {
                  if (!sendingMessage) {
                    onSendMessage();
                  }
                },
                decoration: InputDecoration(
                  hintText: 'Nhắn tin',
                  hintMaxLines: 1,
                  hintStyle: AppTypography.bodyMuted.copyWith(
                    color: const Color(0xFF94A3B8),
                    overflow: TextOverflow.ellipsis,
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s16,
                    vertical: AppSpacing.s12,
                  ),
                  isDense: true,
                  suffixIconConstraints: const BoxConstraints(
                    minWidth: AppSpacing.touchMin,
                    minHeight: AppSpacing.touchMin,
                  ),
                  suffixIcon: IconButton(
                    key: const Key('chat_input_smile_btn'),
                    style: touchIconStyle,
                    icon: const Icon(
                      LucideIcons.smile,
                      size: iconSize,
                      color: AppColors.primary,
                    ),
                    tooltip: 'Biểu tượng cảm xúc',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: AppSpacing.touchMin,
                      minHeight: AppSpacing.touchMin,
                    ),
                    onPressed: onShowEmojiSelector,
                  ),
                ),
              ),
            ),
          ),
        );

        // Giải thuật lắng nghe ô nhập tin nhắn cục bộ (`ValueListenableBuilder<TextEditingValue>`):
        // Chỉ rebuild đúng nút Gửi/Cảm xúc nhanh 48x48dp khi nội dung ô nhập rỗng <-> có chữ,
        // loại bỏ hoàn toàn lệnh `setState(() {})` trên toàn bộ HostPortalScreen 24.000 dòng sau mỗi phím gõ.
        final trailingAction = ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            if (value.text.trim().isEmpty) {
              return InkWell(
                key: const Key('chat_quick_emoji_btn'),
                onTap: onSendQuickEmoji,
                onLongPress: onChooseQuickEmoji,
                borderRadius: AppRadii.roundedPill,
                child: SizedBox(
                  width: AppSpacing.touchMin,
                  height: AppSpacing.touchMin,
                  child: Center(
                    child: (quickEmoji != null && quickEmoji!.isNotEmpty)
                        ? SizedBox(
                            width: 28,
                            height: 28,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                quickEmoji!,
                                style: const TextStyle(
                                  fontSize: 24,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          )
                        : Icon(
                            quickIcon,
                            size: 20,
                            color: AppColors.primary,
                          ),
                  ),
                ),
              );
            }
            return IconButton(
              key: const Key('host_message_send_btn'),
              style: touchIconStyle,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(
                minWidth: AppSpacing.touchMin,
                minHeight: AppSpacing.touchMin,
              ),
              icon: const Icon(
                LucideIcons.send,
                size: iconSize,
                color: AppColors.primary,
              ),
              tooltip: 'Gửi tin nhắn',
              onPressed: sendingMessage ? null : onSendMessage,
            );
          },
        );

        return Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s12,
            vertical: AppSpacing.s8,
          ),
          decoration: const BoxDecoration(
            color: AppColors.surfaceBase,
            border: Border(top: BorderSide(color: AppColors.surfaceMuted)),
          ),
          child: useTwoTierLayout
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        inputField,
                        const SizedBox(width: AppSpacing.s8),
                        trailingAction,
                      ],
                    ),
                    const SizedBox(height: AppSpacing.s4),
                    Row(
                      children: [
                        plusBtn,
                        const SizedBox(width: AppSpacing.s4),
                        cameraBtn,
                        const SizedBox(width: AppSpacing.s4),
                        galleryBtn,
                        const SizedBox(width: AppSpacing.s4),
                        micBtn,
                      ],
                    ),
                  ],
                )
              : Row(
                  children: [
                    plusBtn,
                    const SizedBox(width: AppSpacing.s4),
                    cameraBtn,
                    const SizedBox(width: AppSpacing.s4),
                    galleryBtn,
                    const SizedBox(width: AppSpacing.s4),
                    micBtn,
                    const SizedBox(width: AppSpacing.s8),
                    inputField,
                    const SizedBox(width: AppSpacing.s8),
                    trailingAction,
                  ],
                ),
        );
      },
    );
  }
}
