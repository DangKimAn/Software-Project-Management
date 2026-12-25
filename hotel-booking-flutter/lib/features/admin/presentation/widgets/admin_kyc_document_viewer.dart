import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:hotel_booking_flutter/features/admin/presentation/view_models/admin_portal_view_model.dart';
import 'package:hotel_booking_flutter/features/admin/presentation/theme/admin_studio_tokens.dart';
import 'package:hotel_booking_flutter/features/admin/presentation/widgets/admin_studio_widgets.dart';
import 'package:hotel_booking_flutter/features/host/presentation/utils/excel_export_helper.dart';
import 'package:hotel_booking_flutter/shared/widgets/app_image.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Giải thuật hiển thị chứng từ định danh KYC bảo mật cho Quản trị viên:
/// 1. Tải dữ liệu nhị phân (`Uint8List`) qua kênh xác thực Header (`Authorization` + `X-Document-Stream-Token`),
///    không nhúng token vào URL query string hay mở trình duyệt ngoài làm lộ phiên xem tài liệu.
/// 2. Hiển thị ảnh trực tiếp trong bộ nhớ (`Image.memory`), hỗ trợ phóng to bằng `InteractiveViewer`,
///    và hỗ trợ tải xuống tệp PDF Giấy phép KD đã xác thực bằng luồng byte an toàn.
/// 3. Đồng bộ lại dữ liệu khi `applicationId` hoặc `document['id']` thay đổi trong `didUpdateWidget`.
class AdminKycDocumentViewer extends StatefulWidget {
  /// Khởi tạo khung xem chứng từ định danh KYC bảo mật cho hồ sơ `applicationId`.
  const AdminKycDocumentViewer({
    super.key,
    required this.viewModel,
    required this.applicationId,
    required this.document,
  });

  final AdminPortalViewModel viewModel;
  final String applicationId;
  final Map<String, dynamic> document;

  /// Tạo đối tượng quản lý trạng thái tải dữ liệu nhị phân chứng từ KYC.
  @override
  State<AdminKycDocumentViewer> createState() => _AdminKycDocumentViewerState();
}

class _AdminKycDocumentViewerState extends State<AdminKycDocumentViewer> {
  Uint8List? _bytes;
  bool _loading = false;
  bool _downloadingPdf = false;
  String? _errorMessage;
  String? _pdfStatusMessage;

  String get _documentId => '${widget.document['id'] ?? ''}'.trim();
  String get _mimeType =>
      '${widget.document['mimeType'] ?? ''}'.trim().toLowerCase();
  String get _streamToken => '${widget.document['streamToken'] ?? ''}'.trim();
  String get _legacyUrl {
    final raw =
        '${widget.document['url'] ?? widget.document['fileUrl'] ?? widget.document['documentUrl'] ?? ''}'
            .trim();
    return (raw == 'null' || raw == '-') ? '' : raw;
  }

  bool get _isPdf =>
      _mimeType == 'application/pdf' ||
      _legacyUrl.toLowerCase().endsWith('.pdf');

  @override
  void initState() {
    super.initState();
    if (!_isPdf && _documentId.isNotEmpty && widget.applicationId.isNotEmpty) {
      _loadBytes();
    }
  }

  @override
  void didUpdateWidget(covariant AdminKycDocumentViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldDocId = '${oldWidget.document['id'] ?? ''}'.trim();
    final oldStreamToken = '${oldWidget.document['streamToken'] ?? ''}'.trim();
    if (oldWidget.applicationId != widget.applicationId ||
        oldDocId != _documentId ||
        oldStreamToken != _streamToken) {
      setState(() {
        _bytes = null;
        _errorMessage = null;
        _pdfStatusMessage = null;
        _loading = false;
        _downloadingPdf = false;
      });
      if (!_isPdf &&
          _documentId.isNotEmpty &&
          widget.applicationId.isNotEmpty) {
        _loadBytes();
      }
    }
  }

  Future<void> _loadBytes() async {
    if (_loading) return;
    final requestedAppId = widget.applicationId;
    final requestedDocId = _documentId;
    setState(() {
      _loading = true;
      _errorMessage = null;
    });
    try {
      final data = await widget.viewModel.fetchAdminHostDocumentBytes(
        requestedAppId,
        requestedDocId,
        streamToken: _streamToken,
      );
      if (!mounted ||
          widget.applicationId != requestedAppId ||
          _documentId != requestedDocId) {
        return;
      }
      setState(() {
        _bytes = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted ||
          widget.applicationId != requestedAppId ||
          _documentId != requestedDocId) {
        return;
      }
      setState(() {
        _loading = false;
        _errorMessage = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể tải ảnh chứng từ KYC.',
        );
      });
    }
  }

