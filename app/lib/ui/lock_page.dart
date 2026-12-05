// Lock screen: a phone-style number pad. When the PIN's length is known the
// app opens as soon as the last digit is typed, with no Unlock button to find.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

class LockPage extends StatefulWidget {
  final VoidCallback? onRecover;
  final bool busy, biometric;
  final String? error;

  /// Digits in the PIN. Null for a PIN set before the length was recorded:
  /// then an Enter key is shown instead of opening automatically.
  final int? pinLength;
  final Future<void> Function(String, {bool biometric}) onUnlock;
  const LockPage({
    super.key,
    this.onRecover,
    required this.busy,
    required this.biometric,
    required this.error,
    required this.onUnlock,
    this.pinLength,
  });
  @override
  State<LockPage> createState() => _LockPageState();
}

class _LockPageState extends State<LockPage> with SingleTickerProviderStateMixin {
  static const maxDigits = 12;
  String digits = '';
  final focus = FocusNode();
  late final shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));

  @override
  void dispose() {
    focus.dispose();
    shake.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(LockPage old) {
    super.didUpdateWidget(old);
    // A wrong PIN: clear the dots and shake them, ready for the next try.
    if (old.busy && !widget.busy && widget.error != null) {
      setState(() => digits = '');
      shake.forward(from: 0);
      HapticFeedback.heavyImpact();
    }
  }

  void add(String d) {
    if (widget.busy || digits.length >= (widget.pinLength ?? maxDigits)) return;
    HapticFeedback.selectionClick();
    setState(() => digits += d);
    if (widget.pinLength != null && digits.length == widget.pinLength) submit();
  }

  void backspace() {
    if (widget.busy || digits.isEmpty) return;
    setState(() => digits = digits.substring(0, digits.length - 1));
  }

  void submit() {
    if (widget.busy || digits.length < 4) return;
    widget.onUnlock(digits, biometric: false);
  }

  KeyEventResult onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final ch = e.character;
    if (ch != null && RegExp(r'^\d$').hasMatch(ch)) {
      add(ch);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      backspace();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      submit();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final known = widget.pinLength;
    final status = widget.busy
        ? 'Opening…'
        : widget.error ?? (known == null ? 'Enter your PIN' : 'Enter your $known-digit PIN');
    return Scaffold(
      body: Focus(
        focusNode: focus,
        autofocus: true,
        onKeyEvent: onKey,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.lg),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock_outline, size: 28, color: t.period),
                          const SizedBox(height: Space.md),
                          Text('SheCare is locked', style: context.type.headlineMedium, textAlign: TextAlign.center),
                          const SizedBox(height: Space.xl),
                          AnimatedBuilder(
                            animation: shake,
                            builder: (context, child) => Transform.translate(
                              offset: Offset(math.sin(shake.value * math.pi * 6) * 10 * (1 - shake.value), 0),
                              child: child,
                            ),
                            child: _Dots(filled: digits.length, total: known, busy: widget.busy),
                          ),
                          const SizedBox(height: Space.md),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              status,
                              textAlign: TextAlign.center,
                              style: context.type.bodyMedium?.copyWith(
                                color: widget.error != null && !widget.busy ? Theme.of(context).colorScheme.error : t.inkSoft,
                              ),
                            ),
                          ),
                          const SizedBox(height: Space.xl),
                          _Pad(
                            enabled: !widget.busy,
                            onDigit: add,
                            onBackspace: backspace,
                            canDelete: digits.isNotEmpty,
                            corner: known == null
                                ? _Key(
                                    label: 'Enter',
                                    onTap: digits.length >= 4 ? submit : null,
                                    child: const Icon(Icons.keyboard_return),
                                  )
                                : widget.biometric
                                ? _Key(
                                    label: 'Use fingerprint or face',
                                    onTap: widget.busy ? null : () => widget.onUnlock('', biometric: true),
                                    child: const Icon(Icons.fingerprint, size: 30),
                                  )
                                : null,
                          ),
                          if (known == null && widget.biometric)
                            TextButton.icon(
                              onPressed: widget.busy ? null : () => widget.onUnlock('', biometric: true),
                              icon: const Icon(Icons.fingerprint),
                              label: const Text('Use fingerprint or face'),
                            ),
                          const SizedBox(height: Space.md),
                          TextButton(onPressed: widget.onRecover, child: const Text('Forgot PIN? Restore from a backup')),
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
    );
  }
}

class _Dots extends StatelessWidget {
  final int filled;
  final int? total;
  final bool busy;
  const _Dots({required this.filled, required this.total, required this.busy});
  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    // Unknown length: show what has been typed, with at least four places.
    final count = total ?? math.max(4, filled);
    return Semantics(
      label: total == null ? '$filled digits entered' : '$filled of $total digits entered',
      excludeSemantics: true,
      child: SizedBox(
        height: 20,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                margin: const EdgeInsets.symmetric(horizontal: 8),
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < filled ? (busy ? t.inkSoft : t.ink) : null,
                  border: Border.all(color: i < filled ? (busy ? t.inkSoft : t.ink) : t.inkSoft, width: 1.5),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Pad extends StatelessWidget {
  final bool enabled, canDelete;
  final void Function(String) onDigit;
  final VoidCallback onBackspace;
  final Widget? corner;
  const _Pad({required this.enabled, required this.onDigit, required this.onBackspace, required this.canDelete, this.corner});

  @override
  Widget build(BuildContext context) {
    Widget digit(String d) => _Key(label: d, onTap: enabled ? () => onDigit(d) : null, child: Text(d, style: context.type.headlineMedium));
    Widget row(List<Widget> keys) => Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [for (final k in keys) Expanded(child: Center(child: k))],
    );
    return Column(
      children: [
        row([digit('1'), digit('2'), digit('3')]),
        row([digit('4'), digit('5'), digit('6')]),
        row([digit('7'), digit('8'), digit('9')]),
        row([
          corner ?? const SizedBox(width: 76, height: 76),
          digit('0'),
          _Key(
            label: 'Delete',
            onTap: enabled && canDelete ? onBackspace : null,
            child: const Icon(Icons.backspace_outlined),
          ),
        ]),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Widget child;
  const _Key({required this.label, required this.onTap, required this.child});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(6),
    child: Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 76,
            height: 76,
            child: Center(
              child: IconTheme.merge(
                data: IconThemeData(color: onTap == null ? context.tone.inkSoft.withValues(alpha: .5) : context.tone.ink),
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: onTap == null ? context.tone.inkSoft.withValues(alpha: .5) : context.tone.ink),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
