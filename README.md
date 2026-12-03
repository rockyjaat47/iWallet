# iWallet

iWallet organizes everyday cards and personal spending in one native app for iPhone and iPad. It uses SwiftUI, SwiftData, and Apple system frameworks. Build with Xcode 26 or later and run on iOS or iPadOS 17 or later.

## Design snapshots

These original design previews use fictional cards and expenses. They illustrate the wallet, spending view, and receipt layout.

| Wallet | Spending | Daily receipt |
| --- | --- | --- |
| <img src="Docs/screenshots/wallet.png" alt="Wallet design preview with quick actions and sample cards" width="240"> | <img src="Docs/screenshots/spending.png" alt="Spending design preview with a daily total and recent expenses" width="240"> | <img src="Docs/screenshots/receipt.png" alt="Daily receipt design preview with an itemized list and a total" width="240"> |

## View and organize cards

Tap any card to open it full screen. Swipe left to see the reverse and right to return to the front. You can also use the side controls. To scan a barcode, open its white high-brightness scan view. Image cards can be zoomed.

Create or select a category in the card editor and filter the wallet by category. The editor also offers built-in card designs and lets you choose a photo as decorative artwork for supported card types. The app uses native Liquid Glass on iOS and iPadOS 26 or later and adapts its controls and layouts on earlier supported versions.

Optional support links appear under **Settings → Developer**. To configure WhatsApp for your own build, set `IWALLET_SUPPORT_WHATSAPP` in the ignored `Config/LocalSigning.xcconfig`.

## Track spending and import transactions

- Open **Spending** from the wallet dashboard. Add expenses with a date, amount, currency, payment method, category, and book. Browse days, filter by book, view history, and compare categories in Insights. Totals are grouped by currency.
- Open **Receipt** to review an itemized day and share its PDF. The PDF is a personal spending record.
- Select **Spending → … → Import Transaction Alert** and paste the alert. Review the extracted fields before saving. The parser accepts supported debit and purchase alerts. iWallet receives only the text you provide and has no inbox access.
- To record from Shortcuts, turn on **Allow Shortcuts to Record Expenses** in **Spending Settings**. In Shortcuts, add **Record iWallet Expense** and supply an amount and any other relevant fields. iOS controls automation triggers, prompts, and device access.

Orders use paged storage queries and debounced search, with manual entry and voice dictation.

## Protect your wallet

In **Settings**, enable Face ID, Touch ID, or device passcode protection, and optionally set a six-digit app PIN. The PIN is verified against a protected Keychain record. iWallet obscures its content in the app switcher and authenticates before revealing protected card values when the app lock is enabled.

## Run in Xcode

1. Open `iWallet.xcodeproj` and choose the shared **iWallet** scheme.
2. Select an iPhone or iPad simulator and press **Cmd+R**. The default configuration uses local storage.
3. Press **Cmd+U** to run the unit and UI tests on the selected simulator. Use a physical device to test camera scanning, Face ID or Touch ID, dictation, iCloud sync, and widgets with their production entitlements.

On a Mac, you can build and test from Terminal.

```sh
scripts/build-ios.sh simulator
xcodebuild -project iWallet.xcodeproj -scheme iWallet -showdestinations
scripts/build-ios.sh test 'platform=iOS Simulator,name=iPhone 16'
```

Use a destination that appears in your local simulator list. On iPad, **Cmd+N** opens Add Card and **Cmd+F** opens search.

## Run on a device

1. Sign into your Apple account in **Xcode → Settings → Accounts**.
2. Copy `Config/LocalSigning.example.xcconfig` to `Config/LocalSigning.xcconfig`. Fill in your Apple Developer team ID and a unique reverse-DNS bundle ID. Xcode uses that ID for the app and appends `.widget` for its extension.
3. Select your connected device. Enable Developer Mode on the device if iOS prompts you, then press **Cmd+R**. Xcode's automatic signing prepares the certificates and provisioning profiles for the selected team.

### Enable NFC tag import

1. Use a compatible iPhone and a developer team that can provision **Near Field Communication Tag Reading** for the app's App ID. Enable the capability for that identifier in Apple Developer and refresh the provisioning profile.
2. For NFC-only signing, set `IWALLET_NFC_ENABLED = YES` and `IWALLET_APP_ENTITLEMENTS = Config/iWalletNFC.entitlements` in `Config/LocalSigning.xcconfig`. The profile must grant the `com.apple.developer.nfc.readersession.formats` entitlement with `TAG`. When combining with other enabled capabilities, use a local app entitlements file that includes the matching keys and configure the profile for them all.
3. Open **Add Card → Scan NFC Tag** to scan a compatible NDEF tag. Review selected text or HTTPS records before importing them into the card's notes.

NFC import reads user-selected NDEF text and HTTPS records. Payment transactions, payment card capture, emulation, and tag cloning are outside its scope.

## Enable CloudKit and the favorite-card widget

