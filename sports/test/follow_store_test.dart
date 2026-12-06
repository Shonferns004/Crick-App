import 'package:cricket_app/data/follow_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('follow store persists followed player ids', () async {
    SharedPreferences.setMockInitialValues({});
    final store = FollowStore();

    expect(await store.ids(), isEmpty);

    await store.follow('player-1');
    expect(await store.isFollowing('player-1'), isTrue);

    final afterToggle = await store.toggle('player-2');
    expect(afterToggle, containsAll(<String>{'player-1', 'player-2'}));

    await store.unfollow('player-1');
    expect(await store.isFollowing('player-1'), isFalse);
    expect(await store.isFollowing('player-2'), isTrue);
  });
}
