import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// Small rounded status chip: icon + text, tinted with [color].
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.icon, required this.label, this.color, this.tooltip, this.onTap});
  final IconData icon;
  final String label;
  final Color? color;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Palette.of(context).textDim;
    final chip = Material(
      color: c.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 14, color: c),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip!, child: chip);
  }
}

/// Pill-shaped single choice selector (replaces the stock SegmentedButton).
class PillSelector<T> extends StatelessWidget {
  const PillSelector({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
  });
  final List<({T value, IconData icon, String label})> items;
  final T value;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: p.raised, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final it in items)
          GestureDetector(
            onTap: onChanged == null ? null : () => onChanged!(it.value),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                gradient: it.value == value ? brandGradient : null,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(it.icon, size: 16, color: it.value == value ? Colors.white : cs.outline),
                const SizedBox(width: 6),
                Text(it.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: it.value == value ? Colors.white : cs.onSurface.withValues(alpha: onChanged == null ? 0.4 : 0.85),
                    )),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// Blinking dot used for "recording" / "listening" indicators.
class PulseDot extends StatefulWidget {
  const PulseDot({super.key, this.color = liveColor, this.size = 10});
  final Color color;
  final double size;
  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.color,
            boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.6 * _c.value), blurRadius: 8, spreadRadius: 2 * _c.value)],
          ),
        ),
      );
}

/// A row of animated bars driven by an audio level (0..1): a compact "is it hearing anything" display.
class LevelBars extends StatelessWidget {
  const LevelBars({super.key, required this.level, required this.color, this.bars = 14, this.height = 22});
  final ValueNotifier<double> level;
  final Color color;
  final int bars;
  final double height;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
        valueListenable: level,
        builder: (_, v, _) => Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
          for (var i = 0; i < bars; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 90),
                width: 3,
                // bars near the centre react most, so the shape looks like a voice waveform
                height: 4 + (height - 4) * (v * (1 - ((i - bars / 2).abs() / bars) * 0.9)).clamp(0.0, 1.0),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: v > 0.02 ? 0.95 : 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
        ]),
      );
}
