import 'package:cricket_app/data/match_ids.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('new match ids are always seven numeric digits', () {
    for (var i = 0; i < 500; i++) {
      final id = newMatchId();
      expect(RegExp(r'^\d{7}$').hasMatch(id), isTrue, reason: id);
    }
  });

  test('ids already on the device are skipped', () {
    final taken = {'1000000', '1000001', '1000002'};
    for (var i = 0; i < 50; i++) {
      expect(taken.contains(newMatchId(taken: taken)), isFalse);
    }
  });
}
