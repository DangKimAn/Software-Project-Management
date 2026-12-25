// @dart=3.3
// CONFLICT-RESOLVED: Hợp nhất bản tools/quality/secret_and_rule_audit.dart ở root và bản trùng trong hotel-booking-flutter/tools/quality/ về một nguồn duy nhất tại root; cố định @dart=3.3 để dart format đồng nhất trên mọi phiên bản SDK và CI.
import 'dart:io';

/// Minh Thanh Villa — Automated Secret, Mock-Ban & FLUTTER_RULES Audit Tool
///
/// Usage:
///   dart run ../tools/quality/secret_and_rule_audit.dart [--strict-design]
void main(List<String> args) {
  final strictDesign = args.contains('--strict-design');
  final rootDir = _resolveFlutterProjectRoot();

  stdout.writeln(
    '====================================================================',
  );
  stdout.writeln(
    ' MINH THANH VILLA — SECURITY, ZERO-MOCK & FLUTTER_RULES AUDIT GATE',
  );
  stdout.writeln(
    ' Project Root: ${rootDir.path}',
  );
  stdout.writeln(
    '====================================================================',
  );

  final criticalViolations = <String>[];
  final designWarnings = <String>[];

  // Giải thuật quét đệ quy phát hiện rò rỉ khóa bí mật (Recursive Regex Secret Detection):
  // Duyệt toàn bộ tệp mã nguồn và cấu hình (.dart, .json, .yml, .yaml) trong cây thư mục dự án,
  // đối sánh với tập biểu thức chính quy nhận diện Private Key, API Key, JWT, VNPay/MoMo Secret.
  final secretPatterns = <String, RegExp>{
    'Private Key Block':
        RegExp(r'-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----'),
    'Google API Key': RegExp(r'AIza[0-9A-Za-z\-_]{35}'),
    'GitHub Personal Access Token': RegExp(r'ghp_[0-9A-Za-z]{36}'),
    'Hardcoded JWT Token': RegExp(
      r'eyJhbGciOi[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}',
    ),
    'VNPay Hash Secret Assignment': RegExp(
      r'''vnp_HashSecret\s*[:=]\s*['"][A-Za-z0-9]{12,}['"]''',
      caseSensitive: false,
    ),
    'MoMo Secret Key Assignment': RegExp(
      r'''momoSecretKey\s*[:=]\s*['"][A-Za-z0-9]{12,}['"]''',
      caseSensitive: false,
    ),
  };

  final scanDirs = <Directory>[
    Directory('${rootDir.path}/lib'),
    Directory('${rootDir.path}/test'),
    Directory('${rootDir.path}/integration_test'),
    Directory('${rootDir.path}/config'),
    Directory('${rootDir.path}/.github'),
    Directory('${rootDir.parent.path}/.github'),
  ];

  for (final dir in scanDirs) {
    if (!dir.existsSync()) continue;
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is! File) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (!path.endsWith('.dart') &&
          !path.endsWith('.json') &&
          !path.endsWith('.yml') &&
          !path.endsWith('.yaml')) {
        continue;
      }
      final content = entity.readAsStringSync();
      for (final entry in secretPatterns.entries) {
        if (entry.value.hasMatch(content)) {
          criticalViolations.add(
            '[SECRET-LEAK] ${entry.key} detected in ${_relPath(path, rootDir)}',
          );
        }
      }
    }
  }

  // 2. Production Zero-Mock & TLS Safety Scan in lib/
  final libDir = Directory('${rootDir.path}/lib');
  if (libDir.existsSync()) {
    final bannedProdPatterns = <String, RegExp>{
      'StandaloneBackendInterceptor in production lib/':
          RegExp(r'\bStandaloneBackendInterceptor\b'),
      'badCertificateCallback TLS bypass in production lib/':
          RegExp(r'\bbadCertificateCallback\b'),
      'seed_villas mock import in production lib/': RegExp(r'\bseed_villas\b'),
      'Hardcoded mock revenue 12500000 in production lib/':
          RegExp(r'\b12500000\b'),
      'Hardcoded mock payout 68.880.000 in production lib/':
          RegExp(r'68\.880\.000'),
      'Hardcoded mock phone 0987 654 321 in production lib/':
          RegExp(r'0987\s+654\s+321'),
      'Hardcoded mock bank Vietcombank 6868 in production lib/':
          RegExp(r'Vietcombank\s*(?:••••|\()\s*6868'),
      'Hardcoded personal Google Sheet email in production lib/':
          RegExp(r'athanhnee@gmail\.com', caseSensitive: false),
    };

    // Giải thuật kiểm tra ép kiểu tiền tệ không an toàn (`as num`) trong thư mục Host:
    // JSON tiền tệ từ MySQL DECIMAL thường có dạng chuỗi ("1200000.00"), buộc phải dùng `parseHostAmount(...)`.
    final unsafeHostCurrencyCastRegex = RegExp(
      r'''\[['"](?:totalPrice|totalAmount|basePrice|hostPayout|grossRevenue|hostRevenue|refundedAmount)['"]\]\s*as\s+num\b''',
    );

    final offBrandColorRegex = RegExp(
      r'0xFF(?:06B6D4|0891B2|ECFEFF|22D3EE|67E8F9)\b',
      caseSensitive: false,
    );

    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      final content = entity.readAsStringSync();

      for (final entry in bannedProdPatterns.entries) {
        if (entry.value.hasMatch(content)) {
          criticalViolations.add(
            '[PROD-SAFETY] ${entry.key} in ${_relPath(path, rootDir)}',
          );
        }
      }

      if (path.contains('/lib/features/host/') &&
          unsafeHostCurrencyCastRegex.hasMatch(content)) {
        criticalViolations.add(
          '[CURRENCY-CAST] Unsafe direct `as num` currency cast in ${_relPath(path, rootDir)} (use parseHostAmount)',
        );
      }

      if (offBrandColorRegex.hasMatch(content)) {
        designWarnings.add(
          '[DESIGN-RULE-4] Off-brand Cyan/Teal hex color found in ${_relPath(path, rootDir)} (expected Coral #FF385C / #FFF1F3)',
        );
      }
    }

    // Giải thuật phát hiện trùng khóa hằng `ValueKey` trên nhiều `GoRoute` trong `app_router.dart`
    // (ngăn lỗi crash `Duplicate Page.key` khi chuyển tab Host/Admin từ thông báo hoặc deep link).
    final appRouterFile =
        File('${rootDir.path}/lib/app/router/app_router.dart');
    if (appRouterFile.existsSync()) {
      final routerSource = appRouterFile.readAsStringSync();
      final keyCounts = <String, int>{};
      final valueKeyRegex = RegExp(r'''ValueKey\(\s*['"]([^'"]+)['"]\s*\)''');
      for (final m in valueKeyRegex.allMatches(routerSource)) {
        final keyVal = m.group(1)!;
        keyCounts[keyVal] = (keyCounts[keyVal] ?? 0) + 1;
      }
      for (final entry in keyCounts.entries) {
        if (entry.value > 1) {
          criticalViolations.add(
            "[ROUTER-PAGE-KEY] Duplicate constant ValueKey('${entry.key}') used ${entry.value} times in lib/app/router/app_router.dart",
          );
        }
      }
    }
  }

  // 3. Check pubspec.yaml for SF Pro font configuration (FLUTTER_RULES Section 4)
  final pubspecFile = File('${rootDir.path}/pubspec.yaml');
  if (pubspecFile.existsSync()) {
    final pubspecContent = pubspecFile.readAsStringSync();
    if (!RegExp(r'family:\s*SF Pro Display', caseSensitive: false)
        .hasMatch(pubspecContent)) {
      designWarnings.add(
        '[FONT-RULE-4] pubspec.yaml is missing SF Pro Display font family declaration',
      );
    }
  }

  // 4. Report results
  if (criticalViolations.isEmpty) {
    stdout.writeln(
        '[PASS] Zero hardcoded secrets, tokens, or production mocks found.');
  } else {
    for (final v in criticalViolations) {
      stderr.writeln('  ERROR: $v');
    }
  }

  if (designWarnings.isNotEmpty) {
    stdout.writeln(
      '\n[AUDIT WARNINGS — Baseline Findings (${designWarnings.length})]:',
    );
    for (final w in designWarnings) {
      stdout.writeln('  WARN: $w');
    }
  } else {
    stdout.writeln('[PASS] Zero design/font rule warnings detected.');
  }

  if (criticalViolations.isNotEmpty ||
      (strictDesign && designWarnings.isNotEmpty)) {
    exitCode = 1;
  }
}

Directory _resolveFlutterProjectRoot() {
  final cwd = Directory.current;
  if (File('${cwd.path}/pubspec.yaml').existsSync()) {
    return cwd;
  }
  final nested = Directory('${cwd.path}/hotel-booking-flutter');
  if (File('${nested.path}/pubspec.yaml').existsSync()) {
    return nested;
  }
  return cwd;
}

String _relPath(String fullPath, Directory rootDir) {
  final normRoot = rootDir.path.replaceAll(r'\', '/');
  if (fullPath.startsWith(normRoot)) {
    return fullPath.substring(normRoot.length + 1);
  }
  return fullPath;
}
