<img src="Mise%20logo.png" width="96" alt="Mise logo: a letter m that is also a fork">

# Mise

A recipe and macro app for iPhone. It turns cooking videos and recipe books into recipes you can search, plan, shop for and log.

## What it does

- **Add recipes** from videos, screenshots, PDF recipe books, pasted captions or a link (iPhone only), including several recipes from one video or book. Or take a picture of your own dish.
- **Find them** by calories and macros, including fiber, dish, cuisine, meal or ingredient.
- **Plan the week** and get one combined grocery list.
- **Log food** by barcode, by describing it, or with a photo. Portions follow the product: slices, bars, cans.
- **Keep a streak** with a calorie calendar, a cup that fills as you drink, and badges on your profile.
- **Get notifications** for each meal, water and your meal prep day, at times you choose (iPhone only).
- **Profile** with weight tracking, goals, and TDEE, macro and water calculators.

Barcode lookup, writing your own recipes, planning, groceries and logging by hand work without AI. The rest uses Claude.

## Two versions

| | Where it runs | Code |
|---|---|---|
| Web | A private claude.ai artifact | `index.html` |
| iPhone | A SwiftUI app that shows the same page and adds native features | `Mise iPhone app/` |

## Run it on an iPhone

1. Open `Mise iPhone app/Mise.xcodeproj` in Xcode.
2. Under **Signing & Capabilities**, choose your Team. If Xcode says the bundle identifier is taken, change it to one of your own.
3. Plug in an iPhone (iOS 17 or later), choose it at the top and press **▶**.

With a free Apple account the app has to be reinstalled this way every 7 days. Saved data stays as long as the app isn't deleted.

## Turn on the AI

In the app, go to **Profile → Connect Claude** and paste a key from [platform.claude.com](https://platform.claude.com/settings/keys). The key is stored in the iPhone's Keychain. Never put a key in this repo.

## How it was made

See [DEVELOPMENT.md](DEVELOPMENT.md).
