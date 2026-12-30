import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/api_client.dart';
import '../data/friendly_error.dart';
import '../data/organiser_api.dart';
import '../data/tournament_api.dart';
import 'chat_screen.dart';
import 'dispose_on_close.dart';
import 'message_organiser.dart';
import 'report_dialog.dart';
import 'theme.dart';
import 'tournament_detail_screen.dart';
import 'widgets.dart';
import 'your_tournaments_tab.dart';

/// Who organises a tournament: about them, what teams say, and all of their
/// tournaments.
class OrganiserProfileScreen extends StatefulWidget {
  const OrganiserProfileScreen({
    super.key,
    required this.userId,
    this.messageAbout,
    this.api = const OrganiserApi(),
  });

  final String userId;

  /// The tournament a message would be about; null hides the button.
  final ({String id, String name})? messageAbout;
  final OrganiserApi api;

  @override
  State<OrganiserProfileScreen> createState() => _OrganiserProfileScreenState();
}

class _OrganiserProfileScreenState extends State<OrganiserProfileScreen> {
  Organiser? _organiser;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_error != null) setState(() => _error = null);
    try {
      final organiser = await widget.api.organiser(widget.userId);
      if (mounted) setState(() => _organiser = organiser);
    } catch (error) {
      if (mounted && _organiser == null) {
        setState(
          () => _error = friendlyError(error, 'Could not load this organiser.'),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final organiser = _organiser;
    if (organiser == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Organiser')),
        body: _error == null
            ? const Center(child: CircularProgressIndicator())
            : EmptyState(
                icon: Icons.person_off_outlined,
                title: 'Could not open this page',
                body: _error!,
                action: FilledButton(
                  onPressed: _load,
                  child: const Text('Retry'),
                ),
              ),
      );
    }
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(title: const Text('Organiser')),
        body: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            SliverToBoxAdapter(child: _header(organiser)),
          ],
          // The tabs stay on screen while the header scrolls away.
          body: Column(
            children: [
              const TabBar(
                labelPadding: EdgeInsets.symmetric(horizontal: 6),
                tabs: [
                  WholeTab('About'),
                  WholeTab('Reviews'),
                  WholeTab('Tournaments'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _About(organiser),
                    _Reviews(
                      api: widget.api,
                      organiser: organiser,
                      onChanged: _load,
                    ),
                    _Tournaments(api: widget.api, userId: organiser.id),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(Organiser organiser) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
    child: Column(
      children: [
        Row(
          children: [
            PersonAvatar(
              name: organiser.name,
              url: organiser.avatarUrl,
              radius: 32,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    organiser.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.headlineMd,
                  ),
                  const SizedBox(height: 4),
                  RatingLine(
                    rating: organiser.rating,
                    count: organiser.reviewCount,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (widget.messageAbout case final about?) ...[
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => messageOrganiser(
                context,
                tournamentId: about.id,
                tournamentName: about.name,
              ),
              icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
              label: const Text('Message'),
            ),
          ),
        ],
      ],
    ),
  );
}

/// "4.6 · 12 reviews" with a star, or that there are none.
class RatingLine extends StatelessWidget {
  const RatingLine({super.key, required this.rating, required this.count});

  final double? rating;
  final int count;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 12.5, color: AppColors.textMuted);
    if (rating == null || count == 0) {
      return const Text('No reviews yet', style: style);
    }
    return Text.rich(
      TextSpan(
        children: [
          const WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(Icons.star_rounded, size: 16, color: AppColors.amber),
          ),
          TextSpan(
            text: ' ${rating!.toStringAsFixed(1)}',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          TextSpan(
            text:
                ' · ${NumberFormat.decimalPattern('en_IN').format(count)} '
                'review${count == 1 ? '' : 's'}',
          ),
        ],
      ),
      style: style,
    );
  }
}

class _About extends StatelessWidget {
  const _About(this.organiser);

  final Organiser organiser;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
    children: [
      if (organiser.bio.trim().isNotEmpty) ...[
        Text(
          organiser.bio.trim(),
          style: const TextStyle(fontSize: 14, height: 1.45),
        ),
        const SizedBox(height: 16),
      ],
      for (final (icon, text) in [
        if (organiser.city.isNotEmpty) (Icons.place_outlined, organiser.city),
        (
          Icons.emoji_events_outlined,
          '${organiser.tournamentsOrganised} '
              'tournament${organiser.tournamentsOrganised == 1 ? '' : 's'} organised',
        ),
      ])
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            children: [
              Icon(icon, size: 19, color: AppColors.textMuted),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: const TextStyle(fontSize: 14))),
            ],
          ),
        ),
    ],
  );
}

