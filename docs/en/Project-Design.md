# CIJIAN Project Design

This document is for developers. It describes what CIJIAN does, how data is organized, and how the code is layered. Day-to-day steps are in the user guide.

## Product

CIJIAN, shown as 词笺 in the Chinese interface, is a fully offline iPhone study app. Accounts, decks, study records, and statistics stay on this device. The app itself does not make network requests.

Users prepare a deck package, or an `.apkg` file exported by a common card-making tool, then import it into a local account. When changing devices, they export an account backup and import it on the other device.

## Scope

The current version includes:

- Password-free local accounts that separate study data on one device
- Restoring the last account at launch, and returning to the sign-in page after sign-out
- Creating an empty collection for a new account
- Importing a deck package and merging it into the current account by note
- Importing the bundled sample deck from Home or Options
- Review, audio playback, daily limits, and study statistics
- Deleting a deck, with a choice to keep or clear its study records
- Importing or exporting the current account backup from Options
- Importing or exporting selected accounts from the sign-in page
- Simplified Chinese and English interfaces

This version does not include:

- Creating cards, editing deck content, or editing templates
- Downloading deck packages inside the app
- Online accounts, cloud sync, or backup encryption
- Writing study records back to any external service

Common deck packages usually include templates, and the current renderer displays those templates. Complex custom templates are outside the supported scope.

## Accounts and isolation

A local account is not a security lock. It only separates users on this device and does not require a password. Anyone with this unlocked device can open any local account.

Only one account is open at a time. The account name is trimmed at both ends, normalized without regard to letter case, and hashed to form a directory key. Each account stores its data in:

```
Application Support/Cijian/users/<account-key>/
  account.json
  collection.sqlite
  media/
  avatar.jpg
```

The account list lives in `Application Support/Cijian/account-index.json`. The last opened account name is kept in local preferences. If that account is still in the list at launch, the app opens it directly. Only signing out returns to the sign-in page.

The sign-in page keeps the language switch. The top right of the sign-in page normally shows only the current appearance icon. Tapping it expands System, Light, and Dark horizontally. Tapping an icon shows that option’s name and applies the appearance immediately. Tapping elsewhere collapses the control back to the current appearance icon. Each account’s Options page can also choose the appearance. Changing appearance or language in Options keeps Options open and refreshes it. This choice stays on the device. If a deck package or backup import from Options fails, the reason is shown on the Options page or the import page. If there is no account yet, a text field stays in a fixed place. If accounts already exist, that same place becomes a drop-down that opens a wheel from the bottom. Accounts are ordered by the last time they were opened, with the most recent first. Next to it, the user can create an account or return from creating to the existing accounts. Sign Out is at the bottom of Profile and keeps data by default. After the user checks clear and confirms again, that account directory is deleted and removed from the list. Delete Account sits below Sign Out in red. Tapping it asks for confirmation, and the confirmation says the local data will be cleared and can't be undone. After confirmation it performs the same clearing. Temporary files from importing a deck package, importing a backup, or exporting a backup are deleted when that action finishes. Opening the app also removes leftovers from the previous session.

## How decks enter an account

Each account has one local collection named `collection.sqlite`, with media in `media/` beside it. When a new account is opened and no collection exists yet, the app creates an empty current-format collection with only the default deck and default configuration.

Deck-package import applies only to the current account. A package is a zip that contains a collection file and a media list. Newer packages may compress the collection or media, and the media list may use another packed format. The importer unpacks them first, reads audio and image files, and writes the collection to a temporary folder. If the format is older, the importer tries to convert it into the current readable structure. If conversion fails, the app explains why and leaves the current account unchanged.

The first import writes decks into the empty collection. Later imports merge:

- Notes are matched by `guid`, not by deck display name
- Existing notes keep local study progress and review records, and update card content, templates, and media when needed
- New notes are added as new cards
- Decks with the same name but different `guid` values stay separate, and the list shows a distinguishing name
- Study records are deleted only when the user clears account data, or deletes a deck and explicitly chooses to clear records

If the system opens an `.apkg` file with CIJIAN and an account is already open, the package is imported into that account. If the app is still on the sign-in page, it asks the user to open an account first.

## Deleting and archiving decks

Deleting a deck shows a dialog that asks whether to clear that deck's study records as well.