1. In Apple Developer **Certificates, Identifiers & Profiles**, register explicit App IDs matching your app and widget bundle IDs.
2. Register an App Group such as `group.com.yourcompany.iwallet` and assign it to both IDs. Register a CloudKit container such as `iCloud.com.yourcompany.iwallet` and assign it to the app ID.
3. Enable **iCloud** with **CloudKit**, **Push Notifications**, and **App Groups** for the app. Assign the same App Group to the widget. Enable **Keychain Sharing** for the app if you use the supplied app entitlements. Its entry uses the app's existing default Keychain access group.
4. In `Config/LocalSigning.xcconfig`, uncomment the four capability lines and use the registered group and container values. Automatic signing downloads profiles that contain the selected entitlements. The app Info.plist includes the background remote-notification mode required by CloudKit.
5. Run on a device signed in to iCloud. Turn on **iCloud Sync** from iWallet Settings and relaunch the app. For a production distribution, deploy the container schema from CloudKit Console after exercising the app with a development build.

SwiftData stores cards, orders, recurring payments, and expenses. With iCloud Sync enabled, CloudKit syncs these records. Secrets go into Keychain and can use iCloud Keychain when sync is enabled. Card images remain in the local file directory. Encrypted backups include the images and secrets. Importing on a second device can restore matching images and secrets for cards that have already synced.

The Home Screen widget needs the configured App Group. Its barcode is opt-in and available when iWallet's app lock is off. Enable the widget option in Settings, favorite a card with a barcode, then add **iWallet** from the system widget gallery. A barcode enabled for display is visible outside the app.

## Export and import data

Use **Settings → Backups** to create and share a password-encrypted `.iwalletbackup` file. The archive encrypts its JSON payload and images with AES-256-GCM. Keep the password somewhere you can recover it. To restore, choose the backup from Files and enter its export password. Backups include expense records. A single card can also be shared as an image from its context menu.

## Orders, AutoFill, and reminders

Add and update orders manually. Tap the microphone in Orders to dictate a search. AutoFill lists the payment cards saved in iWallet with their last four digits.

With local notifications authorized, iWallet schedules card expiry reminders for 9 a.m. local time 30 and 7 days before expiry. Payment reminders are scheduled for 9 a.m. the day before the next five occurrences, subject to the system's pending-notification limit. iWallet refreshes the schedule when it returns to the foreground. Saving a recurring payment requests notification permission when needed. **Spending Settings** also offers an optional daily reminder to review the day's receipt.

## Build an unsigned IPA with GitHub Actions

Push the project to a GitHub repository with Actions enabled. The **Build unsigned iWallet IPA** workflow runs on a macOS runner when the app changes on `main`. You can also run it manually from the **Actions** tab and specify a bundle ID that matches your signing profile.

Download the `iWallet-unsigned-ipa` artifact from the completed run and extract `iWallet-unsigned.ipa`. The package contains the device app and embedded widget. Sign the widget and app with matching provisioning profiles before installation. The default CI build uses local storage and has blank CloudKit and widget App Group settings.

On a Mac with Xcode, use the same unsigned packaging command locally.

```sh
scripts/build-unsigned-ipa.sh com.yourcompany.iwallet
```

The output is `build/export/iWallet-unsigned.ipa`.

## Export the signed IPA

On a Mac with Xcode and a signed-in developer team, run the IPA export command.

```sh
scripts/build-ios.sh ipa TEAMIDHERE com.yourcompany.iwallet
```

The script archives the app and exports `build/export/iWallet.ipa`. Its default `debugging` export is for development-provisioned devices. Use `release-testing` for a registered-device distribution build or `app-store-connect` for upload to App Store Connect. The script accepts the method as the third argument. With signing settings in `Config/LocalSigning.xcconfig`, run `scripts/build-ios.sh ipa` to use those values. You can also choose **Product → Archive** in Xcode with a generic iOS device selected, then select the appropriate distribution option in Organizer.

To install a development-provisioned IPA on a registered device, use **Window → Devices and Simulators** in Xcode and add the IPA under **Installed Apps**. App Store Connect exports go through TestFlight or App Store distribution.

## Apple account and provisioning requirements

| Feature | Requirement |
| --- | --- |
| Simulator and XCTest | Xcode 26 or later and an installed iOS Simulator runtime |
| Local app on a personal device | Apple development signing. A Personal Team can be used subject to its provisioning limits |
| CloudKit sync and background pushes | Apple Developer Program team, iCloud container, CloudKit and push entitlements, matching provisioning profile |
| Favorite-card widget data | Apple Developer Program team and a provisioned App Group entitlement on both the app and widget |
| NFC tag reading | Compatible physical iPhone, NFC Tag Reading capability, and a profile granting the `TAG` entitlement |
| Keychain Sharing capability | Matching signed Keychain access group in the provisioning profile. Ordinary app-private Keychain use uses the app's default access group |
| Registered-device IPA distribution, TestFlight, or App Store | Apple Developer Program membership and the corresponding signing and provisioning |
| PassKit export integration | Apple Pass Type ID and pass-signing certificate for a production pass provider |

Camera, Photos, LocalAuthentication, local notifications, Spotlight, and encrypted backup use system permission prompts or app-private storage.

## Project layout

- `iWallet/` — SwiftUI app, feature views and view models, SwiftData models, storage, and services
- `iWalletWidget/` — WidgetKit extension
- `iWalletTests/` and `iWalletUITests/` — unit and interaction tests
- `Config/` — build settings, usage descriptions, and opt-in signing entitlements
- `Docs/screenshots/` — original wallet and spending design previews with fictional data
- `scripts/build-ios.sh` — simulator build, tests, and signed IPA export

## License

iWallet is open source under the [MIT License](LICENSE). Created by Prabal Jat.
