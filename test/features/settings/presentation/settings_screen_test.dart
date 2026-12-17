import 'settings_screen_rendering_test.dart' as rendering;
import 'settings_screen_dialogs_test.dart' as dialogs;
import 'settings_screen_ai_test.dart' as ai;
import 'settings_screen_extended_test.dart' as extended;
import 'settings_screen_daily_reminder_test.dart' as daily_reminder;
import 'settings_screen_restore_identity_test.dart' as restore_identity;
import 'settings_screen_restore_sections_test.dart' as restore_sections;
import 'settings_screen_restore_owners_test.dart' as restore_owners;

void main() {
  rendering.main();
  dialogs.main();
  ai.main();
  extended.main();
  daily_reminder.main();
  restore_identity.main();
  restore_sections.main();
  restore_owners.main();
}
