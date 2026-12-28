# CIJIAN

CIJIAN, shown as 词笺 in the Chinese interface, is a fully offline iPhone study app. Accounts, decks, study records, and statistics stay on this device. The app itself does not make network requests. The developer is Alex.

中文说明见 [README](README.md)。

## Documents

- [User guide](docs/en/User-Guide.md)
- [Privacy notice](docs/en/Privacy.md)
- [Terms of use](docs/en/Terms.md)
- [Project design](docs/en/Project-Design.md)

These documents are also available in the app. The sign-in page links to the privacy notice and terms of use. After you open an account, Options also includes the user guide.

## What it does

- Create password-free local accounts to separate study data on this device
- Import deck packages (`.apkg`) and merge them into the current account
- Import the sample deck included in the app
- Review with the existing order and intervals, and play card audio
- Show study statistics, daily limits, and storage use
- Delete a deck, and choose whether to clear its study records
- Export or import account backups when you change devices
- Switch between Simplified Chinese and English

## Run on a Mac

1. Install Xcode
2. Open the project:

```bash
open Cijian/Cijian.xcodeproj
```

3. Choose an iPhone or simulator and press Command-R
4. Choose a language, enter a local account name, and continue
5. Import a deck package from Options, then tap a deck to start studying

Running in the simulator does not require a paid Apple Developer account. To install on your own iPhone, sign the app in Xcode with your Apple ID.

## Before you start

- Prepare a deck package, or place an `.apkg` exported by a common card-making tool on this device
- The app does not download deck packages itself. File picking and AirDrop use the system
- Local accounts have no password. Anyone with this unlocked device can open any local account
- See the user guide for the full steps, and the privacy notice and terms of use for data and responsibility limits

## Project layout

```
Cijian/                   Xcode project and Swift source
docs/                     Chinese and English guide, privacy notice, terms, and project design
Vendor/zstd/              zstd library used when reading compressed deck packages
```

## License

Rights to the app code are reserved by the developer. `Vendor/zstd` comes from Meta’s zstd and is used under its BSD license. The license text is available in the app under Options > Open Source Licenses.

## Developer

- Developer: Alex
- Email: alex_wang716@hotmail.com
