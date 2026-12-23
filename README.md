# Anole

A redesigned version of [Chameleon Ultra GUI](https://github.com/GameTec-live/ChameleonUltraGUI), the app for the Chameleon Ultra and Chameleon Lite, written in Flutter.

Anole is a personal fork. It is not made or supported by the Chameleon Ultra GUI team, so please report problems with it here rather than to them.

| Device | Slots | Read | Saved cards |
| --- | --- | --- | --- |
| ![The Device screen, showing connection, battery, mode and the active slot](screenshots/device.png) | ![The Slots screen, listing the card in each slot](screenshots/slots.png) | ![The Read screen after reading a card](screenshots/read.png) | ![The Saved Cards screen](screenshots/cards.png) |

| Write | Tools | Card balances | Device settings |
| --- | --- | --- | --- |
| ![Choosing the type of blank card to write](screenshots/write.png) | ![The grouped list of tools](screenshots/tools.png) | ![Stored values on a MIFARE Classic card](screenshots/card-balances.png) | ![Button, light, Bluetooth and firmware settings](screenshots/device-settings.png) |

The screenshots are rendered from the app's own screens with a simulated Chameleon and made-up cards.

## What is different

- A Material 3 Expressive layout, with a bottom bar on phones and a side rail on wider screens.
- Redesigned Device, Slots, Read, Write, Saved Cards, Tools and Settings screens. Device settings have their own page.
- Plainer wording: for example "Key lists" instead of "Dictionaries" and "Card balances" instead of "Live value blocks".
- Loading a card into an occupied slot asks before overwriting it.
- Exporting and importing settings tells you whether it worked.
- Fixes loading a MIFARE Classic card with empty blocks into a slot, which put later data in the wrong blocks.
- A new name, icon and Android app ID (`com.dougiewougie.anole`), so it installs alongside the original app.

The new wording is in English only. Other languages keep the original wording, and new text appears in English. Some screens, including the slot and card editors, Sync and some tool dialogs, still look as they did.

**[How to use Anole](docs/README.md)**

## Building

There are no prebuilt downloads. Anole has been built and tried on Android only; the desktop and iOS targets from the original project are still in the source but have not been checked, and iOS still uses the original name and icon.

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.47 or newer, JDK 21 and the Android SDK.

```sh
cd chameleonultragui
flutter pub get
flutter build apk --debug
```

The APK is written to `build/app/outputs/flutter-apk/app-debug.apk`.

A debug build is signed with your local debug key. Android will only update an installed app with a build signed by the same key, so keep that key; uninstalling the app deletes its saved cards and settings.

To run the tests, use `flutter test`. Some need the native recovery library to be built for your computer first and fail without it. To regenerate the screenshots in `build/screenshots/`:

```sh
flutter test test/redesign_screens_test.dart --dart-define=SCREENSHOTS=true
```

## Coming from Chameleon Ultra GUI

Anole keeps its data separately from the original app. To bring your saved cards and settings over, open **Settings → Export settings** in the old app, then **Settings → Import settings** in Anole. Check that they arrived before uninstalling the old app.

While both are installed, Android may ask which one should open when you plug in the Chameleon.

## Linux notes

Under some Linux systems, especially ones running KDE desktop environments, you may need to install the `zenity` package for the file picker to work correctly.

You might need to add your user to the `dialout` or, on Arch Linux, to the `uucp` group for the app to talk to the device. If your user is not in this group, you may get serial or permission errors.
It is also highly recommended to either uninstall or disable ModemManager (`sudo systemctl disable --now modemmanager`) as many distros ship ModemManager and it may interfere with communication.

## Sync

The app can sync settings, saved cards, dictionaries and plugins between devices, end-to-end encrypted. Besides the public server, you can [host your own sync server](sync/server) (Docker image and Compose file included, see the [sync docs](sync/README.md#self-hosted-rust--sqlite)).

## Buy a Chameleon Ultra
- [Sneak Tech](https://sneaktechnology.com/product/chameleon-ultra/)
- [KSEC](https://labs.ksec.co.uk/product/proxgrind-chameleon-ultra/)
- [Lab401](https://lab401.com/products/chameleon-ultra)

## Credits and license

Anole is built on [Chameleon Ultra GUI](https://github.com/GameTec-live/ChameleonUltraGUI) by GameTec-live and contributors, with app icons for the original by [St.Ricky](https://github.com/Saint-Ricky). Anole's changes were made in December 2026. Like the original, it is licensed under [GPL-3.0](LICENSE).

"Chameleon Ultra GUI", "Chameleon" and other trademarks belong to their owners.

If the app is useful to you, consider supporting the original project on [Open Collective](https://opencollective.com/chameleon-ultra-gui), and translating it through [their Crowdin project](https://crowdin.com/project/chameleonultragui). Text added in Anole is not on Crowdin.
