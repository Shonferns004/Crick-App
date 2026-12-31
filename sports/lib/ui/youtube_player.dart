import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../data/match_video.dart';

/// YouTube only plays inside an app that says who it is, as an https address
/// made of the Android application id.
const _appIdentity = 'https://com.actiscore.acticos';

/// Page with YouTube's own player. [videoId] has been checked by
/// [youtubeVideoId], so it cannot carry any markup. [start] and [end] are
/// seconds: only that part plays.
String youtubePlayerPage(
  String videoId, {
  int? start,
  int? end,
  bool autoplay = false,
}) =>
    '''
<!DOCTYPE html><html><head>
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body,#player{margin:0;width:100%;height:100%;background:#000;overflow:hidden}</style>
</head><body><div id="player"></div><script>
function tell(text) { ActiScore.postMessage(text); }
var player, stopAt = 0;
// A clip that is being checked stops at its end.
setInterval(function () {
  if (stopAt && player && player.getCurrentTime && player.getCurrentTime() >= stopAt) {
    stopAt = 0;
    player.pauseVideo();
  }
}, 200);
function playPart(from, to) {
  if (!player || !player.seekTo) return;
  stopAt = to;
  player.seekTo(from, true);
  player.playVideo();
}
function onYouTubeIframeAPIReady() {
  player = new YT.Player('player', {
    width: '100%', height: '100%', videoId: '$videoId',
    playerVars: { playsinline: 1, rel: 0, fs: 0,${autoplay ? ' autoplay: 1,' : ''}${start == null ? '' : ' start: $start,'}${end == null ? '' : ' end: $end,'} origin: '$_appIdentity' },
    events: {
      onReady: function () { tell('ready'); },
      onStateChange: function (e) { if (e.data === 0) tell('ended'); },
      onError: function (e) { tell('error:' + e.data); }
    }
  });
}
</script><script src="https://www.youtube.com/iframe_api" onerror="tell('error:network')"></script>
</body></html>''';

/// What to tell the viewer for an error of the YouTube player.
String youtubeProblem(String code) => switch (code) {
  '100' => 'This video is private or has been removed.',
  '101' || '150' => 'The channel does not allow this video outside YouTube.',
  _ => 'The video cannot be played here right now.',
};

/// Opens the YouTube app or the browser; copies the link when neither works.
Future<void> openInYouTube(
  BuildContext context,
  String videoId, [
  int startSeconds = 0,
]) async {
  final messenger = ScaffoldMessenger.of(context);
  final url = youtubeWatchUrl(videoId, startSeconds);
  var opened = false;
  try {
    opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    // No app can open it.
  }
  if (opened) return;
  await Clipboard.setData(ClipboardData(text: url));
  messenger.showSnackBar(
    const SnackBar(content: Text('YouTube could not be opened. Link copied.')),
  );
}

/// Asks the player on screen where it is, and moves it.
class YouTubeSeeker {
  WebViewController? _web;

  /// The second that is showing now; null while there is no player.
  Future<int?> position() async {
    try {
      final at = await _web?.runJavaScriptReturningResult(
        'player && player.getCurrentTime ? player.getCurrentTime() : -1',
      );
      final seconds = num.tryParse('$at') ?? -1;
      return seconds < 0 ? null : seconds.floor();
    } catch (_) {
      return null;
    }
  }

  /// Plays from [start] and stops at [end].
  Future<void> play(int start, int end) async {
    try {
      await _web?.runJavaScript('playPart($start, $end);');
    } catch (_) {
      // The page is not ready yet.
    }
  }
}

class YouTubePlayer extends StatefulWidget {
  const YouTubePlayer({
    super.key,
    required this.videoId,
    required this.onProblem,
    this.start,
    this.end,
    this.seeker,
    this.autoplay = false,
    this.onEnded,
  });

  final String videoId;
  final ValueChanged<String> onProblem;

  /// The part to play, in seconds; the whole video when null.
  final int? start;
  final int? end;
  final YouTubeSeeker? seeker;

  /// For a page that was opened to watch this video.
  final bool autoplay;

  /// The video, or the part of it, has played to its end.
  final VoidCallback? onEnded;

  @override
  State<YouTubePlayer> createState() => _YouTubePlayerState();
}

class _YouTubePlayerState extends State<YouTubePlayer>
    with WidgetsBindingObserver {
  late final WebViewController _web;
  Timer? _slow;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel(
        'ActiScore',
        onMessageReceived: (message) => _heard(message.message),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          // Links in the player open outside, so the match stays on screen.
          onNavigationRequest: (request) {
            if (!request.isMainFrame ||
                request.url.startsWith(_appIdentity) ||
                request.url.startsWith('about:')) {
              return NavigationDecision.navigate;
            }
            if (mounted) {
              openInYouTube(context, widget.videoId, widget.start ?? 0);
            }
            return NavigationDecision.prevent;
          },
        ),
      );
    if (_web.platform case final AndroidWebViewController android) {
      // The tap that opened the page was the tap to play.
      android.setMediaPlaybackRequiresUserGesture(!widget.autoplay);
    }
    widget.seeker?._web = _web;
    _open();
  }

  @override
  void didUpdateWidget(YouTubePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoId != widget.videoId) _open();
  }

  void _open() {
    _ready = false;
    _slow?.cancel();
    _slow = Timer(
      const Duration(seconds: 25),
      () => widget.onProblem(youtubeProblem('')),
    );
    _web.loadHtmlString(
      youtubePlayerPage(
        widget.videoId,
        start: widget.start,
        end: widget.end,
        autoplay: widget.autoplay,
      ),
      baseUrl: _appIdentity,
    );
  }

  void _heard(String text) {
    if (!mounted) return;
    if (text == 'ready') {
      _slow?.cancel();
      setState(() => _ready = true);
    }
    if (text == 'ended') widget.onEnded?.call();
    if (text.startsWith('error:')) {
      _slow?.cancel();
      widget.onProblem(youtubeProblem(text.substring('error:'.length)));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // YouTube does not allow sound from a hidden player.
    if (state == AppLifecycleState.paused) {
      _web.runJavaScript('if (player && player.pauseVideo) player.pauseVideo();');
    }
  }

  @override
  void dispose() {
    _slow?.cancel();
    if (widget.seeker?._web == _web) widget.seeker?._web = null;
    WidgetsBinding.instance.removeObserver(this);
    // The page outlives this widget for a moment; an empty one is silent.
    _web.loadRequest(Uri.parse('about:blank'));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      WebViewWidget(controller: _web),
      if (!_ready)
        const IgnorePointer(
          child: Center(
            child: CircularProgressIndicator(color: Colors.white70),
          ),
        ),
    ],
  );
}
