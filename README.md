# kakeibo

A household budgeting app for Android, iOS and the web. All data lives in a Google Sheets
spreadsheet; the app keeps no copy of its own. The only thing stored on the
device is whose device it is.

## First-time setup

### 1. Generate the remaining platform files

This project contains only the Android and iOS files that differ from Flutter's
defaults. In the project folder, run:

```sh
flutter create --platforms=android,ios --org com.example .
flutter pub get
dart format .
flutter analyze
flutter test
```

`flutter create` keeps files that already exist. If your Google Cloud project is
registered for another package name, replace `com.example` so that
`<org>.kakeibo` matches it.

### 2. Google Cloud

In the project that owns the web client ID in `lib/config.dart`:

1. Enable the **Google Sheets API** and the **Google Drive API**.
2. On the OAuth consent screen, add these scopes, and add yourself as a test
   user while the app is in testing:
   - `https://www.googleapis.com/auth/spreadsheets`
   - `https://www.googleapis.com/auth/drive.metadata.readonly`
3. **Android:** create an OAuth client of type Android with the package name
   and the SHA-1 of each signing key you use (`cd android && ./gradlew
   signingReport`).
4. **iOS:** create an OAuth client of type iOS with the bundle ID, and enter its
   ID in `ios/Flutter/GoogleSignIn.xcconfig`. The iOS app can't sign in without
   it.

If sign-in on Android closes right after you pick an account, the package name or
SHA-1 usually doesn't match. Android reports this as if you had cancelled.

## Web version

`web` contains everything that the web version needs. To try it out:

```sh
flutter run -d chrome --web-hostname localhost --web-port 7357
```

To put it on GitHub Pages:

1. In Google Cloud, open the **web** client whose ID is in `lib/config.dart`, and
   add these **Authorized JavaScript origins**: `http://localhost`,
   `http://localhost:7357` and `https://<user>.github.io`, without the name of
   the repository.
2. Push this folder as the root of a GitHub repository.
3. In the repository, choose **Settings > Pages > Source > GitHub Actions**.
4. Choose **Actions > Deploy web version > Run workflow**. The app is then at
   `https://<user>.github.io/<repository>/`.

Anyone can open that page, but they only see spreadsheets that their own Google
account can access.

Signing in opens a window, so the browser must allow pop-ups for the page. Google
gives web pages access for one hour. After that, and whenever the page is loaded
again, the user has to sign in again. Items that couldn't be saved because of that
are offered again after signing in, unless the page has been closed.

## The spreadsheet

The app lists spreadsheets with かけいぼ in their name and a table called `data`.
Each needs these tables (**Format > Convert to table**), with these table and
column names. Order and extra columns don't matter. "新しいかけいぼの作成" in the menu creates one.

| Table            | Columns                                  |
| ---------------- | ---------------------------------------- |
| `data`           | 日付, 内容, 大項目, 小項目, 金額, 支払方法 |
| `categories`     | 大項目, 小項目                           |
| `paymentmethods` | 支払方法                                 |

Names and tag colors need the following as well. If they are missing, the app
offers to add them the first time you add a name or change a color:

| Table     | Columns                    |
| --------- | -------------------------- |
| `data`    | an additional column 名前  |
| `members` | 名前                       |
| `colors`  | 種類, 大項目, 名前, 色     |

- メモ in `data` holds a one-line note about an item. If the column is missing, the
  app adds it to the right of the table the first time a memo is saved.
- 金額 is negative for expenses and positive for income. The app formats it as
  `#,##0` whenever it adds or edits an item.
- 色 holds colors such as `#1E88E5`. In the sheet you can enter any color, not
  just those the app offers. Items are shown on a card in the color of their
  category, which its subcategories share. 種類 is 大項目, 支払方法 or 名前. Rows
  with 小項目 are from an earlier version and can be deleted.
- The app keeps `data` sorted by date. It sorts the table when it loads the
  spreadsheet and finds rows out of order, and turns dates stored as text into
  real dates while doing so. Rows without a readable date go to the end.
- In spreadsheets created by the app, all sheets are hidden except the one with
  `data` and the summary. Show one with **View > Hidden sheets**. The app never
  hides sheets that already exist.
- In `data`, 大項目, 小項目, 支払方法 and 名前 are dropdowns. The app fills them
  from the other tables each time it loads the spreadsheet, so names entered in
  the sheet show up after the app has loaded it. A column stays plain text while
  there is nothing to choose from. 小項目 offers the subcategories of all
  categories. Dropdowns that take their options from a range are left alone.

## Changing the order

All rows of a category move together in the `categories` table.

To reorder the items of a day, hold one and drag it. Their rows in `data` swap
places, including the values in columns of your own. Formulas in rows that move
are replaced by their current values.

Drag the handle on the right of a category, payment method or name in its edit
screen. For subcategories, tap a category and choose 小項目を並べ替え. The order is that of the rows in the sheet, so it applies to everyone.
If you added columns of your own to those tables, their values move along, but
formulas in them are replaced by their current values.

## Summary

Pull up the panel at the bottom of the screen, or tap it, to see the income and
expenses of the month by category, subcategory and member. It covers all items,
including those switched off in the menu.

Spreadsheets created by the app also have a sheet 集計 with a pivot table of the
same sums: categories and subcategories in rows, months and members in columns.
It reads the hidden sheet 集計用データ, whose formulas add the position of each
category, so that the rows follow the order in the app. The app reads neither of
the two sheets, so you can change or delete them. Spreadsheets created by earlier
versions keep the pivot table they have.

## Showing and hiding items

In the menu, categories, payment methods and names can each be switched off. An
item is shown only if its category, payment method and name are all switched on.
A blank value counts as switched on. The choices last until the app is closed or
another spreadsheet is opened.

## Sharing with others

1. In the menu, tap ほかの人と共有. The spreadsheet opens in Google Sheets.
2. Share it there, with editor access.
3. The other person signs in to the app with their own Google account and picks
   the spreadsheet in the menu.
4. In 名前の編集, add a name for each person. Each device asks once whose it is,
   and uses that name for new items.

While the OAuth consent screen is in testing, everyone who signs in must be added
as a test user in Google Cloud.

Changes by others appear after a refresh (更新 in the menu), after saving something, or when the app
is reopened after more than a minute. They don't appear live.

## How saving works

The app shows a change at once and saves it in the background. Each change reads
the sheet, is written as one batch, and is read back. Changes are saved one after
another, in the order in which they were made. The bar at the top moves while the
app is saving or loading.

If a row was changed in the sheet since the app read it, the app refuses to
overwrite it. A change that can't be saved is taken back. If it was a new or
edited item, a banner offers to try again with what was entered.

Changes that are still being saved are only in memory, so they are lost if the app
is closed before the bar stops. Nothing can be saved offline.

## Code style

The code follows [Effective Dart](https://dart.dev/effective-dart). Run `dart format .`
and `flutter analyze` before committing; `analysis_options.yaml` enables the lint
rules for it.

## App icon

The original is `design/app_icon.svg`. The icons in `android/app/src/main/res`
and `ios/Runner/Assets.xcassets` are made from it, so replace them all if it
changes.

## Structure

- `lib/data`: Google sign-in, Drive and Sheets access, and data types
- `lib/state`: the app's state, `KakeiboController`
- `lib/ui`: screens and widgets
- `test`: tests, which run against an in-memory Google Sheets (`fake_google.dart`)

## Moving to material_ui

`package:flutter/material.dart` is deprecated since Flutter 3.47, but the app
still uses it so that it also builds with slightly older versions. To move on, see
the migration steps of the `material_ui` package, and update `google_fonts` to 9.
