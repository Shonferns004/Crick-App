import 'package:flutter/foundation.dart';

import 'shared_link.dart';
import 'v1_api.dart';

/// Where a film is: a file on the server, or a video on YouTube.
typedef FilmSource = ({String? url, String? youtubeId});
typedef GuideStep = ({String title, String text});

/// The words of one guide in one language.
typedef GuideText = ({String title, String text, List<GuideStep> steps});

/// A short film of the "Go live" pages, in English and Hindi. The steps below
/// it say the same, for people who would rather read.
enum Guide {
  goLive(
    'go-live',
    english: (
      title: 'How to go live?',
      text: 'With two phones, YouTube and ActiScore',
      steps: [
        (
          title: 'Score on one phone',
          text: 'Start the match in ActiScore and score ball by ball.',
        ),
        (
          title: 'Film with the other phone',
          text:
              'Put it sideways on a tripod, behind the bowler. Keep a power '
              'bank with it.',
        ),
        (
          title: 'Go live in the YouTube app',
          text: 'Tap +, then Go live. Allow the camera and the microphone.',
        ),
        (
          title: 'Copy the link',
          text:
              'In YouTube tap Share, then Copy link. Send it to the phone '
              'that scores.',
        ),
        (
          title: 'Link it to the match',
          text:
              'In ActiScore tap +, Go live, Link YouTube live, and choose '
              'your match.',
        ),
        (
          title: 'Paste it, tap Go live now',
          text: 'Everyone can watch your match, with the score below it.',
        ),
      ],
    ),
    hindi: (
      title: 'लाइव कैसे जाएँ?',
      text: 'दो फ़ोन, YouTube और ActiScore के साथ',
      steps: [
        (
          title: 'एक फ़ोन पर स्कोरिंग करें',
          text: 'ActiScore में मैच शुरू करें और हर बॉल का स्कोर डालें।',
        ),
        (
          title: 'दूसरे फ़ोन से वीडियो बनाएँ',
          text:
              'फ़ोन को ट्राइपॉड पर आड़ा रखें, बॉलर के पीछे। पावर बैंक साथ '
              'रखें।',
        ),
        (
          title: 'YouTube ऐप में लाइव जाएँ',
          text: '+ दबाएँ, फिर Go live। कैमरा और माइक की अनुमति दें।',
        ),
        (
          title: 'लिंक कॉपी करें',
          text:
              'YouTube में Share दबाएँ, फिर Copy link। इसे स्कोरिंग वाले '
              'फ़ोन पर भेजें।',
        ),
        (
          title: 'मैच से जोड़ें',
          text:
              'ActiScore में + दबाएँ, Go live, Link YouTube live, फिर अपना '
              'मैच चुनें।',
        ),
        (
          title: 'लिंक डालें, Go live now दबाएँ',
          text: 'अब सब आपका मैच देख सकते हैं, नीचे स्कोर के साथ।',
        ),
      ],
    ),
  ),
  addStreamers(
    'add-streamers',
    english: (
      title: 'How to add live streamers?',
      text: 'Let a friend look after the video',
      steps: [
        (
          title: 'Open your tournament',
          text: 'Tap the three dots at the top, then Invite Officials.',
        ),
        (
          title: 'Tap Invite member',
          text: 'Write their phone number, username or email.',
        ),
        (
          title: 'Allow live video',
          text:
              'Keep the role Co-organizer and tick "Manage fixtures and live '
              'video".',
        ),
        (
          title: 'Send them the link',
          text: 'Tap Create invitation, then Copy link. Send it on WhatsApp.',
        ),
        (
          title: 'They accept, and it works',
          text:
              'Now they can add the live video to every match of this '
              'tournament.',
        ),
      ],
    ),
    hindi: (
      title: 'लाइव स्ट्रीमर कैसे जोड़ें?',
      text: 'वीडियो का काम किसी दोस्त को दें',
      steps: [
        (
          title: 'अपना टूर्नामेंट खोलें',
          text: 'ऊपर तीन बिंदु दबाएँ, फिर Invite Officials।',
        ),
        (
          title: 'Invite member दबाएँ',
          text: 'उनका फ़ोन नंबर, यूज़रनेम या ईमेल लिखें।',
        ),
        (
          title: 'लाइव वीडियो की अनुमति दें',
          text:
              'Role में Co-organizer रखें और "Manage fixtures and live video" '
              'पर टिक करें।',
        ),
        (
          title: 'उन्हें लिंक भेजें',
          text: 'Create invitation दबाएँ, फिर Copy link। WhatsApp पर भेजें।',
        ),
        (
          title: 'वे स्वीकार करें, बस हो गया',
          text: 'अब वे इस टूर्नामेंट के हर मैच में लाइव वीडियो जोड़ सकते हैं।',
        ),
      ],
    ),
  ),
  captureSetup(
    'capture-setup',
    english: (
      title: 'Set up',
      text: 'From your camera to a live match',
      steps: [
        (
          title: 'Connect the camera',
          text:
              'HDMI cable from the camera to the capture card, then USB to '
              'the computer.',
        ),
        (
          title: 'Show the camera in OBS',
          text: 'Sources, +, Video Capture Device. Choose the capture card.',
        ),
        (
          title: 'Copy the score link',
          text:
              'In ActiScore tap Start streaming, choose the match, and send '
              'its OBS link to the computer.',
        ),
        (
          title: 'Put the score on top',
          text: 'In OBS: Sources, +, Browser. Paste the link, 1920 × 1080.',
        ),
        (
          title: 'Go live',
          text: 'In OBS: Settings, Stream, YouTube. Then Start Streaming.',
        ),
        (
          title: 'Show it in ActiScore',
          text: 'Tap Link YouTube live on the match and paste the link.',
        ),
      ],
    ),
    hindi: (
      title: 'सेट अप',
      text: 'कैमरे से लाइव मैच तक',
      steps: [
        (
          title: 'कैमरा जोड़ें',
          text: 'कैमरे से कैप्चर कार्ड तक HDMI केबल, फिर USB से कंप्यूटर में।',
        ),
        (
          title: 'OBS में कैमरा दिखाएँ',
          text: 'Sources, +, Video Capture Device। कैप्चर कार्ड चुनें।',
        ),
        (
          title: 'स्कोर का लिंक कॉपी करें',
          text:
              'ActiScore में Start streaming दबाएँ, मैच चुनें और उसका OBS '
              'लिंक कंप्यूटर पर भेजें।',
        ),
        (
          title: 'वीडियो पर स्कोर लगाएँ',
          text: 'OBS में Sources, +, Browser। लिंक डालें, 1920 × 1080।',
        ),
        (
          title: 'लाइव जाएँ',
          text: 'OBS में Settings, Stream, YouTube। फिर Start Streaming।',
        ),
        (
          title: 'ActiScore में दिखाएँ',
          text: 'मैच पर Link YouTube live दबाएँ और लिंक डालें।',
        ),
      ],
    ),
  );

