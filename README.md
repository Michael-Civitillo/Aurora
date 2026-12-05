# Aurora

A colorful family hub for the iPad, with a companion on the iPhone. Aurora turns an iPad on a stand or a wall into an always-on board that shows the family's calendar, the weather, and live theme-park waits, and reads the day aloud each morning. On an iPhone, the same board is a list to scroll, so the family has it in their pocket at the parks.

Aurora is open source so that other families can run it and reshape it. Version 1.0 is the first release. Its logic is covered by unit tests, and a smoke test opens every screen in an iPad simulator and an iPhone simulator on each change to the main branch. It is a young project, so expect some rough edges, and please report them. [CHANGELOG.md](CHANGELOG.md) lists what each version brings.

![The home board in landscape, arranged with the calendar down the left: a made-up family's calendar, live ride waits, the Orlando weather, drive times to the parks, tonight's dinner and a countdown](docs/home-landscape.jpg)

<img src="docs/home-portrait.jpg" alt="The home board in portrait" width="360"> <img src="docs/home-iphone.jpg" alt="The board on an iPhone: the same tiles as a list to scroll, with the calendar first and the weather below it" width="240">

On a day the calendar has a park visit, the plan for that park sits across the top, and the morning briefing reads the day aloud:

<img src="docs/park-day.jpg" alt="The home board on a Magic Kingdom day: a banner across the top with when the park closes, how quiet it should be, the drive, no rain expected and the next show" width="49%"> <img src="docs/briefing.jpg" alt="The morning briefing over the home board, with the words being read aloud and a Stop button" width="49%">

The calendar's family view gives each person a column for the day:

<img src="docs/family-view.jpg" alt="The calendar's family view: columns for Mia, Sam, Mom and Dad, with Mia's pajama day across the top and Sam's soccer practice at 3:30, and a chip for each person above to show only their events" width="720">

The screenshots show demo mode: a made-up family, with live weather and waits.

## What it does

