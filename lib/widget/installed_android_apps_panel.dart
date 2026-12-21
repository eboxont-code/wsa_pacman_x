import 'package:fluent_ui/fluent_ui.dart';
import 'package:mdi/mdi.dart';
import 'package:wsa_pacman/global_state.dart';
import 'package:wsa_pacman/utils/wsa_utils.dart';
import 'package:wsa_pacman/widget/android_app_diagnostic_dialog.dart';
import 'fluent_card.dart';

/// Lists user-installed Android apps so diagnostics are not limited to VPN
/// providers discovered through the android.net.VpnService action.
class InstalledAndroidAppsPanel extends StatefulWidget {
  const InstalledAndroidAppsPanel({
    Key? key,
    required this.isConnected,
    required this.ipAddress,
    required this.port,
  }) : super(key: key);

  final bool isConnected;
  final String ipAddress;
  final int port;

  @override
  State<InstalledAndroidAppsPanel> createState() =>
      _InstalledAndroidAppsPanelState();
}

class _InstalledAndroidAppsPanelState extends State<InstalledAndroidAppsPanel> {
  bool _isLoading = false;
  bool _hasLoaded = false;
  String? _diagnosingPackage;
  String? _error;
  String _filter = '';
  List<String> _packages = const [];

  Future<void> _loadApps() async {
    if (!widget.isConnected || _isLoading) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final packages = await WSAUtils.listInstalledAndroidApps(
        ipAddress: widget.ipAddress,
        port: widget.port,
      );
      if (!mounted) return;
      setState(() {
        _packages = packages;
        _hasLoaded = true;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = AppLocalizations.of(context)!.wsa_installed_apps_failed;
        _hasLoaded = true;
        _isLoading = false;
      });
    }
  }

  Future<void> _diagnoseApp(String packageName) async {
    if (!widget.isConnected || _diagnosingPackage != null) return;
    setState(() {
      _diagnosingPackage = packageName;
      _error = null;
    });
    try {
      final report = await WSAUtils.captureAndroidAppDiagnostic(
        ipAddress: widget.ipAddress,
        port: widget.port,
        packageName: packageName,
      );
      if (!mounted) return;
      final lang = AppLocalizations.of(context)!;
      await showAndroidAppDiagnosticDialog(
        context: context,
        title: lang.wsa_android_app_diagnostic_title(packageName),
        copyLabel: lang.wsa_android_app_diagnostic_copy,
        closeLabel: lang.wsa_android_app_diagnostic_close,
        report: report,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = AppLocalizations.of(context)!.wsa_android_app_diagnostic_failed;
      });
    } finally {
      if (mounted) setState(() => _diagnosingPackage = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = AppLocalizations.of(context)!;
    final theme = FluentTheme.of(context);
    final query = _filter.trim().toLowerCase();
    final visiblePackages = _packages
        .where((packageName) => packageName.toLowerCase().contains(query))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(lang.wsa_installed_apps_header, style: theme.typography.bodyLarge),
        const SizedBox(height: 6),
        Text(lang.wsa_installed_apps_description),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: Button(
            onPressed: widget.isConnected && !_isLoading ? _loadApps : null,
            child: Text(
              _isLoading
                  ? lang.wsa_installed_apps_loading
                  : _hasLoaded
                      ? lang.wsa_installed_apps_refresh
                      : lang.wsa_installed_apps_load,
            ),
          ),
        ),
        if (!widget.isConnected) ...[
          const SizedBox(height: 10),
          Text(lang.wsa_android_connect_first),
        ],
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: theme.accentColor)),
        ],
        if (_hasLoaded && _packages.isEmpty && _error == null) ...[
          const SizedBox(height: 10),
          Text(lang.wsa_installed_apps_empty),
        ],
        if (_packages.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(lang.wsa_android_app_diagnostic_hint),
          const SizedBox(height: 8),
          TextBox(
            placeholder: lang.wsa_installed_apps_filter,
            onChanged: (value) => setState(() => _filter = value),
          ),
          if (visiblePackages.isEmpty) ...[
            const SizedBox(height: 8),
            Text(lang.wsa_installed_apps_filter_empty),
          ],
          for (final packageName in visiblePackages) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: FluentCard(
                    leading: const Icon(Mdi.android, size: 20),
                    content: Text(packageName),
                  ),
                ),
                const SizedBox(width: 8),
                Button(
                  onPressed: widget.isConnected && _diagnosingPackage == null
                      ? () => _diagnoseApp(packageName)
                      : null,
                  child: Text(
                    _diagnosingPackage == packageName
                        ? lang.wsa_android_app_diagnostic_running
                        : lang.wsa_android_app_diagnose,
                  ),
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}
