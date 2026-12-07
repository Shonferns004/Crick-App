import 'package:flutter/material.dart';

/// One pulse controller per skeleton screen. The skeletons themselves are
/// shaped like the real cards, rows and headers they replace.
class SkeletonPulse extends StatefulWidget {
  SkeletonPulse({super.key, required this.child});

  final Widget child;

  @override
  State<SkeletonPulse> createState() => _SkeletonPulseState();
}

class _SkeletonPulseState extends State<SkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);
  late final Animation<double> _opacity = Tween<double>(
    begin: 0.45,
    end: 1,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduceMotion) return widget.child;
    return FadeTransition(opacity: _opacity, child: widget.child);
  }
}

class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.height,
    this.radius = 8,
    this.shape = BoxShape.rectangle,
  });

  final double? width;
  final double? height;
  final double radius;
  final BoxShape shape;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        shape: shape,
        borderRadius: shape == BoxShape.circle
            ? null
            : BorderRadius.circular(radius),
      ),
    );
  }
}

class SkeletonLine extends StatelessWidget {
  const SkeletonLine({super.key, this.width, this.height = 10});

  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SkeletonBox(width: width, height: height, radius: height / 2);
  }
}

class SkeletonCircle extends StatelessWidget {
  const SkeletonCircle({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SkeletonBox(width: size, height: size, shape: BoxShape.circle);
  }
}

class SkeletonCard extends StatelessWidget {
  SkeletonCard({
    super.key,
    required this.child,
    this.height,
    this.width,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget child;
  final double? height;
  final double? width;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: Card(
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class HomeSkeleton extends StatelessWidget {
  const HomeSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 176,
            child: Row(
              children: [
                Expanded(
                  child: SkeletonCard(
                    height: 176,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            SkeletonBox(width: 46, height: 18, radius: 6),
                            Spacer(),
                            SkeletonLine(width: 34),
                          ],
                        ),
                        Spacer(),
                        SkeletonLine(width: 140, height: 18),
                        SizedBox(height: 7),
                        SkeletonLine(width: 96),
                        Spacer(),
                        Row(
                          children: [
                            SkeletonLine(width: 44),
                            const Spacer(),
                            Expanded(
                              flex: 3,
                              child: SkeletonBox(height: 30, radius: 15),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(width: 10),
                SkeletonCard(
                  width: 118,
                  height: 150,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonCircle(size: 40),
                      Spacer(),
                      SkeletonLine(width: 70, height: 14),
                      SizedBox(height: 5),
                      SkeletonLine(width: 50),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 22),
          SkeletonLine(width: 88, height: 14),
          SizedBox(height: 10),
          SizedBox(
            height: 128,
            child: Row(
              children: [
                Expanded(child: _TeamSkeleton()),
                SizedBox(width: 10),
                Expanded(child: _TeamSkeleton()),
                SizedBox(width: 10),
                Expanded(child: _TeamSkeleton()),
              ],
            ),
          ),
          SizedBox(height: 22),
          SkeletonLine(width: 110, height: 14),
          SizedBox(height: 10),
          SkeletonCard(
            height: 164,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SkeletonBox(width: 52, height: 18, radius: 6),
                    Spacer(),
                    SkeletonLine(width: 72),
                  ],
                ),
                SizedBox(height: 14),
                Row(
                  children: [
                    SkeletonCircle(size: 26),
                    SizedBox(width: 8),
                    Expanded(child: SkeletonLine(width: 120)),
                  ],
                ),
                SizedBox(height: 10),
                Row(
                  children: [
                    SkeletonCircle(size: 26),
                    SizedBox(width: 8),
                    Expanded(child: SkeletonLine(width: 90)),
                  ],
                ),
                Spacer(),
                SkeletonBox(height: 28, radius: 8),
              ],
            ),
          ),
          SizedBox(height: 22),
          SkeletonLine(width: 130, height: 14),
          SizedBox(height: 10),
          _PostSkeleton(),
          SizedBox(height: 10),
          _PostSkeleton(),
        ],
      ),
    );
  }
}

class _TeamSkeleton extends StatelessWidget {
  const _TeamSkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SkeletonCircle(size: 36),
              Spacer(),
              SkeletonBox(width: 16, height: 16, radius: 4),
            ],
          ),
          Spacer(),
          SkeletonLine(width: 70, height: 12),
          SizedBox(height: 5),
          SkeletonLine(width: 48),
        ],
      ),
    );
  }
}

