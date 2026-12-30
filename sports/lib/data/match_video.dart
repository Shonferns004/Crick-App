import 'api_client.dart';
import 'v1_api.dart';

final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
const _youtubeHosts = {'youtube.com', 'www.youtube.com', 'm.youtube.com'};

/// The video id in a YouTube watch, live or share link; null for anything
/// else. The server checks the link again.
String? youtubeVideoId(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty || trimmed.contains(RegExp(r'\s'))) return null;
  final uri = Uri.tryParse(
    trimmed.contains('://') ? trimmed : 'https://$trimmed',
  );
  if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) {
    return null;
  }
  final path = uri.pathSegments.where((part) => part.isNotEmpty).toList();
  String? id;
  if (uri.host == 'youtu.be') {
    if (path.length == 1) id = path.first;
  } else if (_youtubeHosts.contains(uri.host)) {
    if (path.length == 1 && path.first == 'watch') {
      id = uri.queryParameters['v'];
    } else if (path.length == 2 && path.first == 'live') {
      id = path.last;
    }
  }
  return id != null && _videoId.hasMatch(id) ? id : null;
}

String youtubeWatchUrl(String videoId, [int startSeconds = 0]) =>
    'https://www.youtube.com/watch?v=$videoId'
    '${startSeconds > 0 ? '&t=${startSeconds}s' : ''}';

/// The picture YouTube shows for a video.
String youtubeThumbnail(String videoId) =>
    'https://img.youtube.com/vi/$videoId/mqdefault.jpg';

/// The video people can watch for one match.
class MatchVideo {
  const MatchVideo({
    this.matchId,
    this.title = '',
    this.provider = 'external',
    this.playbackUrl = '',
    this.videoId,
    this.status = 'scheduled',
    this.version = 0,
  });

  final String? matchId;
  final String title;
  final String provider;
  final String playbackUrl;

  /// Set only for YouTube.
  final String? videoId;
  final String status;
  final int version;

  bool get isLive => status == 'live';
  bool get isEnded => status == 'ended';

  static MatchVideo? fromJson(Object? raw) {
    if (raw is! Map) return null;
    return MatchVideo(
      matchId: raw['matchId']?.toString(),
      title: raw['title']?.toString() ?? '',
      provider: raw['provider']?.toString() ?? 'external',
      playbackUrl: raw['playbackUrl']?.toString() ?? '',
      videoId: raw['videoId']?.toString(),
      status: raw['status']?.toString() ?? 'scheduled',
      version: (raw['version'] as num?)?.toInt() ?? 0,
    );
  }
}

typedef MatchVideoState = ({MatchVideo? video, bool canManage});

class MatchVideoApi {
  const MatchVideoApi();

  static MatchVideoState _state(Map<String, dynamic> json) => (
    video: MatchVideo.fromJson(json['stream']),
    canManage: json['canManage'] == true,
  );

  Future<MatchVideoState> load(String matchId) async {
    final path = '/matches/${Uri.encodeComponent(matchId)}/video';
    return _state(
      ApiClient.accessToken().isEmpty
          ? await V1Api().fetchPublic(path)
          : await ApiClient().v1('GET', path),
    );
  }

  /// Every video that is live now.
  Future<List<MatchVideo>> live() async =>
      (await V1Api().fetchLiveStreams())
          .map(MatchVideo.fromJson)
          .nonNulls
          .toList();

  /// [version] is the version this phone saw, 0 when there was no video yet.
  Future<MatchVideoState> save(
    String matchId, {
    required int version,
    String? url,
    String? state,
  }) async => _state(
    await ApiClient().v1(
      'PATCH',
      '/matches/${Uri.encodeComponent(matchId)}/video',
      {
        'provider': 'youtube',
        'expectedVersion': version,
        if (url != null) 'url': url,
        if (state != null) 'state': state,
      },
    ),
  );
}
