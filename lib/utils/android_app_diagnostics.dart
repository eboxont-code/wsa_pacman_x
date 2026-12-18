import 'package:wsa_pacman/utils/vpn_support.dart';

/// Read-only diagnostics for any installed Android package in WSA.
/// Reports stay local and are never uploaded. Sensitive-looking data is
/// redacted before a report is displayed or copied.
class AndroidAppDiagnosticCommandResult {
  const AndroidAppDiagnosticCommandResult({
    required this.label,
    required this.exitCode,
    this.stdout = '',
    this.stderr = '',
  });
  final String label;
  final int exitCode;
  final String stdout;
  final String stderr;
}

/// Parses the output of `pm list packages -3` into a safe, unique and
/// deterministic list of user-installed Android package names.
List<String> parseInstalledAndroidPackages(String output) {
  final packages = <String>{};
  for (final rawLine in output.split(RegExp(r'\\r?\\n'))) {
    final line = rawLine.trim();
    if (!line.startsWith('package:')) continue;
    final packageName = line.substring('package:'.length).trim();
    if (isSafeAndroidPackageName(packageName)) packages.add(packageName);
  }
  return packages.toList()..sort();
}

String sanitizeAndroidDiagnosticText(String value) {
  final result = <String>[];
  final sensitiveLine = RegExp(
    r'(password|passphrase|mnemonic|seed phrase|private[_ -]?key|authorization|bearer|access[_ -]?token|refresh[_ -]?token|api[_ -]?key|token)',
    caseSensitive: false,
  );
  final sensitiveAssignment = RegExp(
    r"""((?:password|passphrase|mnemonic|seed phrase|private[_ -]?key|authorization|bearer|access[_ -]?token|refresh[_ -]?token|api[_ -]?key)\s*[:=]\s*)[^\r\n,;]+""",
    caseSensitive: false,
  );
  final urlQuery = RegExp(r'(https?://[^\s?]+)\?[^\s]+');
  final email = RegExp(
    r'\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b',
    caseSensitive: false,
  );
  for (final rawLine in value.split(RegExp(r'\r?\n'))) {
    if (rawLine.trim().isEmpty) continue;
    if (sensitiveLine.hasMatch(rawLine) && !sensitiveAssignment.hasMatch(rawLine)) {
      result.add('[REDACTED: potentially sensitive log line]');
      continue;
    }
    var line = rawLine.replaceAllMapped(
      sensitiveAssignment,
      (match) => (match.group(1) ?? '') + '[REDACTED]',
    );
    line = line.replaceAllMapped(
      urlQuery,
      (match) => (match.group(1) ?? '') + '?[REDACTED]',
    );
    line = line.replaceAll(email, '[REDACTED_EMAIL]');
    if (line.length > 600) line = line.substring(0, 597) + '...';
    result.add(line);
  }
  return result.join('\n');
}

String limitAndroidDiagnosticSection(String value, {int maxCharacters = 2500}) {
  final safe = sanitizeAndroidDiagnosticText(value);
  if (safe.length <= maxCharacters) return safe;
  final marker = '\n[Section truncated at $maxCharacters characters.]';
  final available = maxCharacters > marker.length ? maxCharacters - marker.length : 0;
  return safe.substring(0, available) + marker;
}

/// Includes the requested package and generic Android permission, VPN,
/// package-resolution and process-lifecycle context.
String selectAndroidAppRelevantLogLines(
  String logOutput, {
  required String packageName,
  int maxLines = 140,
}) {
  final lines = logOutput.split(RegExp(r'\r?\n'));
  final anchor = RegExp(
    RegExp.escape(packageName) +
        r'|VpnService|VpnManager|VpnDialogs|VpnConfirm|com\.android\.vpndialogs|ConfirmDialog|BIND_VPN_SERVICE|android\.net\.VpnService|AndroidRuntime|FATAL EXCEPTION|Fatal signal|ActivityTaskManager|ActivityManager|PackageManager|Permission Denial|SecurityException|ForegroundService|RemoteServiceException|Process .* has died|Killing ',
    caseSensitive: false,
  );
  final selected = <int>{};
  for (var i = 0; i < lines.length; i++) {
    if (!anchor.hasMatch(lines[i])) continue;
    final start = i > 2 ? i - 2 : 0;
    final end = i + 8 < lines.length ? i + 8 : lines.length - 1;
    for (var j = start; j <= end; j++) selected.add(j);
  }
  final indices = selected.toList()..sort();
  final bounded = indices.length > maxLines
      ? indices.sublist(indices.length - maxLines)
      : indices;
  if (bounded.isEmpty) {
    return '[No matching package, Android permission, VPN or app-lifecycle log lines were found in the recent buffer.]';
  }
  return sanitizeAndroidDiagnosticText(
    bounded.map((index) => lines[index]).join('\n'),
  );
}