class _PostSkeleton extends StatelessWidget {
  const _PostSkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SkeletonCircle(size: 28),
              SizedBox(width: 8),
              SkeletonLine(width: 80),
              Spacer(),
              SkeletonBox(width: 44, height: 18, radius: 6),
            ],
          ),
          SizedBox(height: 12),
          SkeletonLine(width: 170, height: 12),
          SizedBox(height: 6),
          SkeletonLine(width: double.infinity),
          SizedBox(height: 5),
          SkeletonLine(width: 210),
          SizedBox(height: 12),
          Row(
            children: [
              SkeletonLine(width: 46),
              SizedBox(width: 14),
              SkeletonLine(width: 46),
              Spacer(),
              SkeletonBox(width: 18, height: 18, radius: 4),
            ],
          ),
        ],
      ),
    );
  }
}

class WatchSkeleton extends StatelessWidget {
  const WatchSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          SkeletonLine(width: 110, height: 14),
          SizedBox(height: 10),
          SizedBox(
            height: 180,
            child: Row(
              children: [
                Expanded(child: _StreamSkeleton()),
                SizedBox(width: 12),
                SizedBox(width: 104, child: _StreamSkeleton()),
              ],
            ),
          ),
          SizedBox(height: 22),
          SkeletonLine(width: 84, height: 14),
          SizedBox(height: 10),
          _HighlightSkeleton(),
          SizedBox(height: 14),
          _HighlightSkeleton(),
          SizedBox(height: 14),
          _HighlightSkeleton(),
        ],
      ),
    );
  }
}

class _StreamSkeleton extends StatelessWidget {
  const _StreamSkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SkeletonBox(width: 52, height: 18, radius: 6),
              Spacer(),
              SkeletonBox(width: 48, height: 16, radius: 6),
            ],
          ),
          Spacer(),
          Center(child: SkeletonCircle(size: 48)),
          Spacer(),
          SkeletonLine(width: 130, height: 13),
          SizedBox(height: 5),
          SkeletonLine(width: 90),
        ],
      ),
    );
  }
}

class _HighlightSkeleton extends StatelessWidget {
  const _HighlightSkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBox(height: 150, radius: 20),
          Padding(
            padding: EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonLine(width: 160, height: 13),
                SizedBox(height: 6),
                SkeletonLine(width: 210),
                SizedBox(height: 8),
                Row(
                  children: [
                    SkeletonLine(width: 70),
                    Spacer(),
                    SkeletonLine(width: 36),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class CommunitySkeleton extends StatelessWidget {
  const CommunitySkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: [
          SkeletonBox(height: 40, radius: 20),
          SizedBox(height: 14),
          _PostSkeleton(),
          SizedBox(height: 10),
          _PostSkeleton(),
          SizedBox(height: 10),
          _PostSkeleton(),
        ],
      ),
    );
  }
}

class CricketSkeleton extends StatelessWidget {
  const CricketSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: [
          SkeletonBox(height: 40, radius: 20),
          SizedBox(height: 14),
          SkeletonCard(
            height: 82,
            child: Row(
              children: [
                SkeletonBox(width: 48, height: 48, radius: 14),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SkeletonLine(width: 90, height: 13),
                      SizedBox(height: 7),
                      SkeletonLine(width: 160),
                    ],
                  ),
                ),
                SkeletonBox(width: 64, height: 34, radius: 17),
              ],
            ),
          ),
          SizedBox(height: 20),
          SkeletonLine(width: 100, height: 14),
          SizedBox(height: 10),
          MatchCardSkeleton(),
          SizedBox(height: 10),
          MatchCardSkeleton(),
        ],
      ),
    );
  }
}

class StoreSkeleton extends StatelessWidget {
  const StoreSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          SkeletonCard(
            height: 80,
            child: Row(
              children: [
                SkeletonCircle(size: 30),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SkeletonLine(width: 140, height: 12),
                      SizedBox(height: 7),
                      SkeletonLine(width: 190),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 14),
          Row(
            children: [
              SkeletonBox(width: 52, height: 32, radius: 16),
              SizedBox(width: 8),
              SkeletonBox(width: 64, height: 32, radius: 16),
              SizedBox(width: 8),
              SkeletonBox(width: 58, height: 32, radius: 16),
            ],
          ),
          SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _ProductSkeleton()),
              SizedBox(width: 10),
              Expanded(child: _ProductSkeleton()),
            ],
          ),
          SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _ProductSkeleton()),
              SizedBox(width: 10),
              Expanded(child: _ProductSkeleton()),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProductSkeleton extends StatelessWidget {
  const _ProductSkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonCard(
      height: 210,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Center(
              child: SkeletonBox(width: 64, height: 64, radius: 16),
            ),
          ),
          SkeletonLine(width: 48),
          SizedBox(height: 6),
          SkeletonLine(width: 110, height: 12),
          SizedBox(height: 8),
          Row(
            children: [
              SkeletonLine(width: 52),
              Spacer(),
              SkeletonBox(width: 30, height: 30, radius: 15),
            ],
          ),
        ],
      ),
    );
  }
}

