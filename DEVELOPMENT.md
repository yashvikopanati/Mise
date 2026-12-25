# How Mise was built

Built in December 2026 with Claude Code. The code was written before this repo existed, so the steps below are a written record and not separate commits.

## Timeline

1. **The idea.** ReciMe mixed with FDL: save recipes from food videos, search them by macros, build a grocery list, and track calories in the same place.
2. **Web version.** Recipe library, macro sliders, filters for dish, cuisine and ingredient, weekly picks, groceries and an AI calorie log.
3. **PDF books and several recipes at once.** One book or video can hold many recipes, so the app lists what it found and lets you choose. After an import of over a hundred recipes was cut off partway, imports were made resumable.
4. **Look and name.** Named Mise, from *mise en place*: everything in its place. Black with white writing, the Figtree font, tabs at the bottom.
5. **More features.** Barcode scanner with product-based portions, profile page, TDEE calculator, opening animation, step-by-step setup, meal categories, and recipes made from your own photo.
6. **iPhone app, stage 1.** The same page inside a native app, with storage on the phone, a native barcode scanner and no AI.
7. **iPhone app, stage 2.** AI added, using the owner's own Claude key. The app also tries to write down what is said in a video, using speech recognition on the phone.
8. **New logo.** The pan and egg became an m that is also a fork.
9. **Clean start.** The starter recipes were removed and the app was installed on a real iPhone.
10. **Habits, links and fiber.** The log gained a week and month calendar, a streak for days within 10% of the calorie goal, and a water log. The iPhone app gained timed reminders and recipes from a pasted link. Fiber joined the macros, estimated from the ingredients when a recipe doesn't state it.
11. **Calculators, cup and badges.** Profile gained a macro calculator with six body goals, including body recomp, a water calculator and a bottle size. The log shows water as a cup that fills one bottle at a time. Streaks appear as badges under the name, and changing the calorie goal no longer affects past days.
12. **Notifications page.** Profile gained a Notifications tab: a time for each meal, different times on any weekday, water nudges from every 30 minutes to every 4 hours, a weekly meal prep day and an end of day check. Tapping one opens the right place. Drinks joined the recipe categories, and all of them now fit on a phone screen.
13. **Favorites.** A star on each recipe picture replaces the Favorite button, and Favorites is now a category next to Breakfast, Lunch and Dinner.
14. **Select.** A Select button on the Recipes page deletes several recipes at once, after one confirmation.

## How the iPhone app works

`index.html` is the source for both versions. `tools/make_web.py` turns it into the copy inside the app. Every change it makes must match exactly one place, so it stops with an error if the page has changed underneath it.

```bash
cd "Mise iPhone app"
python3 tools/make_web.py ../index.html
```

Edit `index.html` or `make_web.py`, never `Mise/Web/index.html`, which is generated.

| File | Job |
|---|---|
| `Mise/MiseApp.swift` | Starts the app |
| `Mise/WebScreen.swift` | Shows the page and passes messages between it and Swift |
| `Mise/Web/native.js` | Stands in for the claude.ai features the page expects: data, pictures and AI |
| `Mise/Store.swift` | Saves each item as a small file on the phone |
| `Mise/BarcodeScanner.swift` | Camera scanning, and product lookup in Open Food Facts |
| `Mise/Claude.swift` | Keeps the key in the Keychain and streams answers from the Claude API |
| `Mise/PageReader.swift` | Opens a recipe link in a private hidden page and takes out the recipe, text and photo |
| `Mise/Reminders.swift` | Schedules reminders on the phone |
| `Mise/Listener.swift` | Turns speech in a video into text on the phone |
| `tools/logo.svg` | The logo |

## What has been tested

- In the simulator, with a stand-in for Claude: every kind of import, meal estimates, label photos, web lookup for barcodes, asking about a recipe, pausing and resuming, and error messages.
- In the simulator: calendar, streak, water, a reminder arriving on time and opening the log, a real recipe page, a YouTube description, a TikTok link that doesn't exist, and fiber on old and new recipes.
- In the simulator: the macro and water calculators, setup with the new goals, the cup filling and undoing, the badges, and streaks surviving a goal change.
- In the simulator: the queue of waiting notifications, a meal prep one and a water one arriving on time, and taps opening the recipes and the cup.
- On a real iPhone: installing and opening the app.
- Not confirmed: speech recognition, which does not run in the simulator, a working TikTok link, Instagram links, and fiber from a barcode.