class _Reviews extends StatefulWidget {
  const _Reviews({
    required this.api,
    required this.organiser,
    required this.onChanged,
  });

  final OrganiserApi api;
  final Organiser organiser;
  final Future<void> Function() onChanged;

  @override
  State<_Reviews> createState() => _ReviewsState();
}

class _ReviewsState extends State<_Reviews> with AutomaticKeepAliveClientMixin {
  List<OrganiserReview> _items = [];
  String? _next;
  String? _error;
  bool _loading = true;
  bool _loadingMore = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final page = await widget.api.reviews(widget.organiser.id);
      if (!mounted) return;
      setState(() {
        _items = page.items;
        _next = page.nextCursor;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_items.isEmpty) {
          _error = friendlyError(error, 'Could not load the reviews.');
        }
      });
    }
  }

  Future<void> _loadMore() async {
    final cursor = _next;
    if (cursor == null || _loadingMore) return;
    _loadingMore = true;
    try {
      final page = await widget.api.reviews(
        widget.organiser.id,
        cursor: cursor,
      );
      if (!mounted) return;
      final known = {for (final review in _items) review.id};
      setState(() {
        _items = [
          ..._items,
          for (final review in page.items)
            if (!known.contains(review.id)) review,
        ];
        _next = page.nextCursor;
      });
    } catch (_) {
      // Scrolling again tries again.
    } finally {
      _loadingMore = false;
    }
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _write() async {
    final text = TextEditingController(text: widget.organiser.myReview?.text);
    final changed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => DisposeOnClose(
        notifiers: [text],
        child: _ReviewSheet(
          api: widget.api,
          organiser: widget.organiser,
          text: text,
        ),
      ),
    );
    if (changed == true && mounted) {
      await Future.wait([widget.onChanged(), _load()]);
    }
  }

  Future<void> _report(OrganiserReview review) async {
    final answer = await askReportReason(
      context,
      title: 'Report this review',
      reasons: const [
        'Rude or abusive',
        'Not true',
        'Advertising',
        'Shares private details',
      ],
    );
    if (answer == null) return;
    try {
      await widget.api.reportReview(review.id, answer.reason);
      if (mounted) _toast('Thank you. We will look at this review.');
    } catch (error) {
      if (mounted) _toast(friendlyError(error));
    }
  }

  Widget _mine() {
    final organiser = widget.organiser;
    final mine = organiser.myReview;
    if (!organiser.canReview && mine == null) {
      return const Text(
        'Only teams that have played in one of this organiser’s tournaments can write a review.',
        style: TextStyle(
          fontSize: 12.5,
          height: 1.4,
          color: AppColors.textMuted,
        ),
      );
    }
    return OutlinedButton.icon(
      onPressed: _write,
      icon: const Icon(Icons.rate_review_outlined, size: 18),
      label: Text(
        mine == null ? 'Write a review' : 'Your review: ${mine.rating}/5 · Change',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 400) _loadMore();
        return false;
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          _mine(),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Could not load the reviews',
              body: _error!,
              action: FilledButton(onPressed: _load, child: const Text('Retry')),
            )
          else if (_items.isEmpty)
            const EmptyState(
              icon: Icons.star_outline_rounded,
              title: 'No reviews yet',
              body: 'What teams say about this organiser will be here.',
            )
          else
            for (final review in _items) _row(review),
        ],
      ),
    );
  }

  Widget _row(OrganiserReview review) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PersonAvatar(name: review.name, url: review.avatarUrl),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                review.name.isEmpty ? 'Player' : review.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                children: [
                  Stars(review.rating),
                  Text(
                    DateFormat('d MMM yyyy').format(review.updatedAt),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
              if (review.text.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  review.text,
                  style: const TextStyle(fontSize: 13.5, height: 1.4),
                ),
              ],
            ],
          ),
        ),
        if (ApiClient.accessToken().isNotEmpty)
          IconButton(
            tooltip: 'Report review',
            onPressed: () => _report(review),
            icon: const Icon(Icons.flag_outlined, size: 18),
          ),
      ],
    ),
  );
}

