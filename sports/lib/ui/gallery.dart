import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/api_client.dart';
import '../data/friendly_error.dart';
import '../data/gallery_api.dart';
import '../data/shared_link.dart';
import '../state/gallery_uploads.dart';
import 'report_dialog.dart';
import 'share_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

/// The photos of one tournament, shared by the tournament page, the full
/// gallery and the big view.
class GalleryModel extends ChangeNotifier {
  GalleryModel({
    required this.tournamentId,
    required this.tournamentName,
    this.api = const GalleryApi(),
  }) {
    uploads.addListener(notifyListeners);
    _added = uploads.uploaded.listen((added) {
      if (added.$1 != tournamentId) return;
      photos = [added.$2, ...photos.where((photo) => photo.id != added.$2.id)];
      notifyListeners();
    });
  }

  final String tournamentId;
  final String tournamentName;
  final GalleryApi api;
  final GalleryUploads uploads = GalleryUploads.instance;
  late final StreamSubscription<(String, GalleryPhoto)> _added;

  List<GalleryPhoto> photos = [];
  bool canEdit = false;
  bool loading = true;
  String? error;
  String? _next;
  bool _loadingMore = false;
  bool _disposed = false;

  bool get hasMore => _next != null;
  List<PhotoUpload> get waiting => uploads.of(tournamentId);

  Future<void> load() async {
    try {
      final page = await api.list(tournamentId);
      photos = page.items;
      _next = page.nextCursor;
      canEdit = page.canEdit;
      error = null;
      // The connection works, so photos that wait can go on.
      unawaited(uploads.wake());
    } catch (problem) {
      if (photos.isEmpty) {
        error = friendlyError(problem, 'Could not load the photos.');
      }
    }
    loading = false;
    if (!_disposed) notifyListeners();
  }

  Future<void> loadMore() async {
    final cursor = _next;
    if (cursor == null || _loadingMore) return;
    _loadingMore = true;
    try {
      final page = await api.list(tournamentId, cursor: cursor);
      final known = {for (final photo in photos) photo.id};
      photos = [
        ...photos,
        for (final photo in page.items)
          if (!known.contains(photo.id)) photo,
      ];
      _next = page.nextCursor;
      if (!_disposed) notifyListeners();
    } catch (_) {
      // Scrolling again tries again.
    } finally {
      _loadingMore = false;
    }
  }

  Future<void> remove(GalleryPhoto photo) async {
    await api.remove(tournamentId, photo.id);
    photos = photos.where((p) => p.id != photo.id).toList();
    if (!_disposed) notifyListeners();
  }

  /// Lets the person choose photos; they are uploaded in the background.
  Future<void> pickAndAdd(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
    final List<XFile> chosen;
    try {
      chosen = await ImagePicker().pickMultiImage(limit: 30);
    } catch (_) {
      say('The photos of this phone could not be opened.');
      return;
    }
    if (chosen.isEmpty) return;
    // Older phones ignore the limit.
    final photos = chosen.take(30).toList();
    say(
      photos.length == 1
          ? 'Adding 1 photo. You can go on using the app.'
          : 'Adding ${photos.length} photos. You can go on using the app.',
    );
    await uploads.add(tournamentId, [for (final photo in photos) photo.path]);
  }

  @override
  void dispose() {
    _disposed = true;
    uploads.removeListener(notifyListeners);
    _added.cancel();
    super.dispose();
  }
}

/// The newest photos on the tournament page.
class GallerySection extends StatefulWidget {
  const GallerySection({
    super.key,
    required this.tournamentId,
    required this.tournamentName,
    this.organiser = false,
    this.title = 'Gallery',
  });

  final String tournamentId;
  final String tournamentName;

  /// Runs the tournament, so is told why no photo can be added.
  final bool organiser;

  /// Above the photos.
  final String title;

  @override
  State<GallerySection> createState() => _GallerySectionState();
}

class _GallerySectionState extends State<GallerySection> {
  static const _shown = 6;

  late final GalleryModel _model = GalleryModel(
    tournamentId: widget.tournamentId,
    tournamentName: widget.tournamentName,
  )..load();

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  void _openAll() => Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => GalleryScreen(model: _model)),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, _) {
      final waiting = _model.waiting;
      final photos = _model.photos;
      final empty = photos.isEmpty && waiting.isEmpty;
      if (empty && _model.loading) return const SizedBox.shrink();
      final tiles = [
        for (final upload in waiting) _WaitingTile(model: _model, item: upload),
        for (final photo in photos) _PhotoTile(model: _model, photo: photo),
      ];
      return Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: widget.title,
              action: tiles.isEmpty
                  ? null
                  : TextButton(onPressed: _openAll, child: const Text('See all')),
            ),
            if (tiles.isNotEmpty)
              GridView.count(
                crossAxisCount: 3,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                physics: const NeverScrollableScrollPhysics(),
                children: tiles.take(_shown).toList(),
              ),
            if (empty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.image_outlined,
                      size: 32,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _model.error ??
                          (widget.organiser && !_model.canEdit
                              ? 'Photos are not switched on for this server yet.'
                              : 'No photos yet.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ],
                ),
              ),
            if (_model.canEdit) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _model.pickAndAdd(context),
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                label: const Text('Add photos'),
              ),
            ],
          ],
        ),
      );
    },
  );
}

