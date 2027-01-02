import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'brand_mark.dart';
import 'theme.dart';

/// The start of the app. The launch picture of the phone shows the white A;
/// the green sweep runs through it, the name comes in, and the app opens.
/// It uses the time the app needs to connect: nobody waits for the intro, and
/// it is only there when the app really starts.
class AppIntro extends StatefulWidget {
  const AppIntro({
    super.key,
    required this.ready,
    required this.offline,
    required this.onRetry,
    required this.app,
  });

  /// The data is there, the app can open.
  final bool ready;

  /// The server did not answer.
  final bool offline;
  final VoidCallback onRetry;

  /// Built below the finished sign, so that the work of its first picture
  /// disturbs no movement.
  final WidgetBuilder app;

  @override
  State<AppIntro> createState() => _AppIntroState();
}

class _AppIntroState extends State<AppIntro> with TickerProviderStateMixin {
  late final _in = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final _out = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  late final _leave = CurvedAnimation(parent: _out, curve: Curves.easeInOut);

  /// Only a slow connection gets to see that the app is waiting for it.
  Timer? _patience;
  bool _slow = false;
  bool _started = false;
  bool _appBuilt = false;
  bool _gone = false;
  late ThemeData _theme;

  @override
  void initState() {
    super.initState();
    _in.addStatusListener((status) {
      if (!status.isCompleted) return;
      // A message waits until the sign is complete.
      if (widget.offline) setState(() {});
      _open();
    });
    _waitAWhile();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _theme = AppTheme.build();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _in.value = 1;
      _out.duration = const Duration(milliseconds: 120);
      _open();
    } else {
      _in.forward();
    }
  }

  @override
  void didUpdateWidget(AppIntro old) {
    super.didUpdateWidget(old);
    if (old.offline && !widget.offline) _waitAWhile();
    if (widget.ready) _open();
  }

  @override
  void dispose() {
    _patience?.cancel();
    _leave.dispose();
    _in.dispose();
    _out.dispose();
    super.dispose();
  }

  void _waitAWhile() {
    _slow = false;
    _patience?.cancel();
    _patience = Timer(const Duration(milliseconds: 2200), () {
      if (mounted && !widget.ready) setState(() => _slow = true);
    });
  }

  Future<void> _open() async {
    if (_appBuilt || !widget.ready || !_in.isCompleted || !mounted) return;
    // Not in the middle of a build.
    await Future<void>.value();
    if (_appBuilt || !mounted) return;
    setState(() => _appBuilt = true);
    // The first picture of the app is the heavy one: let it pass.
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await _out.forward().orCancel.catchError((_) {});
    if (mounted) setState(() => _gone = true);
  }

  @override
  Widget build(BuildContext context) => Stack(
    textDirection: TextDirection.ltr,
    fit: StackFit.expand,
    children: [
      if (_appBuilt)
        KeyedSubtree(key: const ValueKey('app'), child: widget.app(context)),
      if (!_gone)
        Directionality(
          key: const ValueKey('intro'),
          textDirection: TextDirection.ltr,
          child: Theme(data: _theme, child: BlockSemantics(child: _cover())),
        ),
    ],
  );

  Widget _cover() => AnnotatedRegion<SystemUiOverlayStyle>(
    value: const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.black,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
    child: FadeTransition(
      opacity: ReverseAnimation(_leave),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // In a hurry: straight to the end.
        onTap: () {
          if (!_in.isCompleted) _in.value = 1;
        },
        child: Material(
          // The colour of the launch picture, in every look of the app.
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The sign grows a little while the app appears behind it.
              Transform.translate(
                offset: Offset(0, _lower()),
                child: ScaleTransition(
                  scale: Tween(begin: 1.0, end: 1.1).animate(_leave),
                  child: _sign(),
                ),
              ),
              Align(
                alignment: const Alignment(0, 0.8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: widget.offline && _in.isCompleted
                        ? _offline()
                        : _slow && !widget.ready
                        ? const _Waiting()
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  /// The launch picture is in the middle of the whole screen, the app may end
  /// above the buttons of the phone: as much lower is the same place.
  double _lower() {
    final view = View.of(context);
    final rest =
        view.display.size.height / view.devicePixelRatio -
        MediaQuery.sizeOf(context).height;
    // More than the buttons: the app only has a part of the screen.
    return rest > 0 && rest <= 64 ? rest / 2 : 0;
  }

  Widget _sign() => Semantics(
    label: 'ActiScore',
    child: ExcludeSemantics(
      child: Stack(
        alignment: Alignment.center,
        children: [
          RepaintBoundary(
            child: CustomPaint(painter: _SignPainter(_in), size: Size.infinite),
          ),
          Transform.translate(
            offset: const Offset(0, 104),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Word('Acti', Colors.white, _in, 0.46),
                _Word('Score', BrandMark.green, _in, 0.54),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _offline() => Column(
    key: const ValueKey('offline'),
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        'Cannot reach ActiScore. Check your internet connection.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, height: 1.4, color: Color(0xCCFFFFFF)),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size(150, 46)),
        onPressed: widget.onRetry,
        icon: const Icon(Icons.refresh_rounded),
        label: const Text('Retry'),
      ),
    ],
  );
}

/// A part of the name, rising into its place.
class _Word extends StatelessWidget {
  _Word(this.text, this.color, Animation<double> time, double from)
    : _come = time.drive(
        CurveTween(
          curve: Interval(from, from + 0.34, curve: Curves.easeOutCubic),
        ),
      );

  final String text;
  final Color color;
  final Animation<double> _come;

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _come,
    child: SlideTransition(
      position: Tween(
        begin: const Offset(0, 0.45),
        end: Offset.zero,
      ).animate(_come),
      child: Text(
        text,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontFamily: AppFonts.display,
          fontSize: 32,
          height: 1.2,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.6,
          color: color,
        ),
      ),
    ),
  );
}

/// A quiet line that moves while the connection takes its time.
class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: 120,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: const LinearProgressIndicator(
            minHeight: 3,
            color: BrandMark.green,
            backgroundColor: Color(0x26FFFFFF),
          ),
        ),
      ),
      const SizedBox(height: 14),
      const Text(
        'Connecting…',
        style: TextStyle(fontSize: 13, color: Color(0x99FFFFFF)),
      ),
    ],
  );
}

