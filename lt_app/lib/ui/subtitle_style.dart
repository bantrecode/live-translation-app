import 'package:flutter/material.dart';

/// Ready-made text/background colour pairs for the floating subtitle window.
class SubtitlePreset {
  const SubtitlePreset(this.name, this.text, this.bg);
  final String name;
  final int text, bg;
}

const subtitlePresets = [
  SubtitlePreset('Trắng / đen', 0xFFFFFFFF, 0xFF111111),
  SubtitlePreset('Vàng / đen', 0xFFFFEB3B, 0xFF111111),
  SubtitlePreset('Xanh lá / đen', 0xFF69F0AE, 0xFF111111),
  SubtitlePreset('Lam nhạt / đen', 0xFF80D8FF, 0xFF111111),
  SubtitlePreset('Đen / trắng', 0xFF111111, 0xFFFFFFFF),
  SubtitlePreset('Trắng / xanh đậm', 0xFFFFFFFF, 0xFF0D2A57),
];

/// Colours offered by the pickers (text and background).
const subtitleSwatches = [
  0xFFFFFFFF, 0xFFFFEB3B, 0xFFFFB300, 0xFFFF8A65, 0xFFFF5252, 0xFFF48FB1,
  0xFFB388FF, 0xFF80D8FF, 0xFF69F0AE, 0xFFB2FF59, 0xFFBDBDBD, 0xFF111111,
  0xFF000000, 0xFF0D2A57, 0xFF1B5E20, 0xFF4A148C, 0xFF3E2723, 0xFF263238,
];

/// A row of colour dots; the current one is ringed.
class ColorSwatchRow extends StatelessWidget {
  const ColorSwatchRow({super.key, required this.selected, required this.onPick});
  final int selected;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final c in subtitleSwatches)
        InkWell(
          onTap: () => onPick(c),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: Color(c),
              shape: BoxShape.circle,
              border: Border.all(
                color: c == selected ? cs.primary : cs.outlineVariant,
                width: c == selected ? 3 : 1,
              ),
            ),
          ),
        ),
    ]);
  }
}
