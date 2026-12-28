import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../platform/service_bridge.dart';

/// Bildirimlerin sağlığı: izinler, sıradaki uyanış ve Android'in uygulamayı en
/// son neden kapattığı. Hiçbir yere gönderilmez; kullanıcı isterse kopyalar.
class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  String _report = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final report = await ServiceBridge.diagnostics();
    if (mounted) setState(() => _report = report);
  }

  Future<void> _copy() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: _report));
    messenger.showSnackBar(SnackBar(content: Text(l10n.diagnosticsCopied)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.diagnosticsTitle),
        actions: [
          IconButton(
            tooltip: l10n.diagnosticsCopy,
            icon: const Icon(Icons.copy_outlined),
            onPressed: _report.isEmpty ? null : _copy,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SelectableText(
              _report,
              style:
                  Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}
