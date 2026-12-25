# Contributing to Aurora

Aurora is meant to be changed. This guide covers how the code is arranged, how to add a feature, and the few rules that keep the project healthy.

## How the code is arranged

Aurora has two main parts, and a widget.

- **`Packages/AuroraCore`** holds everything that needs no screen: models, the clients that read the feeds, and the logic behind each tile (sorting rides, grouping events into days, deciding when it is night). It builds on Linux as well as on Apple platforms, so its tests run anywhere.
- **`App`** is the SwiftUI app. It turns AuroraCore's models into screens and talks to the parts of iPadOS that AuroraCore cannot, such as the calendar.
- **`AuroraWidgets`** is the starred waits widget, an extension that runs on its own while the app is closed. What it has in common with the app is in **`Shared`**, which is built into both, so code there can't use anything an extension may not, such as `UIApplication.shared`. The two leave files for each other in the folder `Shared/SharedFolder.swift` finds.

When you add behavior, put the logic in AuroraCore with a test and keep the view thin. A rule such as "rides that are down sort below rides that are running" belongs in AuroraCore. How a row looks belongs in the app.

## Adding a tile

Every feature is a module: a tile on the home board, a full screen behind it, and optionally a page in Settings. Adding one takes two steps.

**1. Create the module.** Add a folder under `App/Modules` with a class that conforms to `HubModule`:

```swift
import AuroraCore
import SwiftUI

@MainActor
final class CountdownModule: HubModule {
    let id = "countdown"            // written to saved settings, so never change it
    let title = "Countdown"
    let symbol = "hourglass"        // an SF Symbol name
    let tint = PaletteColor.sunshine

    init(hub: HubModel) {}

    func tile() -> AnyView { AnyView(CountdownTile()) }
    func detail() -> AnyView { AnyView(CountdownTile()) }
}

struct CountdownTile: View {
    var body: some View {
        Text("12 days to go")
            .font(.largeTitle.weight(.heavy))
    }
}
```

**2. Register it.** Add one line to `ModuleRegistry.makeModules(hub:)` in `App/Hub/HubModule.swift`:

```swift
CountdownModule(hub: hub),
```

Then add its `id` to `ModuleRegistry.ids` just above, in the same place in the list. Siri reads that list to know which tiles are switched on while the app is closed.

That is all. Xcode picks up new files in `App` on its own. The home board, the tile list in Settings, and each family's saved arrangement include the new module automatically: on a board the family arranged themselves, a new tile takes half of the roomiest tile's place.

For a module that loads data, read `App/Modules/Parks`. It shows the pattern the built-in modules share:

- A store class marked `@Observable` holds the data. Views read it and redraw when it changes.
- `start()` and `stop()` run a `RefreshLoop`, which refreshes on a timer, backs off after failures, and pauses while the app is off screen.
- Settings are read from `hub.settings` and changed through `hub.update { ... }`, which saves them.
- `settingsPane()` returns the module's page in Settings.

A module can also take part in the rest of the hub, through optional members of `HubModule`:

- `boardWeight` says how much height the tile wants beside others in its column, and how tall it starts in the list a phone shows. Small tiles use the default of 1; the calendar uses 2. It applies until the family arranges the board themselves. The arrangement is a tree of splits, `BoardNode` in AuroraCore, which also works out where a dragged tile lands and how far a bar can move; `App/Hub/BoardCanvas.swift` draws it and follows the finger.
- `notices(at:)` puts news that cannot wait across the top of the home board, as the weather tile does for a tornado warning and the parks tile does on a park day. Give each notice the `noticeCard` shape, and return none when there is nothing to say. The board asks every minute, so what has ended comes down by itself. On an iPad on its side two notices share a row, so each has to read well at half the board's width.
- `ambient()` adds a line to the photo frame, as the meals tile does with tonight's dinner.

Modules that show calendar events get them from `hub.calendarService`, which the Calendar, Countdowns and Meals tiles share; see `App/Modules/Meals` for a small example.

A module's own options need a home in `HubSettings` (in AuroraCore). Give every new field a default in `init(from:)`, as the existing fields have, so settings files saved by older versions still load.

## Adding a Siri question

Siri questions live in `App/Siri`. Write the sentence Siri speaks as a function in `SpokenAnswers` (in AuroraCore), with a test, then add an `AppIntent` that calls it and a phrase in `AuroraShortcuts`. Every phrase must contain `\(.applicationName)`. Siri can ask while Aurora is closed, so read data fresh through `SiriData` rather than from the running app. An app can have ten shortcuts at most, and Aurora has ten, so a new question needs to take the place of one of them or become another phrase of one.

## Adding to the morning briefing

The briefing's words come from `SpokenAnswers.briefing` in AuroraCore, which reads a `Briefing`: one optional part per tile. `App/Briefing/BriefingComposer.swift` fills it from the tiles that are switched on, and `SiriData.briefingAnswer` fills it from fresh data when Siri asks. To have a tile take part, add a part to `Briefing` and its sentence to `SpokenAnswers.briefing`, with a test, then fill it in both places.

## Adding a theme

Themes live in `App/Theme/Theme.swift`. Define another `AuroraTheme` with its sky and light colors and add it to `AuroraTheme.all`. It then appears in Settings.

## How Aurora looks

Aurora aims to be simple and colorful: frosted glass over a moving sky, with each tile in its own color. A few shared pieces in `App/Theme/Theme.swift` keep it that way, so use them rather than styling from scratch.

