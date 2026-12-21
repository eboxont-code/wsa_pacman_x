import 'package:flutter_test/flutter_test.dart';
import 'package:wsa_pacman/utils/android_app_diagnostics.dart';

void main() {
  group('Installed Android app package list parsing', () {
    test('returns unique, sorted third-party package names', () {
      final packages = parseInstalledAndroidPackages(
        'package:org.example.zeta\n'
        'package:com.example.alpha\n'
        'package:org.example.zeta\n',
      );
      expect(packages, ['com.example.alpha', 'org.example.zeta']);
    });

    test('ignores headers, malformed entries and shell metacharacters', () {
      final packages = parseInstalledAndroidPackages(
        'Packages:\n'
        'package:com.example.safe\n'
        'package:com.example;reboot\n'
        'package:com.example && id\n'
        'package:com\n'
        'not-a-package:org.example.other\n',
      );
      expect(packages, ['com.example.safe']);
    });

    test('returns an empty list when no user-installed packages are present', () {
      expect(parseInstalledAndroidPackages(''), isEmpty);
      expect(parseInstalledAndroidPackages('Packages:\n'), isEmpty);
    });
  });

  group('Android package UID parsing', () {
    test('extracts one explicit UID from Package Manager output', () {
      expect(
        extractAndroidPackageUid('package:com.example.vpn uid:10071'),
        10071,
      );
      expect(extractAndroidPackageUid('package:com.example.vpn'), isNull);
    });

    test('does not guess when output contains multiple UIDs', () {
      expect(
        extractAndroidPackageUid(
          'package:com.example.vpn uid:10071\npackage:com.example.other uid:10072',
        ),
        isNull,
      );
    });
  });

  group('Android app diagnostic sanitisation', () {
    test('redacts credentials, URL query values and email addresses', () {
      final safe = sanitizeAndroidDiagnosticText(
        'api_key=secret-value\n'
        'Authorization: Bearer bearer-secret-value\n'
        'Request https://example.test/node?access_token=private-value\n'
        'Contact user@example.test\n'
        'normal package org.example.client\n',
      );
      expect(safe, isNot(contains('secret-value')));
      expect(safe, isNot(contains('bearer-secret-value')));
      expect(safe, isNot(contains('private-value')));
      expect(safe, isNot(contains('user@example.test')));
      expect(safe, contains('[REDACTED]'));
      expect(safe, contains('[REDACTED_EMAIL]'));
    });
    test('bounds long command output', () {
      final limited = limitAndroidDiagnosticSection(
        'token=private-value\n' + List.filled(2000, 'A').join(),
        maxCharacters: 500,
      );
      expect(limited.length, lessThanOrEqualTo(500));
      expect(limited, isNot(contains('private-value')));
      expect(limited, contains('Section truncated at 500 characters'));
    });
  });

  group('Android app log filtering', () {
    test('selects the requested package and Android lifecycle context', () {
      final noise = List.generate(15, (index) => 'I/OtherApp: trailing noise $index').join('\n');
      final filtered = selectAndroidAppRelevantLogLines(
        'I/OtherApp: nearby context\n'
        'I/ActivityTaskManager: START cmp=org.example.client/.MainActivity\n'
        'E/AndroidRuntime: FATAL EXCEPTION IN PROCESS org.example.client\n'
        'W/ActivityManager: Process org.example.client has died\n'
        '$noise',
        packageName: 'org.example.client',
      );
      expect(filtered, contains('org.example.client'));
      expect(filtered, contains('FATAL EXCEPTION'));
      expect(filtered, contains('Process org.example.client has died'));
      expect(filtered, isNot(contains('trailing noise 14')));
    });
    test('retains AppOps package/UID verification failures', () {
      final filtered = selectAndroidAppRelevantLogLines(
        'E/AppOps: Bad call made by uid 10026. Package "com.example.vpn" does not belong to uid 10026.\n'
        'E/VpnConfirm: SecurityException: Specified package "com.example.vpn" under uid 10026 but it is not.',
        packageName: 'com.example.vpn',
      );

      expect(filtered, contains('Bad call made by uid 10026'));
      expect(filtered, contains('does not belong to uid 10026'));
      expect(filtered, contains('Specified package "com.example.vpn"'));
    });
    test('returns a useful message when no relevant lines are present', () {
      expect(
        selectAndroidAppRelevantLogLines(
          'I/OtherApp: unrelated event\n',
          packageName: 'org.example.client',
        ),
        contains('No matching package'),
      );
    });
  });

  group('Android package metadata selection', () {
    test('keeps generic service and VPN declaration lines', () {
      final selected = selectAndroidAppPackageServiceMetadata(
        'Package [org.example.client]\n'
        '  Services:\n'
        '    org.example.client/.TunnelService:\n'
        '      permission=android.permission.BIND_VPN_SERVICE\n'
        '      Action: android.net.VpnService\n'
        '  Receivers:\n',
      );
      expect(selected, contains('TunnelService'));
      expect(selected, contains('BIND_VPN_SERVICE'));
      expect(selected, contains('android.net.VpnService'));
      expect(selected, contains('Receivers:'));
    });
    test('does not treat an empty dump excerpt as proof of no service', () {
      expect(
        selectAndroidAppPackageServiceMetadata(
          'Package [org.example.client]\n  versionName=1.0\n',
        ),
        contains('does not prove the APK has no service'),
      );
    });
  });

  group('Installed Android base APK path validation', () {
    test('extracts only a safe base.apk path', () {
      expect(
        extractAndroidBaseApkPath('package:/data/app/~~safe/org.example.client-abc/base.apk\n'),
        '/data/app/~~safe/org.example.client-abc/base.apk',
      );
      expect(
        extractAndroidBaseApkPath('package:/data/app/~~safe/org.example.client-abc/split_config.x86_64.apk\n'),
        isNull,
      );
      expect(extractAndroidBaseApkPath('package:/data/app/../../private/base.apk\n'), isNull);
    });
    test('accepts ordinary path characters and rejects traversal/whitespace', () {
      expect(
        isSafeAndroidBaseApkPath('/data/app/~~1dVjClL6w1OL-seQs6QjiQ==/org.example.client-abc/base.apk'),
        isTrue,
      );
      expect(isSafeAndroidBaseApkPath('/data/app/x0safe/provider/base.apk'), isTrue);
      expect(isSafeAndroidBaseApkPath('/data/app/../private/base.apk'), isFalse);
      expect(isSafeAndroidBaseApkPath('/data/app/provider name/base.apk'), isFalse);
    });
  });

  group('Installed Android system APK path validation', () {
    test('accepts standard system app partitions and rejects unsafe paths', () {
      expect(isSafeAndroidSystemApkPath('/system/priv-app/VpnDialogs/VpnDialogs.apk'), isTrue);
      expect(isSafeAndroidSystemApkPath('/system_ext/priv-app/VpnDialogs/VpnDialogs.apk'), isTrue);
      expect(isSafeAndroidSystemApkPath('/product/app/Example/Example.apk'), isTrue);
      expect(isSafeAndroidSystemApkPath('/data/app/com.example/base.apk'), isFalse);
      expect(isSafeAndroidSystemApkPath('/apex/com.android.foo/app.apk'), isFalse);
      expect(isSafeAndroidSystemApkPath('/system/priv-app/../etc/hosts.apk'), isFalse);
      expect(isSafeAndroidSystemApkPath('/system/priv-app/Vpn Dialogs/VpnDialogs.apk'), isFalse);
    });

    test('requires exactly one safe system APK path', () {
      expect(
        extractAndroidSystemApkPath('package:/system/priv-app/VpnDialogs/VpnDialogs.apk\n'),
        '/system/priv-app/VpnDialogs/VpnDialogs.apk',
      );
      expect(
        extractAndroidSystemApkPath(
          'package:/system/priv-app/VpnDialogs/VpnDialogs.apk\n'
          'package:/system/priv-app/VpnDialogs/split_config.apk\n',
        ),
        isNull,
      );
      expect(extractAndroidSystemApkPath('package:/data/app/example/base.apk\n'), isNull);
    });
  });

  group('Installed Android VPN consent system APK manifest inspection', () {
    test('extracts package, CONTROL_VPN and ConfirmDialog evidence', () {
      final report = selectAndroidVpnConsentApkManifest(
        '  E: manifest (line=1)\n'
        '    A: package="com.android.vpndialogs"\n'
        '    E: uses-permission (line=4)\n'
        '      A: android:name="android.permission.CONTROL_VPN"\n'
        '  E: application (line=8)\n'
        '    E: activity (line=12)\n'
        '      A: android:name="com.android.vpndialogs.ConfirmDialog"\n',
      );
      expect(report, contains('AAPT2 successfully parsed'));
      expect(report, contains('Manifest package: com.android.vpndialogs'));
      expect(report, contains('CONTROL_VPN permission declared: yes'));
      expect(report, contains('ConfirmDialog activity reference present: yes'));
    });

    test('does not claim manifest contents when parsing is inconclusive', () {
      expect(
        selectAndroidVpnConsentApkManifest('Error: could not open AndroidManifest.xml'),
        contains('manifest is inconclusive'),
      );
    });
  });

  group('Installed Android base APK manifest inspection', () {
    test('reports a service with both required VPN declarations', () {
      final report = selectAndroidAppApkManifestServiceEntries(
        'N: android=http://schemas.android.com/apk/res/android\n'
        '  E: manifest (line=1)\n'
        '    E: application (line=8)\n'
        '      E: service (line=12)\n'
        '        A: android:name(0x01010003)="org.example.client.TunnelService"\n'
        '        A: android:permission(0x01010006)="android.permission.BIND_VPN_SERVICE"\n'
        '        E: intent-filter (line=20)\n'
        '          E: action (line=21)\n'
        '            A: android:name(0x01010003)="android.net.VpnService"\n'
        '      E: activity (line=30)\n',
      );
      expect(report, contains('Declared Android service elements: 1'));
      expect(report, contains('android.net.VpnService action: yes'));
      expect(report, contains('BIND_VPN_SERVICE: yes'));
      expect(report, contains('both required VPN declarations: yes'));
    });
    test('does not combine declarations from different service elements', () {
      final report = selectAndroidAppApkManifestServiceEntries(
        'E: manifest (line=1)\n'
        '  E: application (line=5)\n'
        '    E: service (line=10)\n'
        '      A: android:name(0x01010003)="org.example.ActionOnlyService"\n'
        '      E: intent-filter (line=11)\n'
        '        E: action (line=12)\n'
        '          A: android:name(0x01010003)="android.net.VpnService"\n'
        '    E: service (line=20)\n'
        '      A: android:name(0x01010003)="org.example.PermissionOnlyService"\n'
        '      A: android:permission(0x01010006)="android.permission.BIND_VPN_SERVICE"\n',
      );
      expect(report, contains('android.net.VpnService action: yes'));
      expect(report, contains('BIND_VPN_SERVICE: yes'));
      expect(report, contains('both required VPN declarations: no'));
    });
    test('distinguishes parsed manifest with no services from failed parsing', () {
      final noServices = selectAndroidAppApkManifestServiceEntries(
        'E: manifest (line=1)\n'
        '  E: application (line=5)\n'
        '    E: activity (line=6)\n',
      );
      final unknown = selectAndroidAppApkManifestServiceEntries(
        'Error: could not open AndroidManifest.xml\n',
      );
      expect(noServices, contains('Declared Android service elements: 0'));
      expect(noServices, contains('No <service> element is declared'));
      expect(unknown, contains('service declarations are inconclusive'));
    });
  });

  group('Android app diagnostic assessment and report', () {
    test('reports provider declarations without vendor-specific assumptions', () {
      final assessment = buildAndroidAppDiagnosticAssessment([
        const AndroidAppDiagnosticCommandResult(
          label: 'Installed app base APK manifest service declarations (AAPT2)',
          exitCode: 0,
          stdout: 'AAPT2 successfully parsed the installed base APK AndroidManifest.xml.\n'
              'Declared Android service elements: 1.\n'
              'A single service contains both required VPN declarations: yes.\n',
        ),
      ]);
      expect(assessment, contains('android.net.VpnService'));
    });
    test('does not speculate when manifest inspection failed', () {
      final assessment = buildAndroidAppDiagnosticAssessment([
        const AndroidAppDiagnosticCommandResult(
          label: 'Installed app base APK manifest service declarations (AAPT2)',
          exitCode: 1,
          stderr: 'AAPT2 failed',
        ),
      ]);
      expect(assessment, contains('could not be inspected conclusively'));
      expect(assessment, isNot(contains('No single service')));
    });
    test('reports when base manifest and device-wide discovery both lack the target VPN service', () {
      final assessment = buildAndroidAppDiagnosticAssessment(
        [
          const AndroidAppDiagnosticCommandResult(
          label: 'Installed app base APK manifest service declarations (AAPT2)',
          exitCode: 0,
          stdout: 'AAPT2 successfully parsed the installed base APK AndroidManifest.xml.\n'
              'Declared Android service elements: 4.\n'
              'A single service contains both required VPN declarations: no.\n',
        ),
          const AndroidAppDiagnosticCommandResult(
            label: 'Device-wide Android VPN service query (supported Package Manager syntax)',
            exitCode: 0,
            stdout: 'com.security.xvpn.z35kb/.vpn.XvpnService\n',
          ),
        ],
        packageName: 'network.mysterium.provider',
      );
      expect(assessment, contains('did not list a VPN service component for network.mysterium.provider'));
      expect(assessment, contains('does not currently discover this installed package as a standard VPN provider'));
    });

    test('distinguishes normal package UIDs from an AppOps consent-path failure', () {
      final assessment = buildAndroidVpnConsentHealthAssessment(
        const [
          AndroidAppDiagnosticCommandResult(
            label: 'Installed app package UID (read-only)',
            exitCode: 0,
            stdout: 'package:com.example.vpn uid:10071',
          ),
          AndroidAppDiagnosticCommandResult(
            label: 'Android VPN consent package UID (read-only)',
            exitCode: 0,
            stdout: 'package:com.android.vpndialogs uid:10026',
          ),
          AndroidAppDiagnosticCommandResult(
            label: 'Android VPN consent CONTROL_VPN permission (read-only)',
            exitCode: 0,
            stdout: 'granted',
          ),
          AndroidAppDiagnosticCommandResult(
            label: 'Provider ACTIVATE_VPN AppOp state (read-only)',
            exitCode: 0,
            stdout: 'ACTIVATE_VPN: ignore',
          ),
          AndroidAppDiagnosticCommandResult(
            label: 'Android user VPN configuration restrictions (read-only)',
            exitCode: 0,
            stdout: 'No restrictions present',
          ),
          AndroidAppDiagnosticCommandResult(
            label: 'Recent package, VPN consent and AppOps logs (filtered)',
            exitCode: 0,
            stdout: 'E/AppOps: SecurityException: package "com.example.vpn" does not belong to caller UID 10026.',
          ),
          AndroidAppDiagnosticCommandResult(
            label: 'Android VPN manager state (read-only)',
            exitCode: 0,
            stdout: 'VPNs:\\n  0: null',
          ),
        ],
        packageName: 'com.example.vpn',
      );

      expect(assessment, contains('Provider package UID: 10071'));
      expect(assessment, contains('Android VPN consent package UID: 10026'));
      expect(assessment, contains('different UIDs. That is normal'));
      expect(assessment, contains('CONTROL_VPN grant: granted'));
      expect(assessment, contains('ACTIVATE_VPN is currently ignored'));
      expect(assessment, contains('AppOps identity failure'));
      expect(assessment, contains('OVERALL VPN CONSENT STATUS: BLOCKED'));
      expect(assessment, contains('logged caller UID matches com.android.vpndialogs'));
      expect(assessment, contains('does not yet identify which framework'));
      expect(assessment, contains('does not approve consent'));
    });

    test('does not attribute another provider AppOps error to this package', () {
      final assessment = buildAndroidVpnConsentHealthAssessment(
        const [
          AndroidAppDiagnosticCommandResult(
            label: 'Installed app package UID (read-only)',
            exitCode: 0,
            stdout: 'package:com.example.vpn uid:10071',
          ),
          AndroidAppDiagnosticCommandResult(
            label: 'Android VPN consent package UID (read-only)',
            exitCode: 0,
            stdout: 'package:com.android.vpndialogs uid:10026',
          ),
          AndroidAppDiagnosticCommandResult(
            label: 'Recent package, VPN consent and AppOps logs (filtered)',
            exitCode: 0,
            stdout: 'Bad call made by uid 10026. Package "com.other.vpn" does not belong to uid 10026.',
          ),
        ],
        packageName: 'com.example.vpn',
      );

      expect(assessment, contains('no matching package/UID exception'));
      expect(assessment, isNot(contains('AppOps identity failure: the recent log excerpt')));
      expect(assessment, isNot(contains('OVERALL VPN CONSENT STATUS: BLOCKED')));
    });

    test('flags no_config_vpn without claiming to know its source', () {
      final assessment = buildAndroidVpnConsentHealthAssessment(
        const [
          AndroidAppDiagnosticCommandResult(
            label: 'Android VPN consent package UID (read-only)',
            exitCode: 0,
            stdout: 'package:com.android.vpndialogs uid:10026',
          ),
          AndroidAppDiagnosticCommandResult(
            label: 'Android user VPN configuration restrictions (read-only)',
            exitCode: 0,
            stdout: 'Base restrictions:\\n  no_config_vpn',
          ),
          AndroidAppDiagnosticCommandResult(
            label: 'Android VPN consent CONTROL_VPN permission (read-only)',
            exitCode: 0,
            stdout: 'denied',
          ),
        ],
        packageName: 'com.example.vpn',
      );

      expect(assessment, contains('no_config_vpn'));
      expect(assessment, contains('its source still needs attribution'));
      expect(assessment, contains('CONTROL_VPN grant: DENIED'));
      expect(assessment, contains('OVERALL VPN CONSENT STATUS: BLOCKED'));
      expect(assessment, contains('ConfirmDialog checks DISALLOW_CONFIG_VPN and exits'));
      expect(assessment, contains('does not identify who or what set the restriction'));
    });

    test('returns no consent assessment when no VPN infrastructure checks ran', () {
      expect(
        buildAndroidVpnConsentHealthAssessment(
          const [],
          packageName: 'org.example.ordinary',
        ),
        isEmpty,
      );
    });

    test('includes a VPN consent assessment when its evidence is available', () {
      final report = buildAndroidAppDiagnosticReport(
        capturedAt: DateTime.utc(2026, 12, 20),
        packageName: 'com.example.vpn',
        commands: const [
          AndroidAppDiagnosticCommandResult(
            label: 'Android VPN consent package UID (read-only)',
            exitCode: 0,
            stdout: 'package:com.android.vpndialogs uid:10026',
          ),
          AndroidAppDiagnosticCommandResult(
            label: 'Android user VPN configuration restrictions (read-only)',
            exitCode: 0,
            stdout: 'no_config_vpn',
          ),
        ],
      );

      expect(report, contains('VPN consent health check (read-only)'));
      expect(report, contains('no_config_vpn'));
    });
    test('includes target package and states that logs were not cleared', () {
      final report = buildAndroidAppDiagnosticReport(
        capturedAt: DateTime.utc(2026, 12, 19, 10),
        packageName: 'org.example.client',
        commands: const [
          AndroidAppDiagnosticCommandResult(
            label: 'Installed app APK paths',
            exitCode: 0,
            stdout: 'package:/data/app/org.example.client/base.apk',
          ),
          AndroidAppDiagnosticCommandResult(
            label: 'VPN service query',
            exitCode: 127,
            stderr: 'cmd: unknown command query-services',
          ),
        ],
      );
      expect(report, contains('Target package: org.example.client'));
      expect(report, contains('existing Android logs were not cleared'));
      expect(report, contains('Installed app APK paths'));
      expect(report, contains('Exit code: 127'));
      expect(report, contains('unknown command query-services'));
    });
    test('caps oversized reports', () {
      final report = buildAndroidAppDiagnosticReport(
        capturedAt: DateTime.utc(2026, 12, 19),
        packageName: 'org.example.client',
        commands: List.generate(
          50,
          (index) => AndroidAppDiagnosticCommandResult(
            label: 'Command result $index',
            exitCode: 0,
            stdout: List.filled(600, 'A').join(),
          ),
        ),
      );
      expect(report.length, lessThanOrEqualTo(28020));
      expect(report, contains('Report truncated'));
    });
  });
}
