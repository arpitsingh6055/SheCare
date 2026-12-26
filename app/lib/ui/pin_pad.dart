// Tactile PIN entry shared by the lock screen, onboarding and Settings:
// a dot track that grows with the PIN (4–12 digits), white round 72 dp keys
// that turn black while pressed, with a squash, ripple and haptics, a spring shake on error, and hardware
// keyboard support. Key derivation (Argon2id) runs in a background isolate in
// Vault, so the last digit never freezes a frame; the dots pulse meanwhile.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

/// New PINs are exactly [newPinLength] digits. PINs of 5–12 digits set by
/// earlier versions keep working on the lock screen (up to [maxPin]).
const newPinLength = 4, minPin = 4, maxPin = 12;

/// The dot track. [total] null means "length not known yet": it shows what
/// has been typed with at least [minPin] places.
class PinDots extends StatefulWidget {
  final int filled;
  final int? total;
  final bool busy, error, onDark;
  const PinDots({super.key, required this.filled, this.total, this.busy = false, this.error = false, this.onDark = false});
  @override
  State<PinDots> createState() => _PinDotsState();
}

class _PinDotsState extends State<PinDots> with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didUpdateWidget(PinDots old) {
    super.didUpdateWidget(old);
    if (widget.busy && !pulse.isAnimating && !Motion.reduced(context)) pulse.repeat(reverse: true);
    if (!widget.busy && pulse.isAnimating) pulse.stop();
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final ink = t.ink;
    final soft = t.inkSoft;
    final color = widget.error ? Theme.of(context).colorScheme.error : ink;
    final count = widget.total ?? math.max(minPin, math.min(maxPin, widget.filled));
    return Semantics(
      label: widget.total == null ? '${widget.filled} digits entered' : '${widget.filled} of ${widget.total} digits entered',
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: pulse,
        builder: (context, _) => Wrap(
          alignment: WrapAlignment.center,
          spacing: 14,
          runSpacing: 10,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: Motion.of(context, Motion.short),
                curve: Motion.spring,
                width: i < widget.filled ? 16 : 14,
                height: i < widget.filled ? 16 : 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < widget.filled ? color.withValues(alpha: widget.busy ? .45 + .55 * pulse.value : 1) : null,
                  border: Border.all(color: i < widget.filled ? color : soft.withValues(alpha: .8), width: 1.6),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Twelve keys: 1–9, [corner] (biometric or Enter), 0, delete.
class PinKeypad extends StatelessWidget {
  final bool enabled, canDelete, onDark;
  final void Function(String) onDigit;
  final VoidCallback onBackspace;
  final Widget? corner;
  const PinKeypad({
    super.key,
    required this.enabled,
    required this.onDigit,
    required this.onBackspace,
    required this.canDelete,
    this.corner,
    this.onDark = false,
  });

  @override
  Widget build(BuildContext context) {
    Widget digit(String d) => PinKey(
      label: d,
      onDark: onDark,
      onTap: enabled ? () => onDigit(d) : null,
      child: Text(d, style: TextStyle(fontFamily: sans, fontSize: 27, fontWeight: FontWeight.w600, height: 1)),
    );
    Widget row(List<Widget> keys) => Padding(
      padding: EdgeInsets.symmetric(vertical: PinKey.compact(context) ? 3 : 6),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [for (final k in keys) Expanded(child: Center(child: k))]),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row([digit('1'), digit('2'), digit('3')]),
          row([digit('4'), digit('5'), digit('6')]),
          row([digit('7'), digit('8'), digit('9')]),
          row([
            corner ?? SizedBox.square(dimension: PinKey.sizeOf(context)),
            digit('0'),
            PinKey(
              label: 'Delete',
              flat: true,
              onDark: onDark,
              onTap: enabled && canDelete
                  ? () {
                      HapticFeedback.lightImpact();
                      onBackspace();
                    }
                  : null,
              child: const Icon(Icons.backspace_outlined, size: 26),
            ),
          ]),
        ],
      ),
    );
  }
}

/// One round key with a quick squash on press.
class PinKey extends StatefulWidget {
  static const size = 72.0;

