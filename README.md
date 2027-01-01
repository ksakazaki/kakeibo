# kakeibo

A household budgeting app for Android, iOS and the web, called かけいぼ on the
device. All data lives in a Google Sheets spreadsheet, which can be shared with
others. The app keeps no copy of its own. The only thing stored on the device is
the name of the person who uses it.

## Setup

### 1. Generate the platform files

This project contains only the Android and iOS files that differ from Flutter's
defaults. In the project folder, run:

```sh
flutter create --platforms=android,ios --org com.example .
flutter pub get
flutter analyze
flutter test
```

`flutter create` keeps files that already exist. If your Google Cloud project is
registered for another package name, replace `com.example` so that
`<org>.kakeibo` matches it.

### 2. Google Cloud

In the project that owns the web client ID in `lib/config.dart`:

1. Enable the **Google Sheets API** and the **Google Drive API**.
2. On the OAuth consent screen, add these scopes:
   - `https://www.googleapis.com/auth/spreadsheets`
   - `https://www.googleapis.com/auth/drive.metadata.readonly`
3. While the app is in testing, add everyone who signs in as a test user,
   including yourself. Others get "Error 403: access_denied".
4. **Android:** create an OAuth client of type Android with the package name
   and the SHA-1 of each signing key you use (`cd android && ./gradlew
   signingReport`).
5. **iOS:** create an OAuth client of type iOS with the bundle ID, and enter its
   ID in `ios/Flutter/GoogleSignIn.xcconfig`. The iOS app can't sign in without
   it.
6. **Web:** see below.

If sign-in on Android closes right after you pick an account, the package name or
SHA-1 usually doesn't match. Android reports this as if you had cancelled.

## Web version

In Google Cloud, open the **web** client whose ID is in `lib/config.dart`, and
add these **Authorized JavaScript origins**:

- `http://localhost` and `http://localhost:7357`, to try it out
- `https://<user>.github.io`, without the name of the repository, for GitHub
  Pages

To try it out:

```sh
flutter run -d chrome --web-hostname localhost --web-port 7357
```

To put it on GitHub Pages:

1. Push this folder as the root of a GitHub repository.
2. In the repository, choose **Settings > Pages > Source > GitHub Actions**.
3. Choose **Actions > Deploy web version > Run workflow**. The app is then at
   `https://<user>.github.io/<repository>/`.

Anyone can open that page, but they only see spreadsheets that their own Google
account can access.

Signing in opens a window, so the browser must allow pop-ups for the page. Google
gives web pages access for one hour. After that, and whenever the page is loaded
again, the user has to sign in again. Items that couldn't be saved because of
that are offered again after signing in, unless the page has been closed.

## The spreadsheet

新しいかけいぼの作成 in the menu creates a spreadsheet with everything that the
app needs. The app lists all spreadsheets that have かけいぼ in their name and a
table called `data`.

To set one up by hand, add these tables (**Format > Convert to table**). All
tables and columns are required, with exactly these names. Their order doesn't
matter, and you can add columns of your own.

| Table            | Columns                                                  |
| ---------------- | -------------------------------------------------------- |
| `data`           | 日付, 内容, 大項目, 小項目, 金額, 支払方法, 名前, メモ   |
| `categories`     | 大項目, 小項目, 色                                       |
| `paymentmethods` | 支払方法, 色                                             |
| `members`        | 名前, 色                                                 |

- 金額 is negative for expenses and positive for income. The app formats it as
  `#,##0` whenever it adds or edits an item.
- 名前 in `data` is the person who paid, and メモ is a one-line note.
- `categories` has a row for each subcategory. A category without subcategories
  has a row with a blank 小項目.
- 色 holds a color such as `#1E88E5`, or is blank for the default color. In the
  sheet you can enter any color, not just those the app offers. Items are shown
  on a card in the color of their category. If a category has several rows, the
  first one with a color counts.
- The app keeps `data` sorted by date. It sorts the table when it loads the
  spreadsheet and finds rows out of order, and turns dates stored as text into
  real dates while doing so. Rows without a readable date go to the end.
- In `data`, 大項目, 小項目, 支払方法 and 名前 are dropdowns. The app fills them
  from the other tables each time it loads the spreadsheet. A column stays plain
  text while there is nothing to choose from. 小項目 offers the subcategories of
  all categories. Dropdowns that take their options from a range are left alone.
- In spreadsheets created by the app, all sheets are hidden except the one with
  `data` and the summary. Show one with **View > Hidden sheets**.

## Adding items

While you enter the description, the app suggests past items and fills in the
rest from the one you pick. If a payment recurs with the same amount, it is
offered both with and without that amount. The amount can be a calculation, such
as `1,200×3+500`, whose result is rounded to whole yen. 続けて追加 saves an item and starts the
next one with the same date and name.

## Changing the order

The order is that of the rows in the sheet, so it applies to everyone.

- **Items of a day:** hold an item and drag it.
- **Categories, payment methods and names:** drag the handle on the right in
  their edit screen. The subcategories of a category move along with it.
- **Subcategories:** tap a category in its edit screen and choose
  小項目を並べ替え.

Values in columns of your own move along. Formulas in rows that move are replaced
by their current values.

## Summary

Pull up the panel at the bottom of the screen, or tap it, to see the income and
expenses of the month by category, subcategory and person. It covers all items,
including those switched off in the menu.

Spreadsheets created by the app also have a sheet 集計 with a pivot table of the
same sums: categories and subcategories in rows, months and people in columns.
It reads the hidden sheet 集計用データ, whose formulas add the position of each
category, so that the rows follow the order in the app. The app reads neither of
the two sheets, so you can change or delete them.

## Showing and hiding

- Tap the year at the top to show or hide the months.
- In the menu, categories, payment methods and names can each be switched off.
  An item is shown only if its category, payment method and name are all switched
  on. A blank value counts as switched on. The choices last until the app is
  closed or another spreadsheet is opened.

## Sharing with others

1. In the menu, tap ほかの人と共有. The spreadsheet opens in Google Sheets.
2. Share it there, with editor access.
3. The other person signs in to the app with their own Google account and picks
   the spreadsheet in the menu.
4. In 名前の編集, add a name for each person. Each device asks once whose it is,
   and uses that name for new items.

While the app is open, it looks for changes by others every 30 seconds, and also
when it is reopened after more than a minute. 更新 in the menu does so at once.

## How saving works

The app shows a change at once and saves it in the background. Each change reads
the sheet, is written as one batch, and is read back. Changes are saved one after
another, in the order in which they were made. The bar at the top moves while the
app is saving or loading.

If a row was changed in the sheet since the app read it, the app refuses to
overwrite it. A change that can't be saved is taken back. If it was a new or
edited item, a banner offers to try again with what was entered.

Changes that are still being saved are only in memory, so they are lost if the
app is closed before the bar stops. Nothing can be saved offline.

## Development

- `lib/data`: Google sign-in, Drive and Sheets access, and data types
- `lib/state`: the app's state, `KakeiboController`
- `lib/ui`: screens and widgets
- `test`: tests, which run against an in-memory Google Sheets
  (`fake_google.dart`)
- `lib/config.dart`: the version shown at the bottom of the menu, which has to
  match `pubspec.yaml`, and other constants
- `design/app_icon.svg`: the original of the app icon. The icons in
  `android/app/src/main/res`, `ios/Runner/Assets.xcassets` and `web` are made
  from it, so replace them all if it changes.

The code follows [Effective Dart](https://dart.dev/effective-dart), and
`analysis_options.yaml` enables the lint rules for it. Run `dart format .`,
`flutter analyze` and `flutter test` before committing.