  const Guide(this.id, {required this.english, required this.hindi});

  final String id;
  final GuideText english;
  final GuideText hindi;

  GuideText words({required bool inHindi}) => inHindi ? hindi : english;
  String get poster => publicLink('/guides/$id.webp');

  FilmSource film({required bool inHindi}) =>
      _elsewhere[(this, inHindi)] ??
      (
        url: publicLink('/guides/$id-${inHindi ? 'hi' : 'en'}.mp4'),
        youtubeId: null,
      );

  /// Films the server has another place for.
  static Map<(Guide, bool), FilmSource> _elsewhere = const {};
  static Future<void>? _asked;

  /// Asks the server once whether a film was replaced by another one.
  static Future<void> load() => _asked ??= _ask();

  static Future<void> _ask() async {
    try {
      final json = await V1Api().fetchPublic('/guides');
      final found = <(Guide, bool), FilmSource>{};
      for (final item in json['items'] as List? ?? const []) {
        final guide = values
            .where((guide) => item is Map && guide.id == item['id'])
            .firstOrNull;
        if (guide == null) continue;
        for (final (key, inHindi) in [('en', false), ('hi', true)]) {
          final film = (item as Map)[key];
          if (film is! Map) continue;
          final youtubeId = film['youtubeId']?.toString();
          final url = film['url']?.toString();
          if (youtubeId == null && url == null) continue;
          found[(guide, inHindi)] = (url: url, youtubeId: youtubeId);
        }
      }
      _elsewhere = found;
    } catch (_) {
      // The usual films stay.
      _asked = null;
    }
  }

  @visibleForTesting
  static void reset() {
    _asked = null;
    _elsewhere = const {};
  }
}