- **Home board.** A clock, the date, and one tile per feature, each washed in its own color, on a slowly shifting northern-lights sky. Touch and hold a tile to arrange the board: drag tiles to new places, and drag the bars between them to make them bigger or smaller. Tiles stay quiet about when they last updated unless the data is old or something went wrong.
- **Calendar.** Family, week, month and agenda views of the calendars already on the iPad, so Google, iCloud and Outlook all work. Each family member has a color and an emoji, and their events take on that color. The family view gives each person a column for the day, so it is clear from across the room who is where. Tap a person on the home board to see only their events, or pick one or more people at the top of the calendar. Tap to add or change an event. Each day says whether the parks should be very quiet, quiet, busy or very busy, from Queue-Times.com's crowd calendar, so a glance at tomorrow says whether it is a good day to go.
- **Parks.** Live ride waits and today's hours. It starts with the Walt Disney World and Universal Orlando parks, and can follow any park the feed covers. Star rides to pin them to the home board. A ride's screen charts its predicted waits for the rest of the day where the park publishes them (Disney's, so far), and its typical waits by the hour, which Aurora learns by noting every wait each quarter hour. Both give a better time to ride when waiting would save real time, so Universal's rides get one too. The Shows tab lists today's parades and fireworks in every park you follow, with the shows of a holiday party or other ticketed event kept apart. The Crowds tab shows each park's crowd level for the next two weeks.
- **Park days.** When the calendar has a park visit, such as "Magic Kingdom day", the board switches to that park: its hours and early entry, how busy it should be, when rain is likely from the park's own forecast, the parades and fireworks, and your rides with the best time to ride each. The evening before, it shows a preview: "Tomorrow: Magic Kingdom. Opens 8:00 AM, rain likely 3:00 PM to 5:00 PM."
- **Traffic.** Live drive times from home to each park you follow, with traffic from Apple Maps. Each drive is green, yellow or red by how much slower than usual it is, and the full screen draws the route. On a park day, the banner and the morning briefing mention the drive.
- **Countdowns.** "12 sleeps until Epic Universe!" Every event in a calendar you choose becomes a countdown, so anyone can add one from their phone.
- **Meals.** Tonight's dinner and the week's plan, from a meals calendar the whole family can edit.
- **Weather.** Current conditions, the next hours and the week ahead for the places you save, with a tip for the day when one applies, and an animated rain radar of the last hour. Severe and extreme National Weather Service warnings, such as a tornado warning, show as a banner across the board (US places only).
- **Photo frame.** When nobody has touched the iPad for a while, photos from an album you choose fill the screen, with the clock, the weather, tonight's dinner and the next countdown on top. At night, a dim clock drifts around the screen instead.
- **Morning briefing.** At a time you choose, Aurora says good morning and reads the day aloud, with the words on screen: the weather and any warning, a park day, what's on the calendar, dinner, and the next countdown.
- **Emergency page.** A red button beside Settings opens what a babysitter needs: the number to call and your address in large type, with your emergency contact beside them for when the sitter can't reach you, parents' and family numbers, each person's allergies and medicines, and your doctors, with Poison Control already listed. Tapping a number shows it large, with a code the sitter's phone can scan to call it. The page never dims or closes on its own.
- **Siri.** Ask "What's happening today in Aurora?", "How long is the drive to Magic Kingdom in Aurora?", "What's the wait for Slinky Dog Dash in Aurora?", "When does Magic Kingdom close in Aurora?", "When are the fireworks at EPCOT in Aurora?", "What's for dinner in Aurora?" or "How many sleeps until Christmas in Aurora?". Settings → Ask Siri lists every question.
- **Hub mode.** Keeps the screen awake, dims it at night, and returns to the home board when nobody is using it.
- **Yours to shape.** Switch tiles on and off, move and resize them, pick a theme, choose units and a 12 or 24 hour clock.
- **On iPhone too.** The tiles stack in a list to scroll, pulled down to refresh. Touch and hold a tile to put the list in order and choose how tall each tile is. Each screen fits a phone and opens as a sheet that a swipe closes, drive times start from wherever the phone is, and on the emergency page a number calls straight from the phone. The parts that make an iPad a wall display stay on the iPad: keeping the screen awake, dimming at night, the photo frame, and reading the briefing aloud by itself. Each device keeps its own settings.

Aurora has no accounts, no server and no analytics. Settings stay on the device.

## Run it on your iPad or iPhone

You need:

- A Mac with Xcode 16 or later.
- An iPad on iPadOS 17 or later, an iPhone on iOS 17 or later, or both.
- An Apple ID. With a free one, the app runs for 7 days before it must be installed again. With the paid Apple Developer Program, it runs for a year.

Steps:

1. Clone this repository and open `Aurora.xcodeproj`.
2. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig`. Fill in your Apple team ID and a bundle prefix of your own, such as `com.yourname`. Git ignores this file, so your details stay on your Mac.
3. Connect the iPad or iPhone, choose it as the run destination, and press Run. To try it without one, choose an iPad or iPhone simulator instead.

To see a full board before setting anything up, launch with the demo family: in Xcode choose Product → Scheme → Edit Scheme, select Run, and add `-AuroraDemo YES` under Arguments Passed On Launch. Demo mode uses made-up events, made-up typical waits and its own throwaway settings. Weather and waits stay live. Add `-AuroraDemoParkDay YES` as well to move the demo family's Magic Kingdom day to today.

## Set up the hub

1. **Calendar.** On the iPad, add your calendar account in Settings → Calendar → Accounts (from iPadOS 18, Settings → Apps → Calendar → Calendar Accounts). Switching on Calendars alone is enough. Then open Aurora and tap **Connect Calendar** on the calendar tile.
   Shared Google calendars only reach the iPad once you tick them at `calendar.google.com/calendar/syncselect`.
2. **Family.** Tap the gear, then **Family**. Add each person. Under their name are the iPad's calendars, listed by account: switch on the ones that hold that person's events, or a whole account at once. Then pick their emoji and color. Their events take on their color, and tapping them on the home board shows only their events.
3. **Emergency page.** Tap the gear, then **Emergency info**. Add your address, an emergency contact, the numbers to call, each person's allergies and medicines, and your doctors. Show a new babysitter the red button beside the gear.
4. **Parks.** Open the parks tile and star the rides your family cares about. To follow other parks, tap the gear, then **Parks**.
5. **Traffic.** Tap **Use This iPad's Location** on the traffic tile, or choose an address instead: tap the gear, then **Traffic**.
6. **Weather.** Tap the gear, then **Weather**, and add your town. The first place in the list is the one on the home board.
7. **Countdowns and meals.** In Google Calendar (or iCloud), make a calendar called Countdowns and one called Meals, and make sure the iPad shows them. Then tap the gear, choose **Countdowns** and **Meals**, and pick each calendar. Add one event per countdown or dinner, from any phone. Start a name with an emoji, such as 🎢 Epic Universe or 🌮 Taco night, to give it a picture. These calendars stay off the Calendar tile.
8. **Park days.** Put the visit on the calendar, named for the park, as an all-day event or one that lasts three hours or more: "Magic Kingdom day", "EPCOT with Grandma", "🎢 Epic Universe". Shorter events, such as a dining reservation, do not count.
9. **Morning briefing.** Tap the gear, then **Morning briefing**, switch on **Read it aloud each morning**, and pick a time. **Play it now** shows what it sounds like.
10. **Photo frame.** Tap the gear, then **Photo frame**, and choose an album. A shared iCloud album lets anyone add photos from their iPhone.
11. **Arrange the board.** Touch and hold any tile, or tap the gear, then **Home board and look**, then **Arrange the board**. Drag a tile onto the middle of another and the two trade places. Drag it onto one side of another and it takes that half. Drag it to the edge of the board and it runs along that whole side. Drag the bars between tiles to resize them. Landscape and portrait each keep their own layout, **Reset** puts everything back, and **Lock the layout** stops little hands from moving things.
12. **On the wall.** Keep the iPad plugged in. To stop anyone leaving the app, turn on Guided Access in the iPad's Settings under Accessibility, then triple-click the top button while Aurora is open.

## Where the data comes from

| Data | Source | Notes |
|---|---|---|
| Ride waits, park hours and show times | [ThemeParks.wiki](https://themeparks.wiki) | A free community project. The numbers are unofficial, and can lag or be wrong. Show times cover today only: Disney lists the whole day, and Universal posts its times in the morning. |
| Weather | [Open-Meteo](https://open-meteo.com) | Free for non-commercial use, licensed CC BY 4.0. No key needed. On a park day, also the forecast at the park. |
| Weather warnings | [National Weather Service](https://www.weather.gov/documentation/services-web-api) | Free and public, for the United States and its territories. |
| Drive times | Apple Maps, through MapKit | Live traffic. The start of each drive, this iPad's location or an address you choose, goes only to Apple Maps. |
| Rain radar | [RainViewer](https://www.rainviewer.com/api.html) | Free for personal and educational use, with credit. The free maps cover the last two hours and stop at a regional zoom, so Aurora enlarges them for closer views. |
| Crowd levels | [Queue-Times.com](https://queue-times.com) crowd calendar | Predictions from past waits, opening hours and weather, from 0% (the quietest day it has measured at a park) to 100% (the busiest). The calendar is not part of Queue-Times' API, so Aurora reads its web pages: each followed park's month, twice a day at most, one page a second apart, with the site credited and linked wherever the levels show. For days or parks it doesn't cover, Aurora makes its own estimate from park hours, party nights and Disney's Lightning Lane prices (ThemeParks.wiki), holidays and the day of the week. |
| Typical waits | Learned on the iPad from the ride waits | About a kilobyte per ride, kept on the iPad. Settings → Parks can switch learning off or forget what was learned. |
| Photos | The Photos library on the iPad | Read only, from the album you choose. Photos never leave the device. |
| Calendar | The calendars on the iPad | Read through EventKit. Events never leave the device. |
| Emergency info | What you type in Settings | Kept in Aurora's settings file on the iPad and never sent anywhere. Anyone at the iPad can see it. |

Aurora is not affiliated with, endorsed by, or sponsored by The Walt Disney Company, Universal Destinations & Experiences, or any park operator. Park and attraction names belong to their owners and appear only to identify them.

## Project layout

| Path | Contents |
|---|---|
| `App/` | The app for iPad and iPhone, written in SwiftUI. Each feature lives in its own folder under `App/Modules`. |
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
swift run --package-path Packages/AuroraCore aurora shows "Magic Kingdom"
swift run --package-path Packages/AuroraCore aurora crowds "Magic Kingdom"
swift run --package-path Packages/AuroraCore aurora weather Orlando
swift run --package-path Packages/AuroraCore aurora alerts Orlando
```

Open every screen in a simulator (press Command-U in Xcode, or):

```sh
xcodebuild test -project Aurora.xcodeproj -scheme Aurora -destination 'platform=iOS Simulator,name=iPad (A16)'
```

Use the name of any iPad simulator you have installed. On an iPhone simulator, the iPad tests skip themselves and `testPhoneScreensOpen` runs instead.

On GitHub, every push builds the app and runs the unit tests. The simulator smoke test runs on pushes to `main`; to run it on another branch, open the Actions tab, choose **UI smoke test**, then **Run workflow**. Each run uploads a screenshot of every screen.

To add a tile of your own, see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT. See [LICENSE](LICENSE).
