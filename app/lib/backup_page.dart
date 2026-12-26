import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui/tokens.dart';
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
  String? key, error, done;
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
    Uint8List? bytes;
    try {
      bytes = await files.invokeMethod<Uint8List>('pendingBackup');
    } on MissingPluginException {
      bytes = null;
    }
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
      done = null;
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

  Future<void> create() => run(() async {
    final value = base64UrlEncode(randomBytes(32));
    await widget.vault.set('backupKey', value);
    if (mounted) setState(() => key = value);
  });

  Future<void> save() => run(() async {
    if (confirm.text.trim() != key!.substring(key!.length - 6)) {
      setState(() => error = 'Enter the last 6 characters to confirm you saved the key.');
      return;
    }
    final bytes = await BackupCodec.encode(await widget.vault.snapshot(), key!);
    // The system picker returns false when it is closed without saving.
    final saved = await files.invokeMethod<bool>('saveFile', {
      'bytes': bytes,
      'name': 'avela-backup.avela',
      'mime': 'application/octet-stream',
    });
    if (!mounted) return;
    setState(() {
      if (saved == false) {
        error = 'No file was saved. Choose a place in the file picker to finish.';
      } else {
        done = 'Backup saved. Keep the recovery key somewhere else.';
      }
    });
  });

  Future<void> restore() => run(() async {
                      if (widget.recovery &&
                          (!newPinPattern.hasMatch(pin.text) ||
                              pin.text != pinAgain.text)) {
                        setState(
                          () => error =
                              'Enter the same 4-digit PIN twice.',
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
                          () => done = 'Restored. Your records are ready.',
                        );
                        if (widget.recovery && context.mounted) {
                          Navigator.pop(context);
                          widget.onRecovered?.call();
                        }
                      }
                    });

  @override
  Widget build(BuildContext context) {
    final soft = context.type.bodyMedium?.copyWith(color: context.tone.inkSoft);
    const gap = SizedBox(height: Space.md);
    return PageFrame(
      title: widget.recovery ? 'Recover your private space' : 'Encrypted backup & restore',
      intro: widget.recovery ? 'Bring your records back from a backup file and set a new PIN.' : 'One file with everything you have logged, encrypted on this phone.',
      children: [
        const Notice(
          'You need BOTH the backup file and its recovery key. Without them, data lost with your phone or an uninstall cannot be recovered. Keep the key separately from the backup.',
        ),
        const SizedBox(height: Space.lg),
        if (busy) const Padding(padding: EdgeInsets.only(bottom: Space.lg), child: LinearProgressIndicator()),
        if (error != null) Padding(padding: const EdgeInsets.only(bottom: Space.lg), child: Notice(error!, kind: NoticeKind.problem)),
        if (done != null) Padding(padding: const EdgeInsets.only(bottom: Space.lg), child: Notice(done!, kind: NoticeKind.success)),
        if (!widget.recovery)
          PageSection(
            title: 'Back up',
            children: key == null
                ? [
                    Text('First create a recovery key. It is the only thing that can open your backup files.', style: soft),
                    gap,
                    FilledButton(onPressed: busy ? null : create, child: const Text('Create recovery key')),
                  ]
                : [
                    Text('1. Save this recovery key somewhere safe', style: context.type.titleMedium),
                    const SizedBox(height: Space.sm),
                    Container(
                      padding: const EdgeInsets.all(Space.md + 2),
                      decoration: BoxDecoration(color: context.tone.raised, borderRadius: BorderRadius.circular(Radii.md)),
                      child: SelectableText(key!, style: context.type.bodyMedium?.copyWith(fontFamily: 'monospace', height: 1.6)),
                    ),
                    const SizedBox(height: Space.lg),
                    Text('2. Type its last 6 characters', style: context.type.titleMedium),
                    const SizedBox(height: Space.sm),
                    TextField(
                      controller: confirm,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(labelText: 'Last 6 characters of your saved key'),
                    ),
                    const SizedBox(height: Space.lg),
                    Text('3. Save the file', style: context.type.titleMedium),
                    const SizedBox(height: Space.sm),
                    FilledButton(onPressed: busy ? null : save, child: const Text('Save encrypted backup')),
                  ],
          ),
        PageSection(
          title: 'Restore',
          intro: 'To restore, choose an encrypted backup. The system picker will lock SheCare. Unlock and return here to continue.',
          children: [
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => run(() async {
                      await files.invokeMethod('pickBackup');
                      if (mounted) await load();
                    }),
              child: Text(pending == null ? 'Choose backup file' : 'Choose a different file'),
            ),
            if (pending != null) ...[
              gap,
              const Notice('File chosen. Enter its recovery key to check it.'),
              gap,
              TextField(
                controller: recoveryKey,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Recovery key'),
              ),
              gap,
              if (decoded == null)
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          final payload = await BackupCodec.decode(pending!, recoveryKey.text);
                          if (mounted) setState(() => decoded = payload);
                        }),
                  child: const Text('Check backup'),
                )
              else ...[
                Notice(
                  'This backup has ${(decoded!['logs'] as List).length} daily records. Restoring replaces all current records; it does not merge. Adult features, biometrics and reminders return to off.',
                ),
                if (widget.recovery) ...[
                  gap,
                  TextField(
                    controller: pin,
                    obscureText: true,
                    maxLength: 4,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'New app PIN, 4 digits'),
                  ),
                  TextField(
                    controller: pinAgain,
                    obscureText: true,
                    maxLength: 4,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Confirm new PIN'),
                  ),
                ],
                gap,
                FilledButton(onPressed: busy ? null : restore, child: const Text('Restore this backup')),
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
                child: const Text('Discard this file'),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
