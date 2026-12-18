import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';

/// Shows the same local diagnostic report UI wherever an Android package is
/// listed in PacMan.
Future<void> showAndroidAppDiagnosticDialog({
  required BuildContext context,
  required String title,
  required String copyLabel,
  required String closeLabel,
  required String report,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => ContentDialog(
      title: Text(title),
      content: SizedBox(
        width: 660,
        height: 430,
        child: Scrollbar(
          child: SingleChildScrollView(child: SelectableText(report)),
        ),
      ),
      actions: [
        Button(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: report));
          },
          child: Text(copyLabel),
        ),
        Button(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(closeLabel),
        ),
      ],
    ),
  );
}