- Clear: remove the deck's cards, notes that have no remaining cards, matching review records, and the deck itself
- Keep: move those cards into a hidden archive area and remember the original deck id. The deck leaves the study list. The records stay on this device but are left out of statistics

Statistics filter by decks that are still being studied. Cards in the archive area are excluded. Importing the same `guid` values later moves the archived cards back to the target deck, and the previous progress and records become available again.

## Study and statistics

Study and statistics read and write only the local collection. The review queue, intervals, daily limits, card rendering, and audio playback do not depend on the network.

A study day follows the device time zone and starts at 4:00 by default. Options can change that hour from 0:00 to 23:00. The first time the collection is opened on a study day, that day’s plan is recorded from the daily limits at that moment. Changing the daily limits later affects later study days only. To study more on the current day, custom study raises today’s amount. When the app returns to the foreground after the study day has changed, it creates the new day’s plan.

The statistics pages can show every current deck, or one deck. Today, due cards, calendar, reviews, and card composition are calculated from the local card and review tables. The calendar groups reviews by study day, including review history imported with a deck package. Decks that were deleted with records kept do not appear in those results.

## Import and export

Deck-package import and account backup are different: the first adds decks to the current collection, and the second moves a whole account. Importing a deck package also copies that package’s review history into the current account. If a card already has study progress, its due day is aligned between the two collections’ study days.

- Options exports only the current account. Import first lists the accounts in the backup. An account with the same name as the current account is selected by default. If there is no match, nothing is selected and import cannot start. The user can change the selection or select more than one account. Every selected account is merged into the current account
- The sign-in page can select multiple accounts for export or import, and all accounts are selected by default. If the device already has an account with the same name, the backup merges into it instead of creating another copy. If the account is missing, it is created from the backup
- A backup is a zip that contains the account display name, collection, media, avatar, and preferences. A multi-account export wraps one folder per account
- This version does not encrypt backups. The backup file is the study data itself

If the destination account already has notes, backup import merges. The merge matches notes by `guid` and cards by ordinal. If the local card has no study records and the backup has progress or review history, that progress and those reviews are restored. If the local card already has study records, local progress stays, and review rows that are not already present are added. An empty account is replaced with the backup contents. Replacement writes to a temporary folder first and swaps only after that succeeds, so a partial failure does not delete the original data.

## Code structure

Study screens and the interface talk only to the local collection. They do not care where the data came from.

```mermaid
flowchart TD
  UI[Interface, study, and statistics]
  Account[Local account session]
  Repo[Local collection repository]
  Ingest[Deck package import]
  Archive[Account backup import and export]
  Future[Future online sources]

  UI --> Account
  Account --> Repo
  Ingest --> Repo
  Archive --> Account
  Future -.-> Repo
```

- `AppModel` owns sign-in state, the current account, the deck list, and interface actions
- `AccountWorkspace` owns account directories, the account list, the last account, and sign-out clearing
- `CollectionService` opens the current account collection and coordinates import, deletion, and backup
- `CollectionStore` reads and writes the collection, review state, and statistics
- `DeckPackageSource` is the deck-package source. This version has only the local-file implementation `LocalDeckPackageSource`
- `AccountArchiveStore` is the account-backup source. This version has only the local-file implementation `LocalAccountArchiveStore`

If online accounts or resource sync are added later, only new source implementations are needed. They write into the same local repository. Review and statistics screens do not read zip files directly, and they do not talk to a future network client.

## Directories and modules

```
Cijian/Cijian/
  CijianApp.swift              App entry
  AppModel.swift               Session and interface state
  Views/                       Sign-in, home, review, statistics, options, documents
  Support/AccountWorkspace.swift
  Storage/CollectionFactory.swift   Create an empty collection
  Storage/CollectionUpgrade.swift   Read and convert an imported collection
  Storage/CollectionLibrary.swift   Merge import, delete, and archive restore
  Storage/CollectionStore.swift     Study reads and writes
  Storage/CollectionStore+Stats.swift
  Import/DeckPackageSource.swift
  Import/ZipReader.swift
  Archive/AccountArchiveStore.swift
  Study/                       Queue, intervals, rendering, audio
docs/                          User documents and this design note
Vendor/zstd/                   Read compressed deck packages
```

A useful reading order is `AppModel` and `AccountWorkspace` for the account boundary, then `CollectionService` for how import and backup reach `CollectionStore`, then `CollectionLibrary` for merge and archive rules.
