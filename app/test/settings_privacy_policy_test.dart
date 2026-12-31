import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/ui/pages/settings_page.dart';

void main() {
  test('privacy policy opens the site page in the app language', () {
    expect(
      SettingsPage.privacyPolicyUrl('ja').toString(),
      'https://fogdrop.pages.dev/ja/privacy',
    );
    expect(
      SettingsPage.privacyPolicyUrl('zh').toString(),
      'https://fogdrop.pages.dev/zh/privacy',
    );
    expect(
      SettingsPage.privacyPolicyUrl('en').toString(),
      'https://fogdrop.pages.dev/en/privacy',
    );
  });

  test('privacy policy falls back to English for other languages', () {
    expect(
      SettingsPage.privacyPolicyUrl('fr').toString(),
      'https://fogdrop.pages.dev/en/privacy',
    );
  });
}
