import 'package:flutter/material.dart';

import 'theme.dart';

/// "Dark · Volt Lime", for the row in the settings.
String appearanceLabel() {
  final mode = switch (Appearance.mode) {
    ThemeMode.light => 'Light',
    ThemeMode.dark => 'Dark',
    ThemeMode.system => 'Same as phone',
  };
  return '$mode · ${Appearance.accent.label}';
}

/// Light or dark, and the colour of the app. Every choice shows at once.
class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: Appearance.changes,
    builder: (context, _, _) => Scaffold(
      appBar: AppBar(title: const Text('Appearance')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: const [
          _Title('Theme'),
          _Modes(),
          SizedBox(height: 26),
          _Title('Neon colour', 'The same neon in light and dark.'),
          _Colours(),
          SizedBox(height: 26),
          _Title('Preview'),
          _Preview(),
        ],
      ),
    ),
  );
}

class _Title extends StatelessWidget {
  const _Title(this.text, [this.note]);

  final String text;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        if (note case final note?)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              note,
              style: TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
          ),
      ],
    ),
  );
}

class _Modes extends StatefulWidget {
  const _Modes();

  @override
  State<_Modes> createState() => _ModesState();
}

class _ModesState extends State<_Modes> {
  Widget _mode(ThemeMode mode, String label, List<Brightness> looks) {
    final selected = Appearance.mode == mode;
    return Expanded(
      child: _Selectable(
        selected: selected,
        label: label,
        // "Same as phone" can choose the colours that are shown already.
        onTap: () async {
          await Appearance.choose(mode: mode);
          if (mounted) setState(() {});
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            height: 104,
            child: Row(
              children: [
                for (final look in looks)
                  Expanded(
                    child: _MiniPage(AppPalette.of(Appearance.accent, look)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _mode(ThemeMode.light, 'Light', const [Brightness.light]),
      const SizedBox(width: 10),
      _mode(ThemeMode.dark, 'Dark', const [Brightness.dark]),
      const SizedBox(width: 10),
      _mode(ThemeMode.system, 'Same as phone', const [
        Brightness.light,
        Brightness.dark,
      ]),
    ],
  );
}

class _Selectable extends StatelessWidget {
  const _Selectable({
    required this.selected,
    required this.label,
    required this.onTap,
    required this.child,
  });

  final bool selected;
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    excludeSemantics: true,
    child: Material(
      color: AppColors.iosCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? AppColors.limeVolt : AppColors.iosHairline,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
          child: Column(
            children: [
              child,
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (selected) ...[
                    Icon(
                      Icons.check_circle_rounded,
                      size: 15,
                      color: AppColors.limeVolt,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A very small page in the colours of [look].
class _MiniPage extends StatelessWidget {
  const _MiniPage(this.look);

  final AppPalette look;

  @override
  Widget build(BuildContext context) {
    Widget bar(double part, Color color, {double height = 5}) =>
        FractionallySizedBox(
          widthFactor: part,
          alignment: Alignment.centerLeft,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        );
    return ColoredBox(
      color: look.bg,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bar(0.6, look.text, height: 7),
            const SizedBox(height: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: look.card,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: look.hairline),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [bar(0.9, look.muted), bar(0.55, look.neon)],
                ),
              ),
            ),
            const SizedBox(height: 7),
            Container(
              height: 15,
              decoration: BoxDecoration(
                color: look.neon,
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: FractionallySizedBox(
                widthFactor: 0.4,
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: look.onNeon,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Colours extends StatelessWidget {
  const _Colours();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
    decoration: BoxDecoration(
      color: AppColors.iosCard,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.iosHairline),
    ),
    child: LayoutBuilder(
      builder: (context, box) {
        // All five in a row, unless large text needs the room.
        final room = box.maxWidth / MediaQuery.textScalerOf(context).scale(1);
        final columns = room >= 290 ? 5 : 3;
        return Wrap(
          children: [
            for (final accent in AppAccent.values)
              SizedBox(width: box.maxWidth / columns, child: _Swatch(accent)),
          ],
        );
      },
    ),
  );
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.accent);

  final AppAccent accent;

  @override
  Widget build(BuildContext context) {
    final look = AppPalette.of(accent, Appearance.palette.brightness);
    final selected = Appearance.accent == accent;
    return Semantics(
      button: true,
      selected: selected,
      label: accent.label,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Appearance.choose(accent: accent),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 50,
                height: 50,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? look.accent
                        : look.accent.withValues(alpha: 0),
                    width: 2,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: look.neon,
                    boxShadow: [
                      BoxShadow(
                        color: look.neon.withValues(alpha: 0.45),
                        blurRadius: selected ? 16 : 8,
                      ),
                    ],
                  ),
                  child: Icon(
                    selected
                        ? Icons.check_rounded
                        : Icons.sports_cricket_rounded,
                    size: selected ? 24 : 18,
                    color: look.onNeon,
                  ),
                ),
              ),
              const SizedBox(height: 7),
              Text(
                accent.label.replaceFirst(' ', '\n'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.2,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? AppColors.textPrimary : AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// How a match looks with the choice.
class _Preview extends StatelessWidget {
  const _Preview();

  @override
  Widget build(BuildContext context) {
    Widget team(String name, String score, String overs, {bool out = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: out ? AppColors.textMuted : AppColors.textPrimary,
                  ),
                ),
              ),
              Text(
                score,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: out ? AppColors.textMuted : AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                overs,
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ],
          ),
        );
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.iosCard,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.iosHairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.redDark,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'LIVE',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Sunday Cup · Final',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            team('Lions', '164/6', '(20)', out: true),
            team('Falcons', '121/3', '(14.2)'),
            const SizedBox(height: 6),
            Text(
              'Falcons need 44 runs in 34 balls',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.limeVolt,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: () {},
                    child: const Text('Watch live'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {},
                    child: const Text('Scorecard'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