/// The sign at the size of the launch picture, as far as the sweep has come.
class _SignPainter extends CustomPainter {
  _SignPainter(this.time) : super(repaint: time);

  final Animation<double> time;

  /// As in res/drawable/splash_icon.xml.
  static const _width = 168.0;
  static const _run = Interval(0.05, 0.6, curve: Curves.easeInOutCubic);
  static const _glint = Interval(0.58, 0.98, curve: Curves.easeInOut);

  @override
  void paint(Canvas canvas, Size size) {
    const box = BrandMark.box;
    final scale = _width / box.width;
    final run = _run.transform(time.value);
    final glint = _glint.transform(time.value);

    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(scale)
      ..translate(-box.center.dx, -box.center.dy);

    if (run > 0) {
      // A breath of green light behind the sign.
      final around = Rect.fromCircle(center: box.center, radius: box.width);
      canvas.drawRect(
        around,
        Paint()
          ..shader = RadialGradient(
            colors: [
              BrandMark.green.withValues(alpha: 0.13 * run),
              BrandMark.green.withValues(alpha: 0),
            ],
          ).createShader(around),
      );
    }

    canvas.drawPath(BrandMark.letter, Paint()..color = BrandMark.white);

    if (run > 0) {
      // The front of the sweep leans like its arrow; near it the green is
      // almost white, as if it were lit.
      const slant = Offset(1, -0.28);
      final front = box.left - 30 + (box.width + 60) * run;
      final from = Offset(front - 110, box.center.dy);
      final paint = Paint();
      if (run < 1) {
        paint.shader = ui.Gradient.linear(
          from,
          from + slant * 110,
          const [BrandMark.green, Color(0xFFD9FFB0), Color(0x00D9FFB0)],
          const [0, 0.86, 1],
        );
      } else if (glint > 0 && glint < 1) {
        // One glint runs after it.
        final at = Offset(box.left - 60 + (box.width + 120) * glint, 264);
        paint.shader = ui.Gradient.linear(
          at - slant * 46,
          at + slant * 46,
          const [BrandMark.green, Color(0xFFE6FFCC), BrandMark.green],
          const [0, 0.5, 1],
        );
      } else {
        paint.color = BrandMark.green;
      }
      canvas.drawPath(BrandMark.sweep, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SignPainter old) => old.time != time;
}
