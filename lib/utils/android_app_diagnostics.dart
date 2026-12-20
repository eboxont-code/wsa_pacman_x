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
  for (final rawLine in output.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (!line.startsWith('package:')) continue;
    final packageName = line.substring('package:'.length).trim();
    if (isSafeAndroidPackageName(packageName)) packages.add(packageName);
  }
  return packages.toList()..sort();
}

/// Extracts the app UID from Package Manager's read-only package listing.
/// Returns null when the output is missing or ambiguous rather than guessing.
int? extractAndroidPackageUid(String output) {
  final matches = RegExp(r'\buid:(\d+)\b', caseSensitive: false)
      .allMatches(output)
      .map((match) => int.tryParse(match.group(1)!))
      .whereType<int>()
      .toSet();
  return matches.length == 1 ? matches.single : null;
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
        r'|VpnService|VpnManager|VpnDialogs|VpnConfirm|com\.android\.vpndialogs|ConfirmDialog|BIND_VPN_SERVICE|android\.net\.VpnService|AndroidRuntime|FATAL EXCEPTION|Fatal signal|ActivityTaskManager|ActivityManager|PackageManager|Permission Denial|SecurityException|AppOps|Bad call made by uid|does not belong to uid|ACTIVATE_VPN|CONTROL_VPN|no_config_vpn|DISALLOW_CONFIG_VPN|ForegroundService|RemoteServiceException|Process .* has died|Killing ',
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


/// Validate a single APK inside a standard Android system app partition.
/// Never remount a partition or change permissions to make a pull succeed.
bool isSafeAndroidSystemApkPath(String path) {
  if (RegExp(r'[\s\x00]').hasMatch(path)) return false;
  final match = RegExp(
    r'^/(?:system|system_ext|product|vendor|odm)/(?:app|priv-app)/(.+)$',
  ).firstMatch(path);
  if (match == null) return false;
  final segments = match.group(1)!.split('/');
  final safeSegment = RegExp(r'^[A-Za-z0-9._+-]+$');
  return segments.isNotEmpty &&
      segments.last.endsWith('.apk') &&
      segments.every((segment) =>
          segment.isNotEmpty &&
          segment != '.' &&
          segment != '..' &&
          safeSegment.hasMatch(segment));
}

String? extractAndroidSystemApkPath(String output) {
  final paths = output
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.startsWith('package:'))
      .map((line) => line.substring('package:'.length).trim())
      .toList();
  if (paths.length != 1 || !isSafeAndroidSystemApkPath(paths.single)) {
    return null;
  }
  return paths.single;
}