  /// Short phones (under 700dp tall) get 64dp keys so the whole pad and the
  /// links under it fit without scrolling. Still well above 48dp.
  static bool compact(BuildContext context) => MediaQuery.sizeOf(context).height < 700;
  static double sizeOf(BuildContext context) => compact(context) ? 64 : size;
  final String label;
  final VoidCallback? onTap;
  final Widget child;
  final bool flat, onDark;
  const PinKey({super.key, required this.label, required this.onTap, required this.child, this.flat = false, this.onDark = false});
  @override
  State<PinKey> createState() => _PinKeyState();
}

class _PinKeyState extends State<PinKey> {
  bool down = false;
  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final enabled = widget.onTap != null;
    // White circular keys with a hairline and a soft shadow; a pressed key
    // turns solid black with a white digit. Flat keys (delete, biometric)
    // have no fill.
    final fg = !enabled ? t.ink.withValues(alpha: .38) : (down && !widget.flat ? t.onAction : t.ink);
    final bg = widget.flat ? Colors.transparent : (down ? t.action : t.card);
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      excludeSemantics: true,
      child: AnimatedScale(
        scale: down ? .93 : 1,
        duration: Motion.of(context, const Duration(milliseconds: 90)),
        child: AnimatedContainer(
          duration: Motion.of(context, const Duration(milliseconds: 90)),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: widget.flat || down ? const [] : t.softShadow,
          ),
          child: Material(
            color: bg,
            shape: CircleBorder(side: widget.flat ? BorderSide.none : BorderSide(color: down ? t.action : t.line)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onTap == null
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      widget.onTap!();
                    },
              onHighlightChanged: (v) => setState(() => down = v),
              child: SizedBox.square(
                dimension: PinKey.sizeOf(context),
                child: Center(
                  child: IconTheme.merge(
                    data: IconThemeData(color: fg),
                    child: DefaultTextStyle.merge(style: TextStyle(color: fg), child: widget.child),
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

/// Horizontal spring shake for a wrong or mismatched PIN.
class Shake extends StatefulWidget {
  final Widget child;
  final int trigger; // bump to shake
  const Shake({super.key, required this.child, required this.trigger});
  @override
  State<Shake> createState() => _ShakeState();
}

class _ShakeState extends State<Shake> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  @override
  void didUpdateWidget(Shake old) {
    super.didUpdateWidget(old);
    if (widget.trigger != old.trigger && !Motion.reduced(context)) c.forward(from: 0);
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (_, child) => Transform.translate(
      offset: Offset(math.sin(c.value * math.pi * 6) * 12 * (1 - c.value), 0),
      child: child,
    ),
    child: widget.child,
  );
}

/// Reads digits, Backspace and Enter from a hardware keyboard.
KeyEventResult pinKeys(KeyEvent e, {required void Function(String) onDigit, required VoidCallback onBackspace, required VoidCallback onEnter}) {
  if (e is! KeyDownEvent) return KeyEventResult.ignored;
  final ch = e.character;
  if (ch != null && RegExp(r'^\d$').hasMatch(ch)) {
    onDigit(ch);
    return KeyEventResult.handled;
  }
  if (e.logicalKey == LogicalKeyboardKey.backspace) {
    onBackspace();
    return KeyEventResult.handled;
  }
  if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
    onEnter();
    return KeyEventResult.handled;
  }
  return KeyEventResult.ignored;
}

/// Choose a 4-digit PIN, then type it again. Each stage moves on by itself on
/// the 4th digit, with no Continue key. A mismatch shakes, buzzes and asks
/// again; twice in a row starts over. Setting a PIN is optional ([onSkip]).
class PinSetup extends StatefulWidget {
  final String title;
  final String? subtitle;
  final Future<void> Function(String pin) onDone;
  final VoidCallback? onSkip;
  final String skipLabel;
  final bool busy;
  final String? error;
  const PinSetup({
    super.key,
    this.title = 'Choose a PIN',
    this.subtitle,
    required this.onDone,
    this.onSkip,
    this.skipLabel = 'Not now',
    this.busy = false,
    this.error,
  });
  @override
  State<PinSetup> createState() => _PinSetupState();
}

class _PinSetupState extends State<PinSetup> {
  String first = '', digits = '';
  bool confirming = false;
  int shakes = 0, mismatches = 0;
  String? note;
  final focus = FocusNode();

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  void add(String d) {
    if (widget.busy || digits.length >= newPinLength) return;
    setState(() {
      digits += d;
      note = null;
    });
    if (digits.length < newPinLength) return;
    if (confirming) {
      check();
    } else {
      // Let the 4th dot fill before moving on.
      Future.delayed(Motion.of(context, const Duration(milliseconds: 180)), () {
        if (mounted && !confirming && digits.length == newPinLength) next();
      });
    }
  }

  void back() {
    if (widget.busy || digits.isEmpty) return;
    setState(() => digits = digits.substring(0, digits.length - 1));
  }

  void next() {
    if (confirming || digits.length < newPinLength) return;
    setState(() {
      first = digits;
      digits = '';
      confirming = true;
    });
  }

  void check() {
    if (digits == first) {
      widget.onDone(first);
      return;
    }
    HapticFeedback.heavyImpact();
    mismatches++;
    setState(() {
      shakes++;
      digits = '';
      if (mismatches >= 2) {
        confirming = false;
        first = '';
        mismatches = 0;
        note = 'Those didn\'t match twice. Choose your PIN again.';
      } else {
        note = 'Those didn\'t match. Type the same 4 digits again.';
      }
    });
  }

  void startOver() => setState(() {
    confirming = false;
    first = '';
    digits = '';
    mismatches = 0;
    note = null;
  });

  @override
  Widget build(BuildContext context) {
    final t = context.tone;
    final err = widget.error ?? note;
    final status = widget.busy
        ? 'Securing your space…'
        : err ??
              (confirming
                  ? 'Type it once more to confirm'
                  : 'Choose 4 digits');
    return Focus(
      focusNode: focus,
      autofocus: true,
      onKeyEvent: (_, e) => pinKeys(e, onDigit: add, onBackspace: back, onEnter: next),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(confirming ? 'Confirm your PIN' : widget.title, style: context.type.headlineLarge, textAlign: TextAlign.center),
          ),
          if (widget.subtitle != null && !confirming) ...[
            const SizedBox(height: Space.sm),
            Text(widget.subtitle!, textAlign: TextAlign.center, style: context.type.bodyMedium?.copyWith(color: t.inkSoft)),
          ],
          const SizedBox(height: Space.xl),
          Shake(
            trigger: shakes,
            child: PinDots(filled: digits.length, total: newPinLength, busy: widget.busy, error: err != null && digits.isEmpty),
          ),
          const SizedBox(height: Space.md),
          Semantics(
            liveRegion: true,
            child: Text(
              status,
              textAlign: TextAlign.center,
              style: context.type.bodyMedium?.copyWith(color: err != null ? Theme.of(context).colorScheme.error : t.inkSoft),
            ),
          ),
          const SizedBox(height: Space.lg),
          PinKeypad(
            enabled: !widget.busy,
            onDigit: add,
            onBackspace: back,
            canDelete: digits.isNotEmpty,
          ),
          const SizedBox(height: Space.sm),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              if (confirming) TextButton(onPressed: widget.busy ? null : startOver, child: const Text('Start over')),
              if (widget.onSkip != null) TextButton(onPressed: widget.busy ? null : widget.onSkip, child: Text(widget.skipLabel)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Full-screen PIN setup used from Settings. Pops with the new PIN or null.
class PinSetupPage extends StatelessWidget {
  final String title;
  const PinSetupPage({super.key, this.title = 'Choose a PIN'});
  @override
  Widget build(BuildContext context) => Scaffold(
    extendBodyBehindAppBar: true,
    appBar: AppBar(leading: const CloseButton()),
    body: Atmosphere(
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.lg),
            child: PinSetup(
              title: title,
              subtitle: 'There\'s no email reset. Keep an encrypted backup in case you forget it.',
              onDone: (pin) async => Navigator.pop(context, pin),
            ),
          ),
        ),
      ),
    ),
  );
}