/// All photos of a tournament; more are loaded while scrolling.
class GalleryScreen extends StatelessWidget {
  const GalleryScreen({super.key, required this.model});

  final GalleryModel model;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Photos'),
      actions: [
        ListenableBuilder(
          listenable: model,
          builder: (context, _) => model.canEdit
              ? IconButton(
                  tooltip: 'Add photos',
                  onPressed: () => model.pickAndAdd(context),
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                )
              : const SizedBox.shrink(),
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final waiting = model.waiting;
        final photos = model.photos;
        final sending = waiting.where((item) => item.error == null).length;
        return RefreshIndicator(
          onRefresh: model.load,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification.metrics.extentAfter < 600) model.loadMore();
              return false;
            },
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (sending > 0)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                      child: Text(
                        'Adding $sending photo${sending == 1 ? '' : 's'}. '
                        'You can leave this page.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                  ),
                if (photos.isEmpty && waiting.isEmpty)
                  SliverToBoxAdapter(
                    child: model.loading
                        ? const Padding(
                            padding: EdgeInsets.all(48),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        : EmptyState(
                            icon: Icons.photo_library_outlined,
                            title: model.error == null
                                ? 'No photos yet'
                                : 'Could not load the photos',
                            body:
                                model.error ??
                                'Photos of this tournament will be here.',
                          ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 24),
                  sliver: SliverGrid.builder(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 160,
                          mainAxisSpacing: 4,
                          crossAxisSpacing: 4,
                        ),
                    itemCount: waiting.length + photos.length,
                    itemBuilder: (context, index) => index < waiting.length
                        ? _WaitingTile(model: model, item: waiting[index])
                        : _PhotoTile(
                            model: model,
                            photo: photos[index - waiting.length],
                          ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Widget get _grey => ColoredBox(color: AppColors.iosCardElevated);

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({required this.model, required this.photo});

  final GalleryModel model;
  final GalleryPhoto photo;

  @override
  Widget build(BuildContext context) => Semantics(
    label: photo.caption.isEmpty ? 'Photo' : photo.caption,
    button: true,
    child: GestureDetector(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PhotoViewer(model: model, photoId: photo.id),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          photo.thumbUrl,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          cacheWidth: 400,
          gaplessPlayback: true,
          loadingBuilder: (_, child, progress) =>
              progress == null ? child : _grey,
          errorBuilder: (_, _, _) => ColoredBox(
            color: AppColors.iosCardElevated,
            child: Icon(Icons.broken_image_outlined, color: AppColors.grey),
          ),
        ),
      ),
    ),
  );
}

/// A photo that is still being added, or could not be.
class _WaitingTile extends StatelessWidget {
  const _WaitingTile({required this.model, required this.item});

  final GalleryModel model;
  final PhotoUpload item;

  Future<void> _fix(BuildContext context) async {
    final retry = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Photo not added'),
        content: Text(item.error!),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Remove'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Try again'),
          ),
        ],
      ),
    );
    if (retry == true) await model.uploads.retry(item);
    if (retry == false) await model.uploads.discard(item);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: item.error == null ? null : () => _fix(context),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.file(
            item.preview,
            key: ValueKey(item.preview.path),
            fit: BoxFit.cover,
            cacheWidth: 300,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _grey,
          ),
          const ColoredBox(color: Color(0x88000000)),
          Center(
            child: item.error == null
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  )
                : Icon(Icons.error_outline_rounded, color: AppColors.red),
          ),
        ],
      ),
    ),
  );
}

/// One photo on the whole screen; swipe for the others, pinch to come closer.
class PhotoViewer extends StatefulWidget {
  const PhotoViewer({super.key, required this.model, required this.photoId});

  final GalleryModel model;
  final String photoId;

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late String _id = widget.photoId;
  late final PageController _pages = PageController(
    initialPage: _index < 0 ? 0 : _index,
  );
  bool _zoomed = false;
  bool _busy = false;

  List<GalleryPhoto> get _photos => widget.model.photos;
  int get _index => _photos.indexWhere((photo) => photo.id == _id);

