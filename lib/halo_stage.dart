// HaloStage — Slice A of the LPE creator-screen redesign (brief:
// lpe-creator-screen-visual-brief.md). The hero stage where a person meets
// their Halo: a big portrait disc in their color, an elliptical halo ring
// above it that breathes on a slow cycle, an ambient gradient room tinted by
// the seed color, and a curated swatch row that re-tints the whole app live
// (the "theme wash"). The seed color is the person's favorite color — local
// to this phone for now; it later becomes the private-layer field that
// themes every Omni app through Omni-Core-UI.
import 'package:material_ui/material_ui.dart';

import 'halo_appearance.dart';
import 'halo_render.dart';
import 'halo_autonomy.dart';
import 'halo_rigged_stage.dart';

/// The app-local theme seed store key and its default (a deep violet-blue —
/// the night the first Halo was sealed).
const String kHaloColorKey = 'lpe_favorite_color';
const Color kDefaultHaloColor = Color(0xFF6C4DF6);

/// Curated swatches (brief section 8: a swatch ring first, full wheel later).
const List<(String, Color)> kHaloSwatches = [
  ('Violet', Color(0xFF6C4DF6)),
  ('Sky', Color(0xFF2979FF)),
  ('Teal', Color(0xFF00BFA5)),
  ('Moss', Color(0xFF43A047)),
  ('Amber', Color(0xFFFFAB00)),
  ('Ember', Color(0xFFFF6D00)),
  ('Rose', Color(0xFFF500A5)),
  ('Crimson', Color(0xFFE53935)),
];

/// Customize sheet height cap (Kiro ruling, Dec 22, 2026 — option A:
/// the Halo is always visible above the customize sheet). The sheet
/// may take at most this fraction of the screen height; the rest is
/// the Halo's, front and centre, while customizing.
const double kCustomizeSheetHeightFraction = 0.47;

/// Vertical space reserved at the top of the stage for the node
/// banner pill, so the banner can never sit over the Halo's ring.
const double kNodeBannerClearance = 64;

/// The rectangle the Halo stage occupies while the customize sheet
/// is open: below the node banner, above the capped sheet. The two
/// never overlap, by construction.
Rect customizeHaloRect(Size screen, double safeTop) => Rect.fromLTRB(
      0,
      safeTop + kNodeBannerClearance,
      screen.width,
      screen.height * (1 - kCustomizeSheetHeightFraction),
    );

ThemeData haloTheme(Color seed) => ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: seed,
        brightness: Brightness.dark,
      ),
      useMaterial3: true,
    );

/// A soft darkening of [c] for gradient depth.
Color haloShade(Color c, double f) => Color.fromARGB(
      c.alpha,
      (c.red * f).round(),
      (c.green * f).round(),
      (c.blue * f).round(),
    );

class HaloStage extends StatelessWidget {
  const HaloStage({
    super.key,
    required this.seed,
    required this.handle,
    required this.signName,
    required this.signGlyph,
    required this.onColorPicked,
    this.cosmetics = const [],
    this.appearance,
    this.persona,
    this.framing = HaloFraming.portrait,
    this.compact = false,
  });

  final Color seed;
  final String handle;
  final String signName;
  final String signGlyph;
  final ValueChanged<Color> onColorPicked;

  /// Equipped cosmetic item ids from the profile (e.g.
  /// 'head_socket_crown'). The stage renders the ones it knows,
  /// from the id — the profile carries ids, apps render them.
  final List<String> cosmetics;

  /// The Halo's Slice 2 look (P4). When set, the hero is the baked
  /// render for this appearance (see halo_render.dart); the code-drawn
  /// disc below remains the fallback if a bake fails to load, and the
  /// whole stage when no appearance is given.
  final HaloAppearance? appearance;

  /// Persona read-only v0: greeting line + autonomy seed.
  final HaloPersona? persona;

  /// Portrait (Home: bust bake) or full body (Creator: three-quarter).
  final HaloFraming framing;

