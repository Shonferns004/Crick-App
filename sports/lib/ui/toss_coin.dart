import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'coin_picture.dart';
import 'coin_sound.dart';

enum CoinSide {
  heads("It's heads"),
  tails("It's tails");

  const CoinSide(this.label);
  final String label;
}

/// The golden ActiScore coin. It shows both sides when the page opens, and flies and
/// lands on a side nobody knows beforehand when it is tapped.
class TossCoin extends StatefulWidget {
  const TossCoin({
    super.key,
    required this.onFlip,
    required this.onLanded,
    this.size = 116,
    this.random,
  });

  final VoidCallback onFlip;
  final ValueChanged<CoinSide> onLanded;
  final double size;

  /// Tests decide how it lands.
  final math.Random? random;

  @override
  State<TossCoin> createState() => _TossCoinState();
}

class _TossCoinState extends State<TossCoin> with TickerProviderStateMixin {
  /// Every flip is new: what came before says nothing about what comes next.
  late final math.Random _random = widget.random ?? math.Random.secure();

  // Rest, once round to the tails, a look at it, and back to the heads.
  late final AnimationController _hello = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1550),
  );
  late final Animation<double> _turn = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(0), weight: 500),
    TweenSequenceItem(
      tween: Tween(
        begin: 0.0,
        end: math.pi,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 450,
    ),
    TweenSequenceItem(tween: ConstantTween(math.pi), weight: 200),
    TweenSequenceItem(
      tween: Tween(
        begin: math.pi,
        end: math.pi * 2,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 400,
    ),
  ]).animate(_hello);

  late final AnimationController _flight = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );
  CoinSide _side = CoinSide.heads;
  int _halfTurns = 0;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    unawaited(CoinSound.load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hello.status == AnimationStatus.dismissed &&
        !MediaQuery.disableAnimationsOf(context)) {
      _hello.forward();
    }
  }

  @override
  void dispose() {
    _hello.dispose();
    _flight.dispose();
    super.dispose();
  }

  Future<void> _flip() async {
    if (_flight.isAnimating) return;
    _hello.value = 1;
    final next = _random.nextBool() ? CoinSide.heads : CoinSide.tails;
    widget.onFlip();
    unawaited(CoinSound.play());
    unawaited(HapticFeedback.mediumImpact());
    setState(() => _halfTurns = next == _side ? 14 : 15);
    if (!MediaQuery.disableAnimationsOf(context)) {
      await _flight.forward(from: 0);
    }
    if (!mounted) return;
    setState(() {
      _side = next;
      _halfTurns = 0;
      _flight.value = 0;
    });
    unawaited(HapticFeedback.heavyImpact());
    widget.onLanded(next);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Coin. Tap to flip.',
    child: GestureDetector(
      key: const Key('toss-coin'),
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: _flip,
      child: AnimatedBuilder(
        animation: Listenable.merge([_hello, _flight]),
        builder: (context, _) {
          final t = _flight.value;
          final start = _side == CoinSide.heads ? 0.0 : math.pi;
          // It spins slower towards the end, so the side it lands on is seen.
          final spin = start + _halfTurns * math.pi * (t * 1.35 - t * t * 0.35);
          final turn = _hello.isAnimating ? _turn.value : 0.0;
          final angle = spin + turn;
          final up = t < 0.5
              ? Curves.easeOut.transform(t * 2)
              : Curves.easeOut.transform((1 - t) * 2);
          return Transform.translate(
            offset: Offset(0, -widget.size * 0.4 * up),
            child: CoinPicture(
              size: widget.size,
              angle: angle,
              sideways: turn != 0,
              shade: _pressed ? 0.22 : 0,
            ),
          );
        },
      ),
    ),
  );
}