class MatchCardSkeleton extends StatelessWidget {
  const MatchCardSkeleton({super.key, this.height = 200});

  final double height;

  @override
  Widget build(BuildContext context) {
    return SkeletonCard(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SkeletonBox(width: 54, height: 18, radius: 6),
              Spacer(),
              SkeletonLine(width: 80),
            ],
          ),
          SizedBox(height: 14),
          Row(
            children: [
              SkeletonCircle(size: 34),
              SizedBox(width: 10),
              Expanded(child: SkeletonLine(width: 130, height: 12)),
              SkeletonLine(width: 42, height: 14),
            ],
          ),
          SizedBox(height: 10),
          Row(
            children: [
              SkeletonCircle(size: 34),
              SizedBox(width: 10),
              Expanded(child: SkeletonLine(width: 110, height: 12)),
              SkeletonLine(width: 42, height: 14),
            ],
          ),
          Spacer(),
          SkeletonBox(height: 28, radius: 8),
          SizedBox(height: 10),
          Row(
            children: [
              SkeletonLine(width: 76),
              Spacer(),
              SkeletonBox(width: 18, height: 18, radius: 4),
            ],
          ),
        ],
      ),
    );
  }
}

class MatchListSkeleton extends StatelessWidget {
  const MatchListSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 10, 16, 24),
        children: [
          MatchCardSkeleton(),
          SizedBox(height: 10),
          MatchCardSkeleton(),
          SizedBox(height: 10),
          MatchCardSkeleton(),
        ],
      ),
    );
  }
}

class TeamListSkeleton extends StatelessWidget {
  const TeamListSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _TeamRowSkeleton(),
          SizedBox(height: 10),
          _TeamRowSkeleton(),
          SizedBox(height: 10),
          _TeamRowSkeleton(),
          SizedBox(height: 10),
          _TeamRowSkeleton(),
        ],
      ),
    );
  }
}

class _TeamRowSkeleton extends StatelessWidget {
  const _TeamRowSkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonCard(
      height: 74,
      child: Row(
        children: [
          SkeletonCircle(size: 44),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SkeletonLine(width: 120, height: 12),
                SizedBox(height: 7),
                SkeletonLine(width: 84),
              ],
            ),
          ),
          SkeletonBox(width: 18, height: 18, radius: 4),
        ],
      ),
    );
  }
}

class StatsSkeleton extends StatelessWidget {
  const StatsSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: SkeletonCard(
                  height: 72,
                  child: SkeletonLine(width: 80, height: 20),
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: SkeletonCard(
                  height: 72,
                  child: SkeletonLine(width: 80, height: 20),
                ),
              ),
            ],
          ),
          SizedBox(height: 22),
          SkeletonLine(width: 110, height: 14),
          SizedBox(height: 12),
          _StatRowSkeleton(),
          SizedBox(height: 8),
          _StatRowSkeleton(),
          SizedBox(height: 8),
          _StatRowSkeleton(),
          SizedBox(height: 8),
          _StatRowSkeleton(),
        ],
      ),
    );
  }
}

class _StatRowSkeleton extends StatelessWidget {
  const _StatRowSkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonCard(
      height: 64,
      child: Row(
        children: [
          SkeletonCircle(size: 32),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SkeletonLine(width: 110, height: 12),
                SizedBox(height: 6),
                SkeletonLine(width: 170),
              ],
            ),
          ),
          SkeletonLine(width: 44, height: 14),
        ],
      ),
    );
  }
}

class SearchSkeleton extends StatelessWidget {
  const SearchSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          SkeletonLine(width: 90, height: 14),
          SizedBox(height: 12),
          _SearchResultSkeleton(),
          SizedBox(height: 8),
          _SearchResultSkeleton(),
          SizedBox(height: 8),
          _SearchResultSkeleton(),
        ],
      ),
    );
  }
}

class _SearchResultSkeleton extends StatelessWidget {
  const _SearchResultSkeleton();