String selectAndroidVpnConsentApkManifest(String xmlTreeOutput) {
  final hasManifest = RegExp(r'^\s*E:\s+manifest(?:\s|$)', multiLine: true)
      .hasMatch(xmlTreeOutput);
  final hasApplication = RegExp(r'^\s*E:\s+application(?:\s|$)', multiLine: true)
      .hasMatch(xmlTreeOutput);
  if (!hasManifest || !hasApplication) {
    return '[AAPT2 output did not contain a recognisable manifest and application tree; the system consent APK manifest is inconclusive.]';
  }
  final packageName = RegExp(r'\bpackage\s*=\s*"([^"]+)"')
      .firstMatch(xmlTreeOutput)?.group(1);
  final controlVpn = xmlTreeOutput.contains('android.permission.CONTROL_VPN');
  final confirmDialog = xmlTreeOutput.contains('ConfirmDialog');
  final relevantLines = xmlTreeOutput
      .split(RegExp(r'\r?\n'))
      .where((line) => RegExp(
            r'^\s*E:\s+(manifest|application|uses-permission|activity)|package\s*=|android:name|CONTROL_VPN|ConfirmDialog',
            caseSensitive: false,
          ).hasMatch(line))
      .take(160)
      .join('\n');
  return 'AAPT2 successfully parsed the installed com.android.vpndialogs APK AndroidManifest.xml.\n'
      'Manifest package: ' + (packageName ?? 'not extracted') + '.\n'
      'CONTROL_VPN permission declared: ' + (controlVpn ? 'yes' : 'no') + '.\n'
      'ConfirmDialog activity reference present: ' + (confirmDialog ? 'yes' : 'no') + '.\n'
      'Filtered manifest declarations:\n' + sanitizeAndroidDiagnosticText(relevantLines);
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

AndroidAppDiagnosticCommandResult? _findAndroidDiagnosticCommand(
  List<AndroidAppDiagnosticCommandResult> commands,
  String label,
) {
  for (final command in commands) {
    if (command.label == label) return command;
  }
  return null;
}

/// Produces a cautious, provider-neutral read-only assessment of Android's
/// VPN consent infrastructure. Different package UIDs are normal; the
/// important evidence is what UID AppOps actually rejects and why.
String buildAndroidVpnConsentHealthAssessment(
  List<AndroidAppDiagnosticCommandResult> commands, {
  required String packageName,
}) {
  const providerUidLabel = 'Installed app package UID (read-only)';
  const dialogUidLabel = 'Android VPN consent package UID (read-only)';
  const controlVpnLabel = 'Android VPN consent CONTROL_VPN permission (read-only)';
  const appOpsLabel = 'Provider ACTIVATE_VPN AppOp state (read-only)';
  const restrictionLabel = 'Android user VPN configuration restrictions (read-only)';
  const logLabel = 'Recent package, VPN consent and AppOps logs (filtered)';

  final dialogUidCommand = _findAndroidDiagnosticCommand(commands, dialogUidLabel);
  final restrictionCommand = _findAndroidDiagnosticCommand(commands, restrictionLabel);
  final appOpsCommand = _findAndroidDiagnosticCommand(commands, appOpsLabel);
  final controlCommand = _findAndroidDiagnosticCommand(commands, controlVpnLabel);
  final logCommand = _findAndroidDiagnosticCommand(commands, logLabel);
  final vpnDumpCommand = _findAndroidDiagnosticCommand(commands, 'Android VPN manager state (read-only)');

  // The package-specific checks are added only when Android discovers this
  // package as a VpnService provider (or the service query itself fails).
  if (dialogUidCommand == null &&
      restrictionCommand == null &&
      appOpsCommand == null &&
      controlCommand == null &&
      logCommand == null &&
      vpnDumpCommand == null) {
    return '';
  }

  final providerUid = extractAndroidPackageUid(
    _findAndroidDiagnosticCommand(commands, providerUidLabel)?.stdout ?? '',
  );
  final dialogUid = extractAndroidPackageUid(dialogUidCommand?.stdout ?? '');
  final lines = <String>[
    'Target VPN provider: $packageName.',
  ];

  if (providerUid != null) {
    lines.add('Provider package UID: $providerUid.');
  } else {
    lines.add('Provider package UID: unavailable or ambiguous in this capture.');
  }

  if (dialogUid != null) {
    lines.add('Android VPN consent package UID: $dialogUid.');
  } else {
    lines.add('Android VPN consent package UID: unavailable or ambiguous in this capture.');
  }

  if (providerUid != null && dialogUid != null) {
    if (providerUid == dialogUid) {
      lines.add(
        'The provider and VPN consent package report the same UID. Verify the package/shared-user metadata; do not change it automatically.',
      );
    } else {
      lines.add(
        'The provider and VPN consent package have different UIDs. That is normal for separate Android packages and is not, by itself, a fault.',
      );
    }
  }

  final controlOutput = controlCommand?.stdout.trim().toLowerCase() ?? '';
  if (controlCommand == null || controlCommand.exitCode != 0 || controlOutput.isEmpty) {
    lines.add('CONTROL_VPN grant: inconclusive; the read-only permission query did not return a result.');
  } else if (RegExp(r'\bdenied\b|not granted').hasMatch(controlOutput)) {
    lines.add('CONTROL_VPN grant: DENIED for com.android.vpndialogs. This is a system consent-component permission problem that needs investigation.');
  } else if (RegExp(r'\bgranted\b').hasMatch(controlOutput)) {
    lines.add('CONTROL_VPN grant: granted for com.android.vpndialogs.');
  } else {
    lines.add('CONTROL_VPN grant: unrecognised result; inspect the raw permission-query output.');
  }

  final restrictions = restrictionCommand?.stdout ?? '';
  final vpnConfigurationRestricted = restrictionCommand != null &&
      restrictionCommand.exitCode == 0 &&
      RegExp(r'\bno_config_vpn\b|DISALLOW_CONFIG_VPN', caseSensitive: false)
          .hasMatch(restrictions);
  if (restrictionCommand != null && restrictionCommand.exitCode == 0) {
    if (vpnConfigurationRestricted) {
      lines.add(
        'VPN configuration restriction: no_config_vpn / DISALLOW_CONFIG_VPN is present in the captured user-restriction output. Android VPN consent UI checks this restriction; its source still needs attribution.',
      );
    } else {
      lines.add(
        'VPN configuration restriction: no_config_vpn was not visible in the captured restriction excerpt. This does not prove that every restriction source is clear.',
      );
    }
  } else {
    lines.add('VPN configuration restriction: inconclusive; the read-only user-restriction dump failed or was unavailable.');
  }

  final appOpsOutput = appOpsCommand?.stdout.trim() ?? '';
  if (appOpsCommand != null && appOpsCommand.exitCode == 0) {
    lines.add(
      appOpsOutput.isEmpty
          ? 'ACTIVATE_VPN AppOp: the query returned no explicit state; this is not proof of consent.'
          : 'ACTIVATE_VPN AppOp query: $appOpsOutput',
    );
    if (RegExp(r'ACTIVATE_VPN\s*:\s*(?:ignore|ignored)\b', caseSensitive: false)
        .hasMatch(appOpsOutput)) {
      lines.add(
        'ACTIVATE_VPN is currently ignored (not pre-authorized). That is not a root-cause diagnosis by itself: Android normally keeps this operation ignored until the user successfully grants VPN consent. Do not manually change this AppOp.',
      );
    }
  } else {
    lines.add('ACTIVATE_VPN AppOp: inconclusive; the read-only AppOps query was unavailable.');
  }

  final logOutput = logCommand?.stdout ?? '';
  // The log buffer is shared across packages and is intentionally not cleared.
  // Attribute an AppOps identity failure only when the exception line names
  // this exact target package; otherwise a recent attempt from another VPN
  // provider could contaminate this package's report.
  final targetIdentityFailureLines = logOutput
      .split(RegExp(r'\r?\n'))
      .where((line) =>
          line.contains('"$packageName"') &&
          RegExp(
            r'Bad call made by uid|does not belong to (?:caller )?uid|Specified package .* under uid',
            caseSensitive: false,
          ).hasMatch(line))
      .toList();
  final appOpsIdentityFailure = targetIdentityFailureLines.isNotEmpty;
  if (appOpsIdentityFailure) {
    final callerMatch = RegExp(r'(?:Bad call made by uid|does not belong to (?:caller )?uid|Specified package .+? under uid)\s+(\d+)', caseSensitive: false)
        .firstMatch(targetIdentityFailureLines.join('\n'));
    final callerUid = callerMatch == null ? null : int.tryParse(callerMatch.group(1)!);
    lines.add(
      'AppOps identity failure: the recent log excerpt contains a package/UID verification SecurityException for the VPN consent path.',
    );
    if (callerUid != null) {
      lines.add('AppOps log caller UID: $callerUid.');
      if (dialogUid != null && callerUid == dialogUid && providerUid != null && callerUid != providerUid) {
        lines.add(
          'The logged caller UID matches com.android.vpndialogs and differs from the VPN provider UID. This localises the failing call to the consent/system side of the hand-off, but does not yet identify which framework or image component propagated the wrong UID.',
        );
      } else if (providerUid != null && callerUid == providerUid) {
        lines.add(
          'The logged caller UID matches the provider package UID; inspect the exact stack and package identity before attributing the failure to VpnDialogs.',
        );
      } else {
        lines.add(
          'Compare this caller UID with both package identity records; do not infer the caller from a UID value captured on an earlier run.',
        );
      }
    }
    lines.add(
      'This exception occurs in Android package/AppOps identity validation, before a provider can establish its VPN tunnel. Do not fix it by changing package ownership, granting AppOps, or bypassing Android consent.',
    );
  } else if (logCommand != null && logCommand.exitCode == 0) {
    lines.add('AppOps identity failure: no matching package/UID exception was found in the captured recent log excerpt.');
  } else {
    lines.add('AppOps identity failure: inconclusive because the relevant log capture was unavailable.');
  }

  if (vpnDumpCommand != null && vpnDumpCommand.exitCode == 0) {
    final vpnDump = vpnDumpCommand.stdout.trim();
    lines.add(
      vpnDump.isEmpty
          ? 'VPN manager state: the dump returned no readable state.'
          : 'VPN manager state: read-only dump captured; inspect the raw section for prepared/active package and user state.',
    );
  } else {
    lines.add('VPN manager state: inconclusive; dumpsys vpn was unavailable.');
  }

  if (vpnConfigurationRestricted || appOpsIdentityFailure) {
    lines.add(
      'OVERALL VPN CONSENT STATUS: BLOCKED — Android did not complete the selected app’s VPN-consent hand-off. The provider cannot establish its tunnel until Android grants consent.',
    );
    if (vpnConfigurationRestricted) {
      lines.add(
        'Why this matters: Android’s standard VpnDialogs ConfirmDialog checks DISALLOW_CONFIG_VPN and exits instead of presenting the normal approval UI while this restriction is active. This matches a provider returning from its VPN permission request without approval. The capture does not identify who or what set the restriction.',
      );
    }
    if (appOpsIdentityFailure) {
      lines.add(
        'A separate AppOps package/UID verification exception was also captured during the consent path. This is a system-side identity/handoff failure, not a tunnel protocol or server failure.',
      );
    }
    lines.add(
      'Do not keep retrying the provider, grant ACTIVATE_VPN manually, clear restrictions, or change package ownership. Those actions do not repair the verified consent path and can bypass Android security.',
    );
  }

  final manifestCommand = _findAndroidDiagnosticCommand(
    commands,
    'Android VPN consent APK manifest (AAPT2)',
  );
  final manifestOutput = manifestCommand?.stdout ?? '';
  if (manifestCommand == null ||
      manifestCommand.exitCode != 0 ||
      !manifestOutput.contains('AAPT2 successfully parsed the installed com.android.vpndialogs APK')) {
    lines.add('System VPN consent APK manifest: inconclusive; the installed system APK could not be safely copied or parsed.');
  } else {
    lines.add(
      'System VPN consent APK manifest: parsed. ' +
      manifestOutput.split('\n').where((line) =>
        line.startsWith('Manifest package:') ||
        line.startsWith('CONTROL_VPN permission declared:') ||
        line.startsWith('ConfirmDialog activity reference present:')
      ).join(' '),
    );
  }

  final signingCommand = _findAndroidDiagnosticCommand(
    commands,
    'Android VPN consent package signing metadata (read-only)',
  );
  if (signingCommand != null &&
      signingCommand.exitCode == 0 &&
      signingCommand.stdout.trim().isNotEmpty) {
    lines.add('System VPN consent signing metadata: Package Manager signing-related output was captured; it is not an independently verified certificate fingerprint.');
  } else {
    lines.add('System VPN consent signing metadata: inconclusive; Package Manager returned no signing-related output.');
  }

  lines.add(
    'This health check is diagnostic only. It does not approve consent, alter AppOps, clear restrictions, or change Android/Windows networking.',
  );
  return lines.join('\n');
}

String buildAndroidAppDiagnosticAssessment(
  List<AndroidAppDiagnosticCommandResult> commands, {
  String packageName = 'the selected package',
}) {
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
  final serviceQuery = _findAndroidDiagnosticCommand(
    commands,
    'Device-wide Android VPN service query (supported Package Manager syntax)',
  );
  var packageDiscoveryFinding = '';
  if (serviceQuery != null && serviceQuery.exitCode == 0) {
    final discoveredForPackage = serviceQuery.stdout
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .any((line) => line.startsWith('$packageName/'));
    packageDiscoveryFinding = discoveredForPackage
        ? ' Package Manager does list a VPN service component for this package, so the base-APK manifest result is incomplete or another installed package component must be inspected.'
        : ' The successful device-wide Package Manager query did not list a VPN service component for $packageName; Android does not currently discover this installed package as a standard VPN provider on this WSA image.';
  } else {
    packageDiscoveryFinding = ' The device-wide Package Manager VPN-service query was unavailable, so package discovery remains inconclusive.';
  }
  return 'The inspected base APK does not show one service containing both '
      'the Android VPN action and BIND_VPN_SERVICE permission. This does not '
      'rule out other app features or declarations in installed split APKs.' +
      packageDiscoveryFinding +
      ' A VPN-related permission prompt alone is not proof that the package implements a usable Android VPN service.';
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
    ..writeln('Privacy: report stays on this PC. App and system APKs are temporarily copied for manifest inspection, then deleted; neither is uploaded.')
    ..writeln()
    ;
  final consentAssessment = buildAndroidVpnConsentHealthAssessment(
    commands,
    packageName: packageName,
  );
  if (consentAssessment.isNotEmpty) {
    buffer
      ..writeln('=== VPN consent health check (read-only) ===')
      ..writeln(consentAssessment)
      ..writeln();
  }
  buffer
    ..writeln('=== Automated assessment (read-only) ===')
    ..writeln(buildAndroidAppDiagnosticAssessment(commands, packageName: packageName))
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
