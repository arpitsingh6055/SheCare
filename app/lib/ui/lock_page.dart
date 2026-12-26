// Lock screen: the gradient canvas, a 3D lock on a soft disc and a tactile
// number pad of white round keys. When
// the PIN's length is known the app opens as soon as the last digit is typed.
// After repeated wrong PINs a live countdown replaces guesswork.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'art.dart';
import 'pin_pad.dart';
import 'tokens.dart';

class LockPage extends StatefulWidget {
  final VoidCallback? onRecover;
  final bool busy, biometric;
  final String? error;

  /// Digits in the PIN. Null for a PIN set before the length was recorded:
  /// then an Enter key is shown instead of opening automatically.
  final int? pinLength;

  /// End of the wrong-PIN delay, if one is running.
  final DateTime? lockedUntil;
  final Future<void> Function(String, {bool biometric}) onUnlock;
  const LockPage({
    super.key,
    this.onRecover,
    required this.busy,
    required this.biometric,
    required this.error,
    required this.onUnlock,
    this.pinLength,
    this.lockedUntil,
  });
  @override
  State<LockPage> createState() => _LockPageState();
}

class _LockPageState extends State<LockPage> {
  String digits = '';
  int shakes = 0;
  final focus = FocusNode();
  Timer? ticker;

  int get waitSeconds {
    final u = widget.lockedUntil;
    if (u == null) return 0;
    final s = (u.difference(DateTime.now()).inMilliseconds / 1000).ceil();
    return s < 0 ? 0 : s;
  }

  @override
  void initState() {
    super.initState();
    _tick();
  }

  int lockTotal = 1;

  void _tick() {
    ticker?.cancel();
    lockTotal = waitSeconds < 1 ? 1 : waitSeconds;
    if (waitSeconds > 0) {
      ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {});
        if (waitSeconds == 0) ticker?.cancel();
      });
    }
  }

  @override
  void dispose() {
    ticker?.cancel();
    focus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(LockPage old) {
    super.didUpdateWidget(old);
    if (old.lockedUntil != widget.lockedUntil) _tick();
    // A wrong PIN: clear the dots and shake them, ready for the next try.
    if (old.busy && !widget.busy && widget.error != null) {
      setState(() {
        digits = '';
        shakes++;
      });
      HapticFeedback.heavyImpact();
    }
  }

  bool get locked => waitSeconds > 0;

  void add(String d) {
    if (widget.busy || locked || digits.length >= (widget.pinLength ?? maxPin)) return;
    setState(() => digits += d);
    if (widget.pinLength != null && digits.length == widget.pinLength) submit();
  }

  void backspace() {
    if (widget.busy || digits.isEmpty) return;
    setState(() => digits = digits.substring(0, digits.length - 1));
  }

  void submit() {
    if (widget.busy || locked || digits.length < minPin) return;
    widget.onUnlock(digits, biometric: false);
  }

  String mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final known = widget.pinLength;
    final wait = waitSeconds;
    final err = Theme.of(context).colorScheme.error;
    final status = wait > 0
        ? 'Too many tries. Try again in ${mmss(wait)}'
        : widget.busy
        ? 'Opening…'
        : widget.error ?? (known == null ? 'Enter your PIN' : 'Enter your $known-digit PIN');
    final isError = wait > 0 || (widget.error != null && !widget.busy);
    final t = context.tone;
    return Theme(
      data: Theme.of(context),
      child: Scaffold(
        body: Focus(
          focusNode: focus,
          autofocus: true,
          onKeyEvent: (_, e) => pinKeys(e, onDigit: add, onBackspace: backspace, onEnter: submit),
          child: Atmosphere(
            mood: Mood.bloom,
            child: SafeArea(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 380),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.lg),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Stack(
                                alignment: Alignment.center,
                                children: [
                                  EmojiDisc(Emoji.locked, size: box.maxHeight < 700 ? 88 : 120),
                                  if (wait > 0)
                                    SizedBox.square(
                                      dimension: box.maxHeight < 700 ? 88 : 120,
                                      child: CircularProgressIndicator(
                                        value: (wait / lockTotal).clamp(0.0, 1.0),
                                        strokeWidth: 3,
                                        color: t.period,
                                        backgroundColor: t.line,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: Space.md),
                              Semantics(
                                header: true,
                                child: Text(
                                  'Welcome back',
                                  style: context.type.headlineLarge,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              const SizedBox(height: Space.xs),
                              Text(
                                'SheCare is locked',
                                style: context.type.bodyMedium?.copyWith(color: t.inkSoft),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: Space.xl),
                              Shake(
                                trigger: shakes,
                                child: PinDots(filled: digits.length, total: known, busy: widget.busy, error: isError && digits.isEmpty),
                              ),
                              const SizedBox(height: Space.md),
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  status,
                                  textAlign: TextAlign.center,
                                  style: context.type.bodyMedium?.copyWith(color: isError ? err : t.inkSoft),
                                ),
                              ),
                              const SizedBox(height: Space.lg),
                              PinKeypad(
                                enabled: !widget.busy && wait == 0,
                                onDigit: add,
                                onBackspace: backspace,
                                canDelete: digits.isNotEmpty,
                                corner: known == null
                                    ? PinKey(
                                        label: 'Enter',
                                        onTap: digits.length >= minPin && wait == 0 ? submit : null,
                                        child: const Icon(Icons.keyboard_return),
                                      )
                                    : widget.biometric
                                    ? PinKey(
                                        label: 'Use fingerprint or face',
                                        flat: true,
                                        onTap: widget.busy ? null : () => widget.onUnlock('', biometric: true),
                                        child: const Icon(Icons.fingerprint, size: 32),
                                      )
                                    : null,
                              ),
                              if (known == null && widget.biometric)
                                TextButton.icon(
                                  style: TextButton.styleFrom(foregroundColor: t.ink),
                                  onPressed: widget.busy ? null : () => widget.onUnlock('', biometric: true),
                                  icon: const Icon(Icons.fingerprint),
                                  label: const Text('Use fingerprint or face'),
                                ),
                              const SizedBox(height: Space.sm),
                              TextButton(
                                style: TextButton.styleFrom(foregroundColor: t.inkSoft),
                                onPressed: widget.onRecover,
                                child: const Text('Forgot PIN? Restore from a backup', textAlign: TextAlign.center),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
