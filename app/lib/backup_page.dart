import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'vault.dart';
import 'backup.dart';
import 'reports.dart' show files;

class BackupPage extends StatefulWidget {
  final Vault vault;
  final bool recovery;
  final VoidCallback? onRecovered;
  const BackupPage({
    super.key,
    required this.vault,
    this.recovery = false,
    this.onRecovered,
  });
  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  String? key, error;
  Uint8List? pending;
  Map<String, dynamic>? decoded;
  bool busy = false;
  final confirm = TextEditingController(),
      recoveryKey = TextEditingController(),
      pin = TextEditingController(),
      pinAgain = TextEditingController();
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    confirm.dispose();
    recoveryKey.dispose();
    pin.dispose();
    pinAgain.dispose();
    decoded = null;
    super.dispose();
  }

  Future<void> load() async {
    final bytes = await files.invokeMethod<Uint8List>('pendingBackup');
    String? saved;
    if (!widget.recovery) {
      final s = await widget.vault.settings();
      saved = s['backupKey'] as String?;
    }
    if (mounted) {
      setState(() {
        pending = bytes;
        key = saved;
      });
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Could not complete this action. Check the recovery key and file. Existing records have not been replaced unless restoration was confirmed and completed.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.recovery
            ? 'Recover your private space'
            : 'Encrypted backup & restore',
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          'You need BOTH the backup file and its recovery key. Without them, data lost with your phone or an uninstall cannot be recovered. Keep the key separately from the backup.',
        ),
        const SizedBox(height: 18),
        if (!widget.recovery) ...[
          if (key == null)
            FilledButton(
              onPressed: busy
                  ? null
                  : () => run(() async {
                      final value = base64UrlEncode(randomBytes(32));
                      await widget.vault.set('backupKey', value);
                      if (mounted) setState(() => key = value);
                    }),
              child: const Text('Create recovery key'),
            ),
          if (key != null) ...[
            const Text('Save this recovery key somewhere safe:'),
            SelectableText(
              key!,
              style: const TextStyle(fontFamily: 'monospace'),
            ),
            TextField(
              controller: confirm,
              decoration: const InputDecoration(
                labelText: 'Confirm the last 6 characters of your saved key',
              ),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () => run(() async {
                      if (confirm.text.trim() !=
                          key!.substring(key!.length - 6)) {
                        setState(
                          () => error = 'Enter the last 6 characters to confirm you saved the key.',
                        );
                        return;
                      }
                      final bytes = await BackupCodec.encode(
                        await widget.vault.snapshot(),
                        key!,
                      );
                      await files.invokeMethod('saveFile', {
                        'bytes': bytes,
                        'name': 'avela-backup.avela',
                        'mime': 'application/octet-stream',
                      });
                    }),
              child: const Text('Save encrypted backup'),
            ),
          ],
          const Divider(),
        ],
        const Text(
          'To restore, choose an encrypted backup. The system picker will lock Avela. Unlock and return here to continue.',
        ),
        OutlinedButton(
          onPressed: busy
              ? null
              : () => run(() async {
                  await files.invokeMethod('pickBackup');
                  if (mounted) await load();
                }),
          child: const Text('Choose backup file'),
        ),
        if (pending != null) ...[
          const Text('An encrypted file is ready for validation.'),
          TextField(
            controller: recoveryKey,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Recovery key'),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () => run(() async {
                    final payload = await BackupCodec.decode(
                      pending!,
                      recoveryKey.text,
                    );
                    if (mounted) setState(() => decoded = payload);
                  }),
            child: const Text('Validate backup'),
          ),
          if (decoded != null) ...[
            Text(
              'Validated: ${(decoded!['logs'] as List).length} daily records. Restoring replaces all current records; it does not merge. Adult features, biometrics and reminders return to off.',
            ),
            if (widget.recovery) ...[
              TextField(
                controller: pin,
                obscureText: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'New app PIN · 6–12 digits',
                ),
              ),
              TextField(
                controller: pinAgain,
                obscureText: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Confirm new PIN'),
              ),
            ],
            FilledButton(
              onPressed: busy
                  ? null
                  : () => run(() async {
                      if (widget.recovery &&
                          (!RegExp(r'^\d{6,12}$').hasMatch(pin.text) ||
                              pin.text != pinAgain.text)) {
                        setState(
                          () => error =
                              'Enter matching new PINs with 6–12 digits.',
                        );
                        return;
                      }
                      final yes = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: const Text('Replace current records?'),
                          content: const Text(
                            'The validated backup will replace this installation’s health records. Keep a backup of current data if you need it.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c, false),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: const Text('Replace records'),
                            ),
                          ],
                        ),
                      );
                      if (yes != true) return;
                      if (widget.recovery) {
                        await widget.vault.recover(decoded!, pin.text);
                      } else {
                        await widget.vault.restore(decoded!);
                      }
                      await files.invokeMethod('reminder', {'enabled': false});
                      await files.invokeMethod('secure', true);
                      await files.invokeMethod('clearPendingBackup');
                      decoded = null;
                      pending = null;
                      recoveryKey.clear();
                      pin.clear();
                      pinAgain.clear();
                      if (mounted) {
                        setState(
                          () => error =
                              'Restored successfully. Your records are ready.',
                        );
                        if (widget.recovery && context.mounted) {
                          Navigator.pop(context);
                          widget.onRecovered?.call();
                        }
                      }
                    }),
              child: const Text('Restore validated backup'),
            ),
          ],
          TextButton(
            onPressed: busy
                ? null
                : () => run(() async {
                    await files.invokeMethod('clearPendingBackup');
                    if (mounted) {
                      setState(() {
                        pending = null;
                        decoded = null;
                      });
                    }
                  }),
            child: const Text('Discard selected backup'),
          ),
        ],
        if (busy) const LinearProgressIndicator(),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(error!),
          ),
      ],
    ),
  );
}
