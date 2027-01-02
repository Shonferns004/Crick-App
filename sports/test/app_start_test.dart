import 'package:actiscore/data/api_client.dart';
import 'package:actiscore/data/repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// A server that is reached from the [from]th try on.
class _LateServer extends ApiClient {
  _LateServer(this.from);

  final int from;
  int tries = 0;
  bool _there = false;

  @override
  Future<String?> baseUrl({bool force = false}) async {
    // As the real one: without [force] a failed try is remembered.
    if (!force) return _there ? 'https://example.test' : null;
    _there = ++tries >= from;
    return _there ? 'https://example.test' : null;
  }

  @override
  Future<Map<String, dynamic>?> state() async =>
      await baseUrl() == null ? null : const {};
}

void main() {
  Future<(bool, int, Duration)> connect(
    WidgetTester tester,
    _LateServer server,
  ) async {
    bool? ok;
    var passed = Duration.zero;
    CricketRepository(client: server).connect().then((v) => ok = v);
    await tester.pump();
    while (ok == null && passed < const Duration(seconds: 30)) {
      await tester.pump(const Duration(milliseconds: 50));
      passed += const Duration(milliseconds: 50);
    }
    return (ok!, server.tries, passed);
  }

  testWidgets('the first try is enough when the server is there', (
    tester,
  ) async {
    final (ok, tries, passed) = await connect(tester, _LateServer(1));
    expect(ok, isTrue);
    expect(tries, 1);
    expect(passed, Duration.zero);
  });

  testWidgets('internet that is a moment late is waited for', (tester) async {
    final (ok, tries, passed) = await connect(tester, _LateServer(3));
    expect(ok, isTrue);
    expect(tries, 3);
    expect(passed, lessThan(const Duration(seconds: 1)));
  });

  testWidgets('without internet it gives up after about five seconds', (
    tester,
  ) async {
    final server = _LateServer(7);
    final (ok, tries, passed) = await connect(tester, server);
    expect(ok, isFalse);
    expect(tries, 6);
    expect(passed.inMilliseconds, inInclusiveRange(4500, 6000));
    // Asked again right away, it really asks the server again.
    final (again, _, waited) = await connect(tester, server);
    expect(again, isTrue);
    expect(waited, Duration.zero);
  });
}
