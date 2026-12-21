import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/settings/presentation/profile_screen.dart';

void main() {
  group('ProfileScreen.avatarNameForKey (#1501)', () {
    test('strips the Icons. prefix and humanizes underscores', () {
      expect(ProfileScreen.avatarNameForKey('Icons.school'), 'School');
      expect(ProfileScreen.avatarNameForKey('Icons.local_hospital'), 'Local hospital');
      expect(ProfileScreen.avatarNameForKey('Icons.music_note'), 'Music note');
      expect(ProfileScreen.avatarNameForKey('Icons.emoji_events'), 'Emoji events');
    });

    test('never leaks a developer token for any shipped avatar key', () {
      const avatarKeys = [
        'Icons.person',
        'Icons.face',
        'Icons.school',
        'Icons.local_hospital',
        'Icons.leaderboard',
        'Icons.emoji_events',
        'Icons.sports_tennis',
        'Icons.coffee',
        'Icons.pets',
        'Icons.science',
        'Icons.music_note',
        'Icons.book',
        'Icons.computer',
        'Icons.favorite',
        'Icons.star',
        'Icons.work',
      ];

      for (final key in avatarKeys) {
        final name = ProfileScreen.avatarNameForKey(key);
        expect(name, isNotEmpty);
        expect(name, isNot(contains('Icons.')));
        expect(name, isNot(contains('_')));
      }
    });

    test('keeps keys without the Icons. prefix readable', () {
      expect(ProfileScreen.avatarNameForKey('custom_avatar'), 'Custom avatar');
      expect(ProfileScreen.avatarNameForKey('robot'), 'Robot');
    });

    test('handles degenerate keys without throwing or leaking tokens', () {
      expect(ProfileScreen.avatarNameForKey(''), 'Avatar');
      expect(ProfileScreen.avatarNameForKey('Icons.'), 'Avatar');
    });
  });
}