/// Selects package service metadata. Missing lines are inconclusive because
/// Package Manager dump formats vary between Android/WSA builds.
String selectAndroidAppPackageServiceMetadata(String packageDump, {int maxLines = 120}) {
  final lines = packageDump.split(RegExp(r'\r?\n'));
  final anchor = RegExp(
    r'(Services:|Service Resolver Table|android\.net\.VpnService|BIND_VPN_SERVICE|VpnService|ServiceRecord|ServiceInfo)',
    caseSensitive: false,
  );
  final selected = <int>{};
  for (var i = 0; i < lines.length; i++) {
    if (!anchor.hasMatch(lines[i])) continue;
    final start = i > 4 ? i - 4 : 0;
    final end = i + 12 < lines.length ? i + 12 : lines.length - 1;
    for (var j = start; j <= end; j++) selected.add(j);
  }
  final indices = selected.toList()..sort();
  final bounded = indices.length > maxLines ? indices.sublist(0, maxLines) : indices;
  if (bounded.isEmpty) {
    return '[No service/component declaration lines were visible in this package dump; this alone does not prove the APK has no service.]';
  }
  return sanitizeAndroidDiagnosticText(
    bounded.map((index) => lines[index]).join('\n'),
  );
}

/// Accepts only a normal installed base APK path; arbitrary command output
/// must never be trusted as an ADB pull path.
bool isSafeAndroidBaseApkPath(String path) =>
    path.startsWith('/data/app/') &&
    path.endsWith('/base.apk') &&
    !path.contains('..') &&
    !RegExp(r'[\s\x00]').hasMatch(path);

String? extractAndroidBaseApkPath(String packagePathOutput) {
  for (final rawLine in packagePathOutput.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (!line.startsWith('package:')) continue;
    final path = line.substring('package:'.length).trim();
    if (isSafeAndroidBaseApkPath(path)) return path;
  }
  return null;
}

/// Summarises service declarations found in installed base.apk. The VPN
/// action and BIND_VPN_SERVICE permission must belong to the same service.
/// Split APKs may contain additional components; the device-wide Package
/// Manager query remains the source of truth for currently registered services.
String selectAndroidAppApkManifestServiceEntries(
  String xmlTreeOutput, {
  int maxLines = 160,
}) {
  final lines = xmlTreeOutput.split(RegExp(r'\r?\n'));
  final hasManifest = lines.any(
    (line) => RegExp(r'^\s*E:\s+manifest(?:\s|$)', caseSensitive: false).hasMatch(line),
  );
  final hasApplication = lines.any(
    (line) => RegExp(r'^\s*E:\s+application(?:\s|$)', caseSensitive: false).hasMatch(line),
  );
  if (!hasManifest || !hasApplication) {
    return '[AAPT2 output did not contain a recognisable manifest and application tree; service declarations are inconclusive.]';
  }

  final serviceHeader = RegExp(r'^(\s*)E:\s+service(?:\s|$)', caseSensitive: false);
  final serviceStarts = <int>[];
  for (var i = 0; i < lines.length; i++) {
    if (serviceHeader.hasMatch(lines[i])) serviceStarts.add(i);
  }
  if (serviceStarts.isEmpty) {
    return 'AAPT2 successfully parsed the installed base APK AndroidManifest.xml.\n'
        'Declared Android service elements: 0.\n'
        'No <service> element is declared in this base APK manifest.';
  }

  final selected = <int>{};
  final serviceBlocks = <String>[];
  final serviceSibling = RegExp(
    r'^\s*E:\s+(?:activity|activity-alias|meta-data|provider|receiver|service)(?:\s|$)',
    caseSensitive: false,
  );
  for (final start in serviceStarts) {
    final header = serviceHeader.firstMatch(lines[start])!;
    final indent = header.group(1)!.length;
    final serviceLines = <String>[lines[start]];
    selected.add(start);
    for (var i = start + 1; i < lines.length; i++) {
      final sibling = serviceSibling.firstMatch(lines[i]);
      if (sibling != null && sibling.group(0)!.indexOf('E:') <= indent) break;
      selected.add(i);
      serviceLines.add(lines[i]);
    }
    serviceBlocks.add(serviceLines.join('\n'));
  }

  final hasVpnAction = serviceBlocks.any((service) => service.contains('android.net.VpnService'));
  final hasBindingPermission = serviceBlocks.any((service) => service.contains('android.permission.BIND_VPN_SERVICE'));
  final hasCompleteVpnService = serviceBlocks.any(
    (service) =>
        service.contains('android.net.VpnService') &&
        service.contains('android.permission.BIND_VPN_SERVICE'),
  );
  final selectedLines = selected.toList()..sort();
  final bounded = selectedLines.length > maxLines
      ? selectedLines.sublist(0, maxLines)
      : selectedLines;
  final detail = sanitizeAndroidDiagnosticText(
    bounded.map((index) => lines[index]).join('\n'),
  );
  return 'AAPT2 successfully parsed the installed base APK AndroidManifest.xml.\n'
      'Declared Android service elements: ' + serviceStarts.length.toString() +
      '.\nAt least one service contains the android.net.VpnService action: ' +
      (hasVpnAction ? 'yes' : 'no') +
      '.\nAt least one service uses android.permission.BIND_VPN_SERVICE: ' +
      (hasBindingPermission ? 'yes' : 'no') +
      '.\nA single service contains both required VPN declarations: ' +
      (hasCompleteVpnService ? 'yes' : 'no') +
      '.\nService declarations:\n' + detail;
}