  @override
  void initState() {
    super.initState();
    widget.model.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.model.removeListener(_onChange);
    _pages.dispose();
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    setState(() {});
    // A new photo came in before this one: stay with the same photo.
    final index = _index;
    if (index >= 0 && _pages.hasClients && _pages.page?.round() != index) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pages.hasClients) _pages.jumpToPage(index);
      });
    }
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  void _onPage(int index) {
    setState(() {
      _id = _photos[index].id;
      _zoomed = false;
    });
    if (index >= _photos.length - 3) widget.model.loadMore();
  }

  Future<void> _share(GalleryPhoto photo) async {
    if (_busy) return;
    setState(() => _busy = true);
    final model = widget.model;
    final shared = await sharePhotoFrom(
      photo.url,
      [
        if (photo.caption.isNotEmpty) photo.caption,
        model.tournamentName,
        publicLink('/t/${model.tournamentId}'),
      ].join('\n'),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!shared) _toast('The photo could not be shared. Please try again.');
  }

  Future<void> _remove(GalleryPhoto photo) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this photo?'),
        content: const Text('It is removed for everybody.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    final at = _index;
    try {
      // The next photo takes its place.
      final rest = _photos.where((p) => p.id != photo.id).toList();
      if (rest.isNotEmpty) _id = rest[at.clamp(0, rest.length - 1)].id;
      await widget.model.remove(photo);
      if (mounted && rest.isEmpty) Navigator.of(context).pop();
    } catch (error) {
      _id = photo.id;
      if (mounted) _toast(friendlyError(error, 'Could not delete the photo.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _report(GalleryPhoto photo) async {
    final answer = await askReportReason(
      context,
      title: 'Report this photo',
      reasons: const [
        'Shows me without my permission',
        'Offensive or violent',
        'Not about this tournament',
        'Advertising or fraud',
      ],
    );
    if (answer == null) return;
    try {
      await widget.model.api.report(
        widget.model.tournamentId,
        photo.id,
        answer.reason,
      );
      if (mounted) _toast('Thank you. We will look at this photo.');
    } catch (error) {
      if (mounted) _toast(friendlyError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final index = _index;
    final photo = index < 0 ? null : _photos[index];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text(
          photo == null
              ? ''
              : '${index + 1} of ${_photos.length}${widget.model.hasMore ? '+' : ''}',
          style: const TextStyle(fontSize: 14),
        ),
        actions: [
          if (photo != null) ...[
            IconButton(
              tooltip: 'Share photo',
              onPressed: _busy ? null : () => _share(photo),
              icon: const Icon(Icons.ios_share_rounded),
            ),
            if (widget.model.canEdit)
              IconButton(
                tooltip: 'Delete photo',
                onPressed: _busy ? null : () => _remove(photo),
                icon: const Icon(Icons.delete_outline_rounded),
              )
            else if (ApiClient.accessToken().isNotEmpty)
              IconButton(
                tooltip: 'Report photo',
                onPressed: _busy ? null : () => _report(photo),
                icon: const Icon(Icons.flag_outlined),
              ),
          ],
        ],
      ),
      body: photo == null
          ? const SizedBox.shrink()
          : Column(
              children: [
                Expanded(
                  child: PageView.builder(
                    controller: _pages,
                    physics: _zoomed
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    itemCount: _photos.length,
                    onPageChanged: _onPage,
                    itemBuilder: (context, i) => _BigPhoto(
                      key: ValueKey(_photos[i].id),
                      photo: _photos[i],
                      onZoom: (zoomed) {
                        if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
                      },
                    ),
                  ),
                ),
                if (photo.caption.isNotEmpty || photo.addedBy.isNotEmpty)
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                      child: Column(
                        children: [
                          if (photo.caption.isNotEmpty)
                            Text(
                              photo.caption,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 14),
                            ),
                          if (photo.addedBy.isNotEmpty)
                            Text(
                              'Added by ${photo.addedBy}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _BigPhoto extends StatefulWidget {
  const _BigPhoto({super.key, required this.photo, required this.onZoom});

  final GalleryPhoto photo;
  final ValueChanged<bool> onZoom;

  @override
  State<_BigPhoto> createState() => _BigPhotoState();
}

class _BigPhotoState extends State<_BigPhoto> {
  final _place = TransformationController();
  bool _zoomed = false;

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  void _update() {
    final zoomed = _place.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed == _zoomed) return;
    setState(() => _zoomed = zoomed);
    widget.onZoom(zoomed);
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
    transformationController: _place,
    // While the whole photo is visible, a swipe turns the page.
    panEnabled: _zoomed,
    maxScale: 5,
    onInteractionUpdate: (_) => _update(),
    onInteractionEnd: (_) => _update(),
    child: Center(
      child: AspectRatio(
        aspectRatio: widget.photo.width / widget.photo.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Sharp only once the big photo is here.
            Image.network(
              widget.photo.thumbUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
            Image.network(
              widget.photo.url,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const Center(
                child: Text('The photo could not be loaded.'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
