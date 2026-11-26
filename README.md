# Aurora

A colorful family hub for the iPad. Aurora turns an iPad on a stand or a wall into an always-on board that shows the family's calendar, the weather, and live theme-park waits.

Aurora is open source so that other families can run it and reshape it. Version 0.1 is a first build. Its logic is covered by unit tests, and every screen is opened in an iPad simulator on each change to the main branch, but it has not yet been tuned on a real iPad. Expect rough edges, and please report them.

![The home board in landscape, with a made-up family's calendar, the Orlando weather and live ride waits](docs/home-landscape.jpg)

<img src="docs/home-portrait.jpg" alt="The home board in portrait" width="360">

The screenshots show demo mode: a made-up family, with live weather and waits.

## What it does

- **Home board.** A clock, the date, and one tile per feature, on a slowly shifting northern-lights sky.
- **Calendar.** Week, month and agenda views of the calendars already on the iPad, so Google, iCloud and Outlook all work. Each family member has a color and an emoji, and their events take on that color. Tap to add or change an event.
- **Parks.** Live ride waits and today's hours. It starts with the Walt Disney World and Universal Orlando parks, and can follow any park the feed covers. Star rides to pin them to the home board.
- **Weather.** Current conditions, the next hours and the week ahead for the places you save, with a tip for the day when one applies.
- **Hub mode.** Keeps the screen awake, dims it at night, and returns to the home board when nobody is using it.
- **Yours to shape.** Switch tiles on and off, reorder them, pick a theme, choose units and a 12 or 24 hour clock.

Aurora has no accounts, no server and no analytics. Settings stay on the iPad.

## Run it on your iPad

You need:

- A Mac with Xcode 16 or later.
- An iPad on iPadOS 17 or later.
- An Apple ID. With a free one, the app runs for 7 days before it must be installed again. With the paid Apple Developer Program, it runs for a year.

Steps:

1. Clone this repository and open `Aurora.xcodeproj`.
2. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig`. Fill in your Apple team ID and a bundle prefix of your own, such as `com.yourname`. Git ignores this file, so your details stay on your Mac.
3. Connect the iPad, choose it as the run destination, and press Run. To try it without an iPad, choose an iPad simulator instead.

To see a full board before setting anything up, launch with the demo family: in Xcode choose Product → Scheme → Edit Scheme, select Run, and add `-AuroraDemo YES` under Arguments Passed On Launch. Demo mode uses made-up events and its own throwaway settings. Weather and waits stay live.

## Set up the hub

1. **Calendar.** On the iPad, add your calendar account in Settings → Calendar → Accounts (from iPadOS 18, Settings → Apps → Calendar → Calendar Accounts). Switching on Calendars alone is enough. Then open Aurora and tap **Connect Calendar** on the calendar tile.
   Shared Google calendars only reach the iPad once you tick them at `calendar.google.com/calendar/syncselect`.
2. **Family.** Tap the gear, then **Family**. Add each person, pick their color and emoji, and link their calendars.
3. **Parks.** Open the parks tile and star the rides your family cares about. To follow other parks, tap the gear, then **Parks**.
4. **Weather.** Tap the gear, then **Weather**, and add your town. The first place in the list is the one on the home board.
5. **On the wall.** Keep the iPad plugged in. To stop anyone leaving the app, turn on Guided Access in the iPad's Settings under Accessibility, then triple-click the top button while Aurora is open.

## Where the data comes from

| Data | Source | Notes |
|---|---|---|
| Ride waits and park hours | [ThemeParks.wiki](https://themeparks.wiki) | A free community project. The numbers are unofficial, and can lag or be wrong. |
| Weather | [Open-Meteo](https://open-meteo.com) | Free for non-commercial use, licensed CC BY 4.0. No key needed. |
| Calendar | The calendars on the iPad | Read through EventKit. Events never leave the device. |

Aurora is not affiliated with, endorsed by, or sponsored by The Walt Disney Company, Universal Destinations & Experiences, or any park operator. Park and attraction names belong to their owners and appear only to identify them.

## Project layout

| Path | Contents |
|---|---|
| `App/` | The iPad app, written in SwiftUI. Each feature lives in its own folder under `App/Modules`. |
| `AppUITests/` | A smoke test that launches the app with the demo family and opens every screen. |
| `Packages/AuroraCore/` | Models, feed clients and logic with no user interface. It builds on macOS, iOS and Linux, and holds the unit tests. |
| `Config/` | Build settings as text. `Local.xcconfig` holds your signing details and is not committed. |
| `scripts/` | Scripts that generate the Xcode project and the app icon. |

## Working on Aurora

Run the tests:

```sh
swift test --package-path Packages/AuroraCore
```

Check the live feeds from a terminal:

```sh
swift run --package-path Packages/AuroraCore aurora waits "Magic Kingdom"
swift run --package-path Packages/AuroraCore aurora hours
swift run --package-path Packages/AuroraCore aurora weather Orlando
```

Open every screen in a simulator (press Command-U in Xcode, or):

```sh
xcodebuild test -project Aurora.xcodeproj -scheme Aurora -destination 'platform=iOS Simulator,name=iPad (A16)'
```

Use the name of any iPad simulator you have installed.

On GitHub, every push builds the app and runs the unit tests. The simulator smoke test runs on pushes to `main`; to run it on another branch, open the Actions tab, choose **UI smoke test**, then **Run workflow**. Each run uploads a screenshot of every screen.

To add a tile of your own, see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT. See [LICENSE](LICENSE).