String buildAndroidAppDiagnosticAssessment(List<AndroidAppDiagnosticCommandResult> commands) {
  AndroidAppDiagnosticCommandResult? manifest;
  for (final command in commands) {
    if (command.label == 'Installed app base APK manifest service declarations (AAPT2)') {
      manifest = command;
      break;
    }
  }
  final parsed = manifest != null &&
      manifest.exitCode == 0 &&
      manifest.stdout.contains('AAPT2 successfully parsed the installed base APK AndroidManifest.xml');
  if (!parsed) {
    return 'The installed app base APK manifest could not be inspected conclusively. '
        'Do not infer whether the package provides an Android VPN service from this result.';
  }
  if (manifest!.stdout.contains('A single service contains both required VPN declarations: yes.')) {
    return 'The installed app base APK declares a service containing both '
        'android.net.VpnService and android.permission.BIND_VPN_SERVICE. '
        'Confirm that Package Manager also discovers it on this WSA image.';
  }
  return 'The inspected base APK does not show one service containing both '
      'the Android VPN action and BIND_VPN_SERVICE permission. This does not '
      'rule out other app features or declarations in installed split APKs. '
      'Use the device-wide Package Manager query to confirm whether Android '
      'currently discovers a VPN service for this package.';
}

String buildAndroidAppDiagnosticReport({
  required DateTime capturedAt,
  required String packageName,
  required List<AndroidAppDiagnosticCommandResult> commands,
}) {
  final buffer = StringBuffer()
    ..writeln('WSA PacMan — Android app diagnostic report')
    ..writeln('Captured: ' + capturedAt.toUtc().toIso8601String())
    ..writeln('Target package: ' + packageName)
    ..writeln('Mode: read-only; existing Android logs were not cleared.')
    ..writeln('Privacy: report stays on this PC. The installed base APK is temporarily copied for manifest inspection, then deleted; it is not uploaded.')
    ..writeln()
    ..writeln('=== Automated assessment (read-only) ===')
    ..writeln(buildAndroidAppDiagnosticAssessment(commands))
    ..writeln();
  for (final command in commands) {
    buffer
      ..writeln('=== ' + command.label + ' ===')
      ..writeln('Exit code: ' + command.exitCode.toString());
    final stdout = sanitizeAndroidDiagnosticText(command.stdout).trim();
    final stderr = sanitizeAndroidDiagnosticText(command.stderr).trim();
    buffer
      ..writeln('STDOUT:')
      ..writeln(stdout.isEmpty ? '(empty)' : stdout)
      ..writeln('STDERR:')
      ..writeln(stderr.isEmpty ? '(empty)' : stderr)
      ..writeln();
  }
  final report = buffer.toString();
  if (report.length <= 28000) return report;
  return report.substring(0, 27970) + '\n[Report truncated at 28,000 characters.]';
}