  // Giải thuật tải tệp PDF Giấy phép KD qua kênh xác thực Header (Authorization + X-Document-Stream-Token):
  // Tuyệt đối không chèn token lên URL query string; nhận Uint8List rồi kích hoạt tải Blob an toàn.
  Future<void> _downloadProtectedPdf() async {
    if (_downloadingPdf ||
        _documentId.isEmpty ||
        widget.applicationId.isEmpty) {
      return;
    }
    setState(() {
      _downloadingPdf = true;
      _errorMessage = null;
      _pdfStatusMessage = null;
    });
    try {
      final bytes = _bytes ??
          await widget.viewModel.fetchAdminHostDocumentBytes(
            widget.applicationId,
            _documentId,
            streamToken: _streamToken,
          );
      if (!mounted) return;
      _bytes = bytes;
      final rawName = '${widget.document['originalFilename'] ?? ''}'.trim();
      final safeName =
          rawName.isNotEmpty && rawName.toLowerCase().endsWith('.pdf')
              ? rawName
              : 'kyc-${widget.applicationId}-$_documentId.pdf';
      final downloaded = await exportPdfBytesFile(
        bytes: bytes,
        fileName: safeName,
      );
      if (!mounted) return;
      setState(() {
        _downloadingPdf = false;
        _pdfStatusMessage = downloaded
            ? 'Đã tải xuống tài liệu PDF ($safeName).'
            : 'Đã tải dữ liệu PDF (${(bytes.length / 1024).toStringAsFixed(1)} KB) qua kênh xác thực.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloadingPdf = false;
        _errorMessage = AdminPortalViewModel.extractErrorMessage(
          e,
          'Không thể tải tệp PDF chứng từ KYC.',
        );
      });
    }
  }

  Future<void> _openZoomDialog() async {
    final bytes = _bytes;
    if (bytes == null || bytes.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AdminStudioTokens.cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AdminStudioTokens.cardRadius),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760, maxHeight: 640),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${widget.document['documentType'] ?? 'cccd'} · ${widget.document['side'] ?? 'front'}',
                        style: AdminStudioTokens.cardTitle,
                      ),
                    ),
                    AdminStudioCircleButton(
                      icon: LucideIcons.x,
                      tooltip: 'Đóng xem phóng to',
                      circleColor: AdminStudioTokens.softCircle,
                      onTap: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: InteractiveViewer(
                      minScale: 0.8,
                      maxScale: 4.0,
                      child: Image.memory(bytes, fit: BoxFit.contain),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final docTitle =
        '${widget.document['documentType'] ?? 'cccd'} / ${widget.document['side'] ?? 'front'}';
    final filename = '${widget.document['originalFilename'] ?? ''}'.trim();

    return AdminStudioInnerCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(docTitle, style: AdminStudioTokens.cardTitle),
          if (filename.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(filename, style: AdminStudioTokens.cardSubtitle),
          ],
          const SizedBox(height: 8),
          if (_isPdf) ...[
            const Text(
              'Chứng từ định dạng PDF đã lưu trữ an toàn trên kho KYC riêng tư.',
              style: AdminStudioTokens.bodyRegular,
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 6),
              Text(
                _errorMessage!,
                style: AdminStudioTokens.bodyRegular.copyWith(
                  color: AdminStudioTokens.dangerInk,
                ),
              ),
            ],
            if (_pdfStatusMessage != null) ...[
              const SizedBox(height: 6),
              Text(
                _pdfStatusMessage!,
                style: AdminStudioTokens.metaCaption.copyWith(
                  color: AdminStudioTokens.bentoSolidEmerald,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (_documentId.isNotEmpty && widget.applicationId.isNotEmpty) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: Key('admin_kyc_download_pdf_$_documentId'),
                onPressed: _downloadingPdf ? null : _downloadProtectedPdf,
                icon: _downloadingPdf
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.fileDown, size: 16),
                label: Text(
                  _downloadingPdf
                      ? 'Đang tải tài liệu PDF...'
                      : 'Tải / Xem Giấy phép PDF',
                ),
              ),
            ],
          ] else if (_loading)
            const SizedBox(
              height: 140,
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (_errorMessage != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    _errorMessage!,
                    style: AdminStudioTokens.bodyRegular.copyWith(
                      color: AdminStudioTokens.dangerInk,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _loadBytes,
                  child: const Text('Thử lại'),
                ),
              ],
            )
          else if (_bytes != null && _bytes!.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.memory(
                _bytes!,
                height: 180,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _openZoomDialog,
              icon: const Icon(LucideIcons.zoomIn, size: 16),
              label: const Text('Xem phóng to tài liệu'),
            ),
          ] else if (_documentId.isEmpty && _legacyUrl.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: AppImage(
                imageUrl: _legacyUrl,
                height: 180,
                width: double.infinity,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