  /// Compact stage for while the customize sheet is open: the Halo
  /// alone, large and centred in the space above the sheet — no
  /// handle, sign chip or swatches competing for that height (they
  /// are unreachable behind the modal sheet anyway).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final hero = KeyedSubtree(
      key: const Key('halo_stage_hero'),
      child: appearance == null
          ? _BreathingHalo(seed: seed, glyph: signGlyph, cosmetics: cosmetics)
          // Rigged character first (Dec 15 ruling); the baked
          // render is only the fallback if 3D cannot run.
          : HaloRiggedStage(
              appearance: appearance!,
              persona: persona,
              crownEquipped: cosmetics.contains('head_socket_crown'),
              fallback: HaloRenderView(
                appearance: appearance!,
                framing: framing,
                crownEquipped: cosmetics.contains('head_socket_crown'),
                fallback: _BreathingHalo(
                    seed: seed, glyph: signGlyph, cosmetics: cosmetics),
              ),
            ),
    );
    return AnimatedContainer(
      duration: const Duration(milliseconds: 800),
      curve: Curves.easeInOut,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            haloShade(seed, 0.55),
            haloShade(seed, 0.22),
            const Color(0xFF101018),
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
      ),
      padding: compact
          ? const EdgeInsets.all(8)
          : const EdgeInsets.fromLTRB(20, 28, 20, 22),
      // One tree shape in both modes, hero first: toggling compact
      // must never remount the rigged stage, or it reloads its model
      // and flashes the baked fallback (Dec 24 MakeHuman flash).
      child: Column(
              children: [
                // The hero takes whatever height the labels leave,
                // centred — so reserving banner clearance at the
                // top shrinks the stage instead of overflowing it.
                Expanded(child: Center(child: hero)),
                if (!compact) ...[
                const SizedBox(height: 14),
                Text(
                  handle,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                  textAlign: TextAlign.center,
                ),
                if (persona != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    persona!.greeting,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: Colors.white70),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 6),
                Chip(
                  avatar: Text(signGlyph),
                  label: Text(signName),
                  backgroundColor: seed.withOpacity(0.25),
                  side: BorderSide(color: seed.withOpacity(0.6)),
                ),
                const SizedBox(height: 18),
                Text(
                  'YOUR COLOR',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        letterSpacing: 2.2,
                        color: Colors.white70,
                      ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final s in kHaloSwatches)
                      _SwatchDot(
                        color: s.$2,
                        name: s.$1,
                        selected: s.$2.value == seed.value,
                        onTap: () => onColorPicked(s.$2),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Pick your color — the whole room follows. It lives on this '
                  'phone; your apps will wear it.',
                  style: TextStyle(fontSize: 12, color: Colors.white60),
                  textAlign: TextAlign.center,
                ),
                ],
              ],
            ),
    );
  }
}

class _SwatchDot extends StatelessWidget {
  const _SwatchDot({
    required this.color,
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: name,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 350),
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(
              color: selected ? Colors.white : Colors.white24,
              width: selected ? 2.5 : 1,
            ),
            boxShadow: selected
                ? [BoxShadow(color: color.withOpacity(0.7), blurRadius: 14)]
                : null,
          ),
          child: selected
              ? const Icon(Icons.check, size: 18, color: Colors.white)
              : null,
        ),
      ),
    );
  }
}

/// The portrait disc with the elliptical halo ring floating above it. The
/// ring breathes — a slow scale + opacity cycle (4s) — and stills itself
/// when the system asks for reduced motion.
class _BreathingHalo extends StatefulWidget {
  const _BreathingHalo(
      {required this.seed, required this.glyph, required this.cosmetics});

  final Color seed;
  final String glyph;
  final List<String> cosmetics;

  @override
  State<_BreathingHalo> createState() => _BreathingHaloState();
}

