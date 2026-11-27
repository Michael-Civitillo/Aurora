# Contributing to Aurora

Aurora is meant to be changed. This guide covers how the code is arranged, how to add a feature, and the few rules that keep the project healthy.

## How the code is arranged

Aurora has two parts.

- **`Packages/AuroraCore`** holds everything that needs no screen: models, the clients that read the feeds, and the logic behind each tile (sorting rides, grouping events into days, deciding when it is night). It builds on Linux as well as on Apple platforms, so its tests run anywhere.
- **`App`** is the SwiftUI app. It turns AuroraCore's models into screens and talks to the parts of iPadOS that AuroraCore cannot, such as the calendar.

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

That is all. Xcode picks up new files in `App` on its own. The home board, the tile list in Settings, and each family's saved tile order include the new module automatically.

For a module that loads data, read `App/Modules/Parks`. It shows the pattern the built-in modules share:

- A store class marked `@Observable` holds the data. Views read it and redraw when it changes.
- `start()` and `stop()` run a `RefreshLoop`, which refreshes on a timer, backs off after failures, and pauses while the app is off screen.
- Settings are read from `hub.settings` and changed through `hub.update { ... }`, which saves them.
- `settingsPane()` returns the module's page in Settings.

A module can also take part in the rest of the hub, through optional members of `HubModule`:

- `boardWeight` says how much height the tile wants beside others in its column. Small tiles use the default of 1; the calendar and parks lists use 2.
- `banner()` puts something across the top of the home board that cannot wait, as the weather tile does for a tornado warning and the parks tile does on a park day. Return nil when there is nothing to say.
- `ambient()` adds a line to the photo frame, as the meals tile does with tonight's dinner.

Modules that show calendar events get them from `hub.calendarService`, which the Calendar, Countdowns and Meals tiles share; see `App/Modules/Meals` for a small example.

A module's own options need a home in `HubSettings` (in AuroraCore). Give every new field a default in `init(from:)`, as the existing fields have, so settings files saved by older versions still load.

## Adding a Siri question

Siri questions live in `App/Siri`. Write the sentence Siri speaks as a function in `SpokenAnswers` (in AuroraCore), with a test, then add an `AppIntent` that calls it and a phrase in `AuroraShortcuts`. Every phrase must contain `\(.applicationName)`. Siri can ask while Aurora is closed, so read data fresh through `SiriData` rather than from the running app.

## Adding to the morning briefing

The briefing's words come from `SpokenAnswers.briefing` in AuroraCore, which reads a `Briefing`: one optional part per tile. `App/Briefing/BriefingComposer.swift` fills it from the tiles that are switched on, and `SiriData.briefingAnswer` fills it from fresh data when Siri asks. To have a tile take part, add a part to `Briefing` and its sentence to `SpokenAnswers.briefing`, with a test, then fill it in both places.

## Adding a theme

Themes live in `App/Theme/Theme.swift`. Define another `AuroraTheme` with its sky and light colors and add it to `AuroraTheme.all`. It then appears in Settings.

## Ground rules

- **Run the tests** before you open a pull request: `swift test --package-path Packages/AuroraCore` for the logic, and Command-U in Xcode for the smoke test that opens every screen. If you add a screen, add a visit to it in `AppUITests/SmokeTests.swift`.
- **Be a good guest of the feeds.** They are free community services. Do not refresh faster than the existing modules do (two minutes for waits, fifteen for weather), and keep the backoff after failures. The rain radar fetches each map tile once and keeps it, because RainViewer's free service allows about a hundred requests a minute; keep it that way.
- **No secrets in the repository.** Aurora needs no API keys. Signing details belong in `Config/Local.xcconfig`, which git ignores.
- **Original artwork only.** Do not add logos, characters, fonts or imagery that belong to Disney, Universal or anyone else. Park and ride names appear as plain text, to identify them.
- **Use `.subdued` for secondary text, not `.secondary`.** On a card, `.secondary` disappears inside a scroll view. `SubduedStyle` in `App/Theme/Theme.swift` explains why.
- **Keep it readable from across the room.** Large type, strong contrast, and touch targets a child can hit. Never rely on color alone: pair it with a number, a word or an icon.
- **Respect privacy.** No analytics, no accounts, and nothing about a family leaves their iPad.
- **Keep the emergency page in reach.** It is never dimmed, closed, or covered by the photo frame or the briefing, and it should read clearly from arm's length in every theme.

## Regenerating the Xcode project

You rarely need to. `Aurora.xcodeproj` points at the `App` folder as a whole, so adding and removing files does not change it. To change the project's structure (a new target, a new package), edit `scripts/generate_project.rb` and run it:

```sh
gem install xcodeproj
ruby scripts/generate_project.rb
```

Build settings are plain text in `Config/Aurora.xcconfig`.
