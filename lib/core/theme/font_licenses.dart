import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;

/// Adds the bundled font's OFL text to Flutter's license page.
void registerFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final (pkg, asset) in const [
      ('Inter (font)', 'assets/fonts/OFL-Inter.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks([
        pkg,
      ], await rootBundle.loadString(asset));
    }
  });
}
