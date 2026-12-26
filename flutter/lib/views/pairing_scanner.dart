import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../l10n/l10n.dart';
import '../utils/pairing_payload.dart';

bool pairingScannerSupported() {
  return kIsWeb ||
      switch (defaultTargetPlatform) {
        TargetPlatform.android ||
        TargetPlatform.iOS ||
        TargetPlatform.macOS => true,
        _ => false,
      };
}

Future<String?> showPairingScanner(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (context) => const _PairingScannerDialog(),
  );
}

class _PairingScannerDialog extends StatefulWidget {
  const _PairingScannerDialog();

  @override
  State<_PairingScannerDialog> createState() => _PairingScannerDialogState();
}

class _PairingScannerDialogState extends State<_PairingScannerDialog> {
  var _handled = false;
  String? _error;

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim() ?? '';
      if (raw.isEmpty) continue;
      if (parseMachinePairingScan(raw) == null) {
        if (mounted) {
          setState(() => _error = l10n(context).invalidPairingQrCode);
        }
        return;
      }
      _handled = true;
      Navigator.of(context).pop(raw);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(l.scanPairingQrCode),
      content: SizedBox(
        width: 360,
        height: 430,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: MobileScanner(
                  onDetect: _onDetect,
                  errorBuilder: (context, error) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        l.pairingCameraUnavailable,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  placeholderBuilder: (context) => const Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.cancel),
        ),
      ],
    );
  }
}
