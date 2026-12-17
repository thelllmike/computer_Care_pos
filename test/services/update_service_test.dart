import 'package:cp_pos/services/update/update_service.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _release(String tag, {bool draft = false}) => {
      'tag_name': tag,
      'draft': draft,
      'prerelease': false,
      'body': 'Daraz penalties',
      'html_url': 'https://github.com/x/y/releases/tag/$tag',
      'assets': [
        {'name': 'CP_POS_Setup.exe', 'browser_download_url': 'https://dl/CP_POS_Setup.exe'},
        {'name': 'CP_POS_Windows.zip', 'browser_download_url': 'https://dl/CP_POS_Windows.zip'},
        {'name': 'laptop_shop_pos-2.4.2.dmg', 'browser_download_url': 'https://dl/pos.dmg'},
      ],
    };

void main() {
  test('version comparison', () {
    expect(UpdateService.isNewer('2.4.2', '2.4.1'), isTrue);
    expect(UpdateService.isNewer('2.10.0', '2.9.9'), isTrue);
    expect(UpdateService.isNewer('3.0', '2.9.9'), isTrue);
    expect(UpdateService.isNewer('2.4.1', '2.4.1'), isFalse);
    expect(UpdateService.isNewer('2.3.4', '2.4.1'), isFalse);
    expect(UpdateService.isNewer('', '2.4.1'), isFalse);
  });

  test('picks the installer for this computer', () {
    final win = UpdateService.fromRelease(_release('v2.4.2'), current: '2.4.1', platform: 'windows')!;
    expect(win.version, '2.4.2');
    expect(win.downloadUrl, 'https://dl/CP_POS_Setup.exe');
    final mac = UpdateService.fromRelease(_release('v2.4.2'), current: '2.4.1', platform: 'macos')!;
    expect(mac.downloadUrl, 'https://dl/pos.dmg');
    final other = UpdateService.fromRelease(_release('v2.4.2'), current: '2.4.1', platform: 'linux')!;
    expect(other.downloadUrl, contains('releases/tag'));
  });

  test('no update when up to date or the release is a draft', () {
    expect(UpdateService.fromRelease(_release('v2.4.1'), current: '2.4.1', platform: 'windows'), isNull);
    expect(UpdateService.fromRelease(_release('v2.5.0', draft: true), current: '2.4.1', platform: 'windows'), isNull);
  });
}
