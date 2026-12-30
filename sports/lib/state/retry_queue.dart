import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/api_client.dart';
import '../data/friendly_error.dart';
import '../data/repository.dart';

/// Something that the server does not have yet.
abstract class QueuedWork {
  QueuedWork({required this.account, this.error});

  /// Who it belongs to; it waits while somebody else is signed in.
  final String account;

  /// Why the server did not take it; null while it is still on its way.
  String? error;

  Map<String, Object?> toJson();
}

/// Work that goes on in the background. The phone keeps each piece until the
/// server has it, so nothing is lost when the connection drops or the app is
/// closed.
abstract class RetryQueue<T extends QueuedWork> extends ChangeNotifier {
  RetryQueue(this._key, {this.workers = 1});

  /// Where the list is saved on the phone.
  final String _key;

  /// How many pieces are sent at the same time.
  final int workers;

  static const _firstWait = Duration(seconds: 3);

  final List<T> _items = [];
  final Set<T> _active = {};
  Future<void>? _loaded;
  int _working = 0;
  Timer? _timer;
  Duration _wait = _firstWait;

  @protected
  T read(Map<String, dynamic> json);

  /// Sends one piece. A temporary [ApiException] means that it is tried again
  /// later; any other error is shown to the person. The server may have got it
  /// before, when only its answer was lost.
  @protected
  Future<void> deliver(T item);

  /// Called when a piece leaves the list, sent or not.
  @protected
  void dropped(T item) {}

  Iterable<T> get mine =>
      _items.where((item) => item.account == CricketRepository.account());

  Future<void> _load() => _loaded ??= () async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      if (saved == null) return;
      for (final item in jsonDecode(saved) as List) {
        _items.add(read(Map<String, dynamic>.from(item as Map)));
      }
      notifyListeners();
    } catch (_) {
      // Unreadable: start with what could be read.
    }
  }();

  @protected
  Future<void> save() async {
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode([for (final item in _items) item.toJson()]),
    );
  }

  @protected
  Future<void> put(Iterable<T> items) async {
    await _load();
    _items.addAll(items);
    await save();
    await wake();
  }

  Future<void> retry(T item) async {
    item.error = null;
    await save();
    await wake();
  }

  Future<void> discard(T item) async {
    _items.remove(item);
    dropped(item);
    await save();
  }

  /// Sends what is waiting. Called when there is a reason to think that the
  /// connection works, and by the timer until then.
  Future<void> wake() async {
    await _load();
    _timer?.cancel();
    await Future.wait([for (var i = _working; i < workers; i++) _work()]);
  }

  Future<void> _work() async {
    _working++;
    try {
      while (ApiClient.accessToken().isNotEmpty) {
        final next = mine
            .where((item) => item.error == null && !_active.contains(item))
            .firstOrNull;
        if (next == null) return;
        _active.add(next);
        try {
          await deliver(next);
          _wait = _firstWait;
          _items.remove(next);
          dropped(next);
        } on ApiException catch (error) {
          if (error.temporary) {
            _timer?.cancel();
            _timer = Timer(_wait, wake);
            if (_wait < const Duration(minutes: 1)) _wait *= 2;
            return;
          }
          next.error = error.message;
        } catch (error) {
          next.error = friendlyError(error);
        } finally {
          _active.remove(next);
        }
        await save();
      }
    } finally {
      _working--;
    }
  }

  @visibleForTesting
  void reset() {
    _timer?.cancel();
    _items.clear();
    _loaded = null;
    _wait = _firstWait;
  }
}
