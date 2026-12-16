LudoStep application icon integration

Included:
- Android launcher icons for mdpi/hdpi/xhdpi/xxhdpi/xxxhdpi.
- Android adaptive and round adaptive launcher icon resources.
- iOS AppIcon asset catalog in all image sizes declared by Contents.json.
- Web/PWA icons and favicon.
- Master artwork at mobile/assets/branding/ludostep_app_icon.png.
- LudoStep display name for Android, iOS and web.

Apply by extracting this archive into the repository root and allowing file replacement.

Android phone:
  cd mobile
  flutter clean
  flutter pub get
  flutter run

If the old icon remains cached by the launcher, uninstall the old app and install it again.

For iOS, rebuild/reinstall from Xcode or `flutter run` on an iPhone. The icon is already
registered in the existing AppIcon.appiconset Contents.json.