/// Five stars, [count] of them filled.
class Stars extends StatelessWidget {
  const Stars(this.count, {super.key, this.size = 15});

  final int count;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$count of 5 stars',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(
            i <= count ? Icons.star_rounded : Icons.star_outline_rounded,
            size: size,
            color: i <= count ? AppColors.amber : AppColors.grey,
          ),
      ],
    ),
  );
}

class _ReviewSheet extends StatefulWidget {
  const _ReviewSheet({
    required this.api,
    required this.organiser,
    required this.text,
  });

  final OrganiserApi api;
  final Organiser organiser;
  final TextEditingController text;

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  late int _rating = widget.organiser.myReview?.rating ?? 0;
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<void> Function() call) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await call();
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = friendlyError(error, 'Could not save. Please try again.');
      });
    }
  }

  void _save() {
    if (_rating == 0) {
      setState(() => _error = 'Tap a star first.');
      return;
    }
    _run(
      () => widget.api.saveReview(
        widget.organiser.id,
        _rating,
        widget.text.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'How was ${widget.organiser.name}?',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          FittedBox(
            child: Row(
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    tooltip: '$i star${i == 1 ? '' : 's'}',
                    iconSize: 34,
                    onPressed: () => setState(() => _rating = i),
                    icon: Icon(
                      i <= _rating
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      color: i <= _rating ? AppColors.amber : AppColors.grey,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: widget.text,
            minLines: 2,
            maxLines: 6,
            maxLength: 500,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'Grounds, timing, umpires… (optional)',
            ),
          ),
          const Text(
            'Everybody can see your review with your name.',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(fontSize: 13, color: AppColors.red),
            ),
          ],
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: const Text('Save review'),
          ),
          if (widget.organiser.myReview != null) ...[
            const SizedBox(height: 4),
            Center(
              child: TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(
                        () => widget.api.removeReview(widget.organiser.id),
                      ),
                child: const Text('Delete my review'),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class _Tournaments extends StatefulWidget {
  const _Tournaments({required this.api, required this.userId});

  final OrganiserApi api;
  final String userId;

  @override
  State<_Tournaments> createState() => _TournamentsState();
}

class _TournamentsState extends State<_Tournaments>
    with AutomaticKeepAliveClientMixin {
  final List<BrowseTournament> _items = [];
  int? _next = 0;
  bool _loading = false;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _loadMore();
  }

  Future<void> _loadMore() async {
    final offset = _next;
    if (offset == null || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.api.tournaments(widget.userId, offset: offset);
      if (!mounted) return;
      final known = {for (final item in _items) item.tournament.id};
      setState(() {
        _items.addAll(
          page.items.where((item) => !known.contains(item.tournament.id)),
        );
        _next = page.nextOffset;
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = friendlyError(error, 'Could not load the tournaments.'),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 600 && _error == null) {
          _loadMore();
        }
        return false;
      },
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        itemCount: _items.length + 1,
        itemBuilder: (context, index) {
          if (index < _items.length) {
            final item = _items[index];
            return TournamentBrowseCard(
              item: item,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      TournamentDetailScreen(tournament: item.tournament),
                ),
              ),
            );
          }
          if (_loading) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (_error != null) {
            return EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Could not load the tournaments',
              body: _error!,
              action: FilledButton(
                onPressed: _loadMore,
                child: const Text('Retry'),
              ),
            );
          }
          return const SizedBox.shrink();
        },
      ),
    );
  }
}