- **`hubCard()`** is the frosted panel under every tile and screen section. On the home board each tile passes its module's color (`hubCard(tint:)`), which washes the card with that color from its top-left corner. Inside a module's screen, cards take on a lighter wash of the module's color by themselves.
- **`PaletteColor.ink`** is a palette color for text and symbols. It is deeper on light themes and lighter on dark ones, so it reads on every card. Use it, or `.ink(color)` for any other color, instead of `Color(PaletteColor.coral)` whenever the color is on text. The plain palette colors are for fills, such as chips, pills and bars.
- **`IconChip`** draws a symbol on a rounded square of color, as on the tiles and in Settings. **`SettingsLabel`** puts one beside a row title in Settings.
- **`SectionTitle`** heads a section inside a screen, with its symbol in the screen's color.
- **`FreshnessLabel`** says when data last arrived. On a tile, pass `quietFor:` so it only speaks up when the data is old or something went wrong.
- **`TileRows`** holds a tile's rows, and draws them tighter when they don't all fit. A tile can be a third of its usual height while notices are up, so check a new one at about 50 points of content.
- **`FactLine`** joins short facts with dots so they wrap between facts, and **`FactsThatFit`** keeps to one line by leaving the last ones out.
- **Larger text.** A screen that scrolls follows the text size all the way up, so let words wrap there rather than cutting them off, and use `ViewThatFits` to put one thing under another when they no longer fit side by side. A part whose size is fixed, such as the board, a month's days or a row of hours, takes `capsTextSize()`, which stops its text at the largest of the ordinary sizes. On a phone at the accessibility sizes words need the whole width: the environment's `stacksForText` says when, and **`BadgeRow`** goes by it to put a badge above its words instead of beside them. A number someone may have to dial or read out stays on one line and shrinks instead.
- **Buttons.** The app's tint is `PaletteColor.grape.ink`, which reads as text. A filled button takes `prominentButtonStyle()`, and a button in the title bar of a screen with the sky behind it takes `skyBarButton()`, since no one color reads over every part of the sky.

How strong each color's wash can be, and how deep or light its ink must be, is worked out in AuroraCore (`ReadableColor.swift`) from the contrast rules for readable text, and tested there. A new palette color gets readable shades without any tuning.

## Ground rules

- **Run the tests** before you open a pull request: `swift test --package-path Packages/AuroraCore` for the logic, and Command-U in Xcode for the smoke test that opens every screen. If you add a screen, add a visit to it in `AppUITests/SmokeTests.swift`.
- **The smoke test on GitHub runs when it is asked for.** It takes about 40 minutes to open every screen on both devices, so it does not run on every push. It runs for pushes to main, from the Actions tab, and for a push to another branch whose commit message asks for it. The comment at the top of `.github/workflows/ui-smoke.yml` lists what a commit message can ask for: one device, an Intel Mac, only some of the tests, or a trace of a screen that stops responding. Command-U on your own Mac is quicker.
- **Be a good guest of the feeds.** They are free community services. Do not refresh faster than the existing modules do (two minutes for waits, fifteen for weather, and a quarter of an hour for the widget), and keep the backoff after failures. The rain radar fetches each map tile once and keeps it, because RainViewer's free service allows about a hundred requests a minute; keep it that way. Queue-Times' crowd calendar is read from its web pages, so be gentlest of all with it: twice a day at most, one page at a time, and always credited with a link.
- **No secrets in the repository.** Aurora needs no API keys. Signing details belong in `Config/Local.xcconfig`, which git ignores.
- **Original artwork only.** Do not add logos, characters, fonts or imagery that belong to Disney, Universal or anyone else. Park and ride names appear as plain text, to identify them.
- **Use `.subdued` for secondary text, not `.secondary`.** On a card, `.secondary` disappears inside a scroll view. `SubduedStyle` in `App/Theme/Theme.swift` explains why.
- **Keep it readable from across the room.** Large type, strong contrast, and touch targets a child can hit. Never rely on color alone: pair it with a number, a word or an icon.
- **Fit a phone as well as an iPad.** Aurora runs on both, and on an iPad in a narrow window. Read `horizontalSizeClass` for layout (`.compact` is a phone or a narrow window), use `adaptivePadding()` for a screen's margins, and avoid fixed widths that won't fit 350 points. Keep wall-display behaviors behind `hub.isPhone`.
- **Respect privacy.** No analytics, no accounts, and nothing about a family leaves their devices. The one exception is their own iCloud, for the settings backup and for what their devices share, and they can switch off either.
- **Decide what a new setting belongs to.** Most settings belong to the device they are made on. The family, the parks, the starred rides and the ride alerts belong to the family, and are the same on all their devices: `SharedSetup` in AuroraCore holds those, with the rules for putting two devices' copies together. An older version takes up what it can read and writes nothing until it is updated, so a new color or another kind of alert needs no more than that. Raise `DeviceSharing.formatVersion` only for a change that older versions would misread.
- **Keep the emergency page in reach.** It is never dimmed, closed, or covered by the photo frame or the briefing, and it should read clearly from arm's length in every theme.

## Regenerating the Xcode project

You rarely need to. `Aurora.xcodeproj` points at the `App`, `Shared` and `AuroraWidgets` folders as a whole, so adding and removing files does not change it. To change the project's structure (a new target, a new package), edit `scripts/generate_project.rb` and run it:

```sh
gem install xcodeproj
ruby scripts/generate_project.rb
```

Build settings are plain text in `Config`: `Aurora.xcconfig` for the app, `AuroraWidgets.xcconfig` for the widget, and `Shared.xcconfig` for what both need.