class _BreathingHaloState extends State<_BreathingHalo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _ctrl.stop();
      _ctrl.value = 0.35;
    } else if (!_ctrl.isAnimating) {
      _ctrl.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 190,
      height: 178,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final t = Curves.easeInOut.transform(_ctrl.value);
          return Stack(
            alignment: Alignment.topCenter,
            children: [
              // The ring — a flattened ellipse above the portrait.
              Transform.translate(
                offset: Offset(0, 6 - 4 * t),
                child: Transform.scale(
                  scale: 0.97 + 0.05 * t,
                  child: Container(
                    width: 118,
                    height: 30,
                    decoration: BoxDecoration(
                      borderRadius: const BorderRadius.all(
                          Radius.elliptical(59, 15)),
                      border: Border.all(
                        color: Colors.white.withOpacity(0.55 + 0.4 * t),
                        width: 3,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: widget.seed.withOpacity(0.35 + 0.3 * t),
                          blurRadius: 18 + 10 * t,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // The portrait disc.
              Positioned(
                top: 34,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 800),
                  curve: Curves.easeInOut,
                  width: 132,
                  height: 132,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        haloShade(widget.seed, 0.95),
                        haloShade(widget.seed, 0.55),
                      ],
                    ),
                    border:
                        Border.all(color: Colors.white.withOpacity(0.35)),
                    boxShadow: [
                      BoxShadow(
                        color: widget.seed.withOpacity(0.45),
                        blurRadius: 30,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      widget.glyph,
                      style:
                          const TextStyle(fontSize: 62, color: Colors.white),
                    ),
                  ),
                ),
              ),
              // Equipped head-socket cosmetic: the crown, worn on the
              // portrait disc under the floating ring.
              if (widget.cosmetics.contains('head_socket_crown'))
                Positioned(
                  top: 23,
                  child: Transform.rotate(
                    angle: -0.05,
                    child: CustomPaint(
                      key: const Key('cosmetic_head_socket_crown'),
                      size: const Size(80, 46),
                      painter: CrownPainter(gemColor: widget.seed),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Paints the reference head-socket cosmetic — the crown from the
/// signed pack omnimod.base.crown-01 (item head_socket_crown).
/// Code-drawn from the cosmetic id, the way Plaza-Brawler paints
/// fighter layers from their asset ids: the profile carries the id,
/// the app renders it. The centre gem wears the person's own colour.
class CrownPainter extends CustomPainter {
  const CrownPainter({required this.gemColor});

  final Color gemColor;

  static const Color _gold = Color(0xFFE3B341);
  static const Color _goldDark = Color(0xFFA8740A);
  static const Color _goldLight = Color(0xFFF6D47A);
  static const Color _teal = Color(0xFF35C4B5);
  static const Color _rose = Color(0xFFF2547D);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final cx = w / 2;

    Path triangle(double centerX, double halfWidth, double base, double tip) =>
        Path()
          ..moveTo(centerX - halfWidth, base)
          ..lineTo(centerX, tip)
          ..lineTo(centerX + halfWidth, base)
          ..close();

    // Points, behind the band: centre tallest, sides shorter.
    final points = Path()
      ..addPath(triangle(cx, 12, 32, 6), Offset.zero)
      ..addPath(triangle(cx - 24, 9.5, 32, 13), Offset.zero)
      ..addPath(triangle(cx + 24, 9.5, 32, 13), Offset.zero);
    canvas.drawPath(points, Paint()..color = _gold);
    canvas.drawPath(
        points,
        Paint()
          ..color = _goldDark
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..strokeJoin = StrokeJoin.round);

    // Orb tips on the three points.
    final orb = Paint()..color = _goldLight;
    canvas.drawCircle(Offset(cx, 6.5), 3.4, orb);
    canvas.drawCircle(Offset(cx - 24, 13.5), 2.7, orb);
    canvas.drawCircle(Offset(cx + 24, 13.5), 2.7, orb);

    // The band: a shallow trapezoid, wider at the base, with a lit
    // top rim and a shaded foot.
    final band = Path()
      ..moveTo(9, 30)
      ..lineTo(w - 9, 30)
      ..lineTo(w - 5, 44)
      ..quadraticBezierTo(w - 5, 46, w - 9, 46)
      ..lineTo(9, 46)
      ..quadraticBezierTo(5, 46, 5, 44)
      ..close();
    canvas.drawPath(band, Paint()..color = _gold);
    canvas.drawPath(
        band,
        Paint()
          ..color = _goldDark
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..strokeJoin = StrokeJoin.round);
    final foot = Path()
      ..moveTo(6.2, 41.5)
      ..lineTo(w - 6.2, 41.5)
      ..lineTo(w - 5, 44)
      ..quadraticBezierTo(w - 5, 46, w - 9, 46)
      ..lineTo(9, 46)
      ..quadraticBezierTo(5, 46, 5, 44)
      ..close();
    canvas.drawPath(foot, Paint()..color = _goldDark.withOpacity(0.55));
    canvas.drawLine(const Offset(10, 31.2), Offset(w - 10, 31.2),
        Paint()..color = _goldLight..strokeWidth = 1.6);

    // Gems: the centre stone is a diamond in the person's colour,
    // flanked by teal and rose.
    final gem = Path()
      ..moveTo(cx, 31.5)
      ..lineTo(cx + 5.5, 37)
      ..lineTo(cx, 42.5)
      ..lineTo(cx - 5.5, 37)
      ..close();
    canvas.drawPath(gem, Paint()..color = gemColor);
    canvas.drawCircle(Offset(cx - 1.6, 35.2), 1.1,
        Paint()..color = Colors.white.withOpacity(0.85));
    canvas.drawCircle(Offset(cx - 21, 37), 3.1, Paint()..color = _teal);
    canvas.drawCircle(Offset(cx + 21, 37), 3.1, Paint()..color = _rose);
  }

  @override
  bool shouldRepaint(CrownPainter oldDelegate) =>
      oldDelegate.gemColor != gemColor;
}

// ---------------------------------------------------------------------------
// AppearanceChoosers — the Slice 2 free-basics choosers for the Creator
// tab (spec §2): base model, skin tone, shirt / pants / shoe colour,
// hair colour, hair style. FREE means free: no locks, no prices, no
// tier — every chip is tappable. Each value names a rebaked render
// (P3); picking one updates the appearance and the stage follows the
// display rule in halo_appearance.dart. (Lives in this file rather
// than its own so the P4 change adds no new material.dart import —
// see halo_render.dart's import note.)
// ---------------------------------------------------------------------------

/// UI swatch-dot colours per axis value. These are picker chrome only —
/// approximations so a chip can show a dot; the actual look is always
/// the baked render, never a tint derived from these.
const Map<String, Map<String, Color>> _kSwatches = {
  'skin': {
    '1': Color(0xFFE8C6AA),
    '2': Color(0xFFCB9874),
    '3': Color(0xFFA87654),
    '4': Color(0xFF805438),
    '5': Color(0xFF69462F),
  },
  'shirt': {
    'blue': Color(0xFF3E4861),
    'forest': Color(0xFF3F6B35),
    'rust': Color(0xFFB45A32),
    'plum': Color(0xFF7A4A7E),
    'charcoal': Color(0xFF3A3A3E),
    'cream': Color(0xFFE8DFC8),
  },
  'pants': {
    'indigo': Color(0xFF46586E),
    'black': Color(0xFF1C1C1E),
    'khaki': Color(0xFFB8A67E),
    'grey': Color(0xFF8A8D90),
    'olive': Color(0xFF6B7038),
  },
  'shoes': {
    'brown': Color(0xFF7A4A28),
    'black': Color(0xFF17171A),
    'white': Color(0xFFEDEDE8),
    'grey': Color(0xFF8A8D90),
    'red': Color(0xFFC03A30),
  },
  'hairColor': {
    'black': Color(0xFF141216),
    'darkbrown': Color(0xFF3A241A),
    'brown': Color(0xFF6B4226),
    'auburn': Color(0xFFA85A28),
    'blonde': Color(0xFFD9B878),
    'grey': Color(0xFFB9B9BC),
  },
};

/// The base-model section of the choosers (Male / Female chips).
/// Extracted so the tabbed Customize panel and the full chooser
/// stack below share one implementation.
class ModelChooser extends StatelessWidget {
  const ModelChooser({
    super.key,
    required this.appearance,
    required this.onChanged,
  });

  final HaloAppearance appearance;
  final ValueChanged<HaloAppearance> onChanged;

  @override
  Widget build(BuildContext context) {
    final model = appearance.baseModel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Base model', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Male'),
              selected: model == 'male',
              onSelected: (_) => onChanged(HaloAppearance.defaultFor('male')),
            ),
            ChoiceChip(
              label: const Text('Female'),
              selected: model == 'female',
              onSelected: (_) =>
                  onChanged(HaloAppearance.defaultFor('female')),
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Switching the base model starts that model from its shipped '
          'look.',
          style: TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}

/// One appearance axis section: its heading plus the value chips for
/// the current model. See [ModelChooser] for why this is separate.
class AxisChooser extends StatelessWidget {
  const AxisChooser({
    super.key,
    required this.appearance,
    required this.axis,
    required this.onChanged,
  });

  final HaloAppearance appearance;

  /// One of kHaloAxes.
  final String axis;
  final ValueChanged<HaloAppearance> onChanged;

  @override
  Widget build(BuildContext context) {
    final model = appearance.baseModel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(kHaloAxisLabels[axis]!,
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final value in haloAxisValues(model, axis))
              ChoiceChip(
                avatar: _dot(axis, value),
                label: Text(haloAxisValueLabel(axis, value)),
                selected: appearance.valueOf(axis) == value,
                onSelected: (_) =>
                    onChanged(appearance.withAxis(axis, value)),
              ),
          ],
        ),
      ],
    );
  }

  Widget? _dot(String axis, String value) {
    final color = _kSwatches[axis]?[value];
    if (color == null) return null;
    return CircleAvatar(backgroundColor: color, radius: 8);
  }
}

class AppearanceChoosers extends StatelessWidget {
  const AppearanceChoosers({
    super.key,
    required this.appearance,
    required this.onChanged,
  });

  final HaloAppearance appearance;
  final ValueChanged<HaloAppearance> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ModelChooser(appearance: appearance, onChanged: onChanged),
        for (final axis in kHaloAxes) ...[
          const SizedBox(height: 16),
          AxisChooser(
              appearance: appearance, axis: axis, onChanged: onChanged),
        ],
        const SizedBox(height: 12),
        const Text(
          'Every option here is free. Your Halo is a real character: '
          'every change lands on them and stays — skin, hair, top, '
          'bottom and shoes all stack together.',
          style: TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}