  @override
  Widget build(BuildContext context) {
    return SkeletonCard(
      height: 68,
      child: Row(
        children: [
          SkeletonBox(width: 38, height: 38, radius: 12),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SkeletonLine(width: 120, height: 12),
                SizedBox(height: 6),
                SkeletonLine(width: 80),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class MatchSetupSkeleton extends StatelessWidget {
  const MatchSetupSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SkeletonLine(width: 100, height: 14),
          SizedBox(height: 10),
          SkeletonBox(height: 56, radius: 14),
          SizedBox(height: 12),
          SkeletonBox(height: 56, radius: 14),
          SizedBox(height: 18),
          SkeletonLine(width: 80, height: 14),
          SizedBox(height: 10),
          SkeletonCard(
            height: 86,
            child: Row(
              children: [
                SkeletonCircle(size: 42),
                SizedBox(width: 12),
                Expanded(child: SkeletonLine(width: 120, height: 12)),
                SkeletonLine(width: 28),
              ],
            ),
          ),
          SizedBox(height: 10),
          SkeletonCard(
            height: 86,
            child: Row(
              children: [
                SkeletonCircle(size: 42),
                SizedBox(width: 12),
                Expanded(child: SkeletonLine(width: 120, height: 12)),
                SkeletonLine(width: 28),
              ],
            ),
          ),
          SizedBox(height: 22),
          SkeletonBox(height: 52, radius: 26),
        ],
      ),
    );
  }
}

class ScorecardSkeleton extends StatelessWidget {
  const ScorecardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SkeletonCard(
            height: 150,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonLine(width: 120, height: 14),
                SizedBox(height: 12),
                SkeletonLine(width: 180, height: 24),
                SizedBox(height: 8),
                SkeletonLine(width: 140),
                Spacer(),
                SkeletonBox(height: 28, radius: 8),
              ],
            ),
          ),
          SizedBox(height: 16),
          SkeletonLine(width: 100, height: 14),
          SizedBox(height: 10),
          SkeletonCard(
            height: 220,
            child: Column(
              children: [
                _ScoreRowSkeleton(),
                SizedBox(height: 14),
                _ScoreRowSkeleton(),
                SizedBox(height: 14),
                _ScoreRowSkeleton(),
                SizedBox(height: 14),
                _ScoreRowSkeleton(),
                SizedBox(height: 14),
                _ScoreRowSkeleton(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScoreRowSkeleton extends StatelessWidget {
  const _ScoreRowSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        Expanded(child: SkeletonLine(width: 100)),
        SkeletonLine(width: 28),
        SizedBox(width: 14),
        SkeletonLine(width: 28),
        SizedBox(width: 14),
        SkeletonLine(width: 36),
      ],
    );
  }
}

class ScoringSkeleton extends StatelessWidget {
  const ScoringSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SkeletonCard(
            height: 170,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonLine(width: 90),
                SizedBox(height: 14),
                SkeletonLine(width: 150, height: 34),
                SizedBox(height: 10),
                Row(
                  children: [
                    SkeletonBox(width: 54, height: 24, radius: 8),
                    SizedBox(width: 8),
                    SkeletonBox(width: 54, height: 24, radius: 8),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(height: 16),
          SkeletonCard(
            height: 110,
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: SkeletonLine(width: 100)),
                    SkeletonLine(width: 40),
                  ],
                ),
                SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: SkeletonLine(width: 90)),
                    SkeletonLine(width: 40),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: SkeletonBox(height: 52, radius: 12)),
              SizedBox(width: 10),
              Expanded(child: SkeletonBox(height: 52, radius: 12)),
              SizedBox(width: 10),
              Expanded(child: SkeletonBox(height: 52, radius: 12)),
            ],
          ),
          SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: SkeletonBox(height: 52, radius: 12)),
              SizedBox(width: 10),
              Expanded(child: SkeletonBox(height: 52, radius: 12)),
              SizedBox(width: 10),
              Expanded(child: SkeletonBox(height: 52, radius: 12)),
            ],
          ),
        ],
      ),
    );
  }
}

class GoLiveSkeleton extends StatelessWidget {
  const GoLiveSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SkeletonCard(
            height: 150,
            child: SkeletonBox(height: 120, radius: 14),
          ),
          SizedBox(height: 16),
          SkeletonLine(width: 140, height: 16),
          SizedBox(height: 8),
          SkeletonLine(width: 220),
          SizedBox(height: 16),
          SkeletonCard(
            height: 120,
            child: Column(
              children: [
                Row(
                  children: [
                    SkeletonLine(width: 70),
                    Spacer(),
                    SkeletonBox(width: 60, height: 18, radius: 6),
                  ],
                ),
                SizedBox(height: 14),
                SkeletonLine(width: double.infinity),
                SizedBox(height: 10),
                SkeletonLine(width: 200),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
