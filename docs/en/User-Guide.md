# CIJIAN User Guide

CIJIAN is for studying offline on iPhone. Decks are not created in the app. Open a local account, import a deck package, and start reviewing.

## Before you start

1. Prepare a deck package, or an `.apkg` file exported by a common card-making tool.
2. Put the file on this iPhone, for example with AirDrop or the Files app.
3. Choose a local account name. Accounts only separate data on this device. No password is required. Account names are case-insensitive, and spaces at both ends are removed.

## Open an account

If a previous account is available, the app opens it directly. Signing out returns to the sign-in page.

On the sign-in page you can switch between 简体中文 and English. The top right normally shows only the icon for the current appearance. Tapping it expands System, Light, and Dark in a horizontal row. Tapping an icon shows that option’s name and applies the appearance immediately. Tapping elsewhere collapses the control back to the current appearance icon. If there is no account yet, type a name in the fixed field and tap Continue. If accounts already exist, that same place becomes a drop-down. Opening it brings up a wheel from the bottom; scroll to choose an account. Accounts are ordered by the last time they were opened, with the most recent first. Tap New to switch to the text field, or Existing to return to the picker.

![Sign in](images/login.png)

The bottom of the sign-in page can open the privacy notice and the terms of use, and can import or export account backups.

A local account is not a security lock. Anyone with this unlocked device can open any local account.

## Home

A new account starts with no decks to study. After you import a deck package from Options, the home screen lists decks as a tree, with new, learning, and due counts. Empty decks with no cards and no child decks are hidden.

![Home](images/home.png)

- The avatar in the top left opens Profile
- The gear in the top right opens Options
- Tap a deck to see its study status first

## Import a deck package

In Options, tap Import deck package and choose an `.apkg` file. You can also open that file with CIJIAN from the Files app. If the import fails, the reason is shown on the Options page. Home and Options can also import the sample deck included in the app.

Importing applies only to the current account:

- The first import writes the decks into this account’s empty collection
- Later imports merge into the same collection
- The same note is recognized by its identity, and existing study progress is kept
- New notes are added as new cards
- Decks with the same name but different content stay separate and can be told apart in the list

If the package is empty, missing a collection, too old, or uses an unknown compression method, the app explains why and leaves this account’s existing data unchanged.

Common deck packages usually include card templates, and this version displays those templates. Complex homemade templates are outside the supported range.

## Study status

The deck page shows new, learning, and due counts, today’s study, and the cards due in the next 7 days.

![Study status](images/overview.png)

- If cards are due, tap Study
- If nothing is due today, the button says there are no cards due today
- Tap the deck name to see the card breakdown
- Tap today’s study card to open statistics for that deck
- Custom study can raise today’s new-card or review limit. The plan for a study day is fixed the first time you open the app that day, using the limits at that moment. Changing the daily limits later does not change today’s amounts. A study day starts at 4:00 by default, and you can change that time in Options
- You can delete this deck

## Review

Look at the front, then tap Show answer. Then choose:

![Review front](images/review-front.png)

![Review back](images/review-back.png)

- Again
- Hard
- Good
- Easy

Each button shows the next interval calculated by the current rules. Audio on the card plays automatically. When today’s cards in this deck are finished, you can go back to the deck.

Due learning cards come first, then review cards and new cards are mixed by the existing rules. Interval calculation includes interval fuzz and load balancing.

## Delete a deck

Deleting shows a dialog that asks whether to clear that deck’s study records as well.

- Clear: the deck, cards, and study records are removed
- Keep: the deck leaves the study list. The records stay on this device but are left out of statistics for now
- Importing the same notes later can restore that progress, and the records count again

## Options

In Options you can:

![Options](images/settings.png)

- See the current daily new-card and review limits for all decks, then open settings to change every deck or one deck. A change starts on the next study day. Today’s plan stays the same. To study more today, use custom study
- Set when the next study day starts. The default is 4:00. Tap it to open a wheel from the bottom and scroll to choose. After that time, a new study day begins and that day’s plan is created
- Import a deck package
- Import or export a backup of the current account
- See storage used by the collection, media, avatar, and temporary files, and clear leftover files from imports or backups. Opening the app again also removes those leftovers
- Switch between 简体中文 and English. Tap it to open a wheel from the bottom. Options stays open and changes to the new language
- Choose Light, Dark, or System. Tap it to open a wheel from the bottom. Options refreshes with the new appearance
- See the version, developer Alex, contact email, user guide, privacy notice, and terms of use

![Study limits](images/limits.png)

## Profile

Profile shows the avatar, account, today’s study, and the calendar.

![Profile](images/profile.png)

- Tap the avatar to choose a preset or a photo from the library
- Tap today’s study card to open statistics for all decks
- Tap a day on the calendar to see that day’s records
- Sign Out at the bottom of the page asks for confirmation first
- Delete Account sits below Sign Out in red. Tapping it asks for confirmation and explains that deletion clears this device’s data and can’t be undone

![Confirm sign out](images/logout.png)

After signing out, you need to open an account again. This account’s local data stays by default. If you turn on Clear this account’s local data, the app asks once more. Clearing removes the account from the list on this device. Delete Account also asks for confirmation, then clears that account’s data on this device and removes it from the list.

## Statistics

Statistics can cover all decks or one recently studied deck. Records from deleted decks that were kept are left out of statistics. The page includes today, due cards, the calendar, reviews, and card counts. The full report also includes reviews, added cards, answer buttons, the calendar, card counts, forecast, intervals, ease, retention, and hourly analysis.

![Statistics](images/stats.png)

![Full report](images/report.png)

## Device-change backups

When you change devices, use an account backup rather than copying only one deck package.

- Options exports only the current account. Import lists the accounts in the backup. An account with the same name as the current account is selected by default. If there is no match, nothing is selected yet. You can change the selection or select several accounts, and the selected accounts are merged into the current account. Import stays unavailable until at least one account is selected. If the import fails, the reason is shown on the Options page or the import page
- The sign-in page can export or import several accounts, with all accounts selected by default
- If this device already has an account with the same name, the backup is merged into that account
- During a merge, cards that have no study records on this device take back the progress and review history from the backup. Cards that have already been studied here keep their current progress
- The backup file is the study data itself. Keep it safe

Use AirDrop, the Files app, or a computer to copy the backup to the new phone, then import it on the sign-in page.

## Accounts and language

Each local account’s data is stored separately. Only one account is open at a time. To switch accounts, sign out, then open the other account.

The language chosen on the sign-in page becomes the default afterward. You can change it later in Options.

## What this version does and does not do

CIJIAN currently covers local accounts, deck-package import, review, statistics, deck deletion, and account backups.

This version does not:

- Create cards, edit deck content, or edit templates
- Download deck packages inside the app
- Provide online accounts, cloud sync, or backup encryption
- Write study records back to any external service

## Contact

CIJIAN is developed by Alex. If you have a problem using CIJIAN, email Alex directly at alex_wang716@hotmail.com, and include the app version, what you were doing when the problem happened, and the message on screen.
