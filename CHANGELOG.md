# Changelog

## Unreleased

- **A richer photo frame.** Choose any number of sources instead of one album: your albums, shared albums, Favorites, Recently Added, Portraits, Selfies, the whole library, and two kinds of memories. **On this day** opens each showing with photos taken on today's date in earlier years, up to 20 from each year, then gives them every third turn. **At the parks** finds the photos taken at the parks you follow from where each was taken. Each photo can say when and where it was taken, such as "Magic Kingdom · 3 years ago today". A photo that filling the screen would cut by more than a quarter, such as an upright photo on a sideways iPad, now shows whole over a soft blur of itself, and screenshots are skipped. A slideshow of the whole library starts at once, however big the library is. Each park's location is now looked up once and kept on the device, for the park-day forecast and Siri as well. A frame set up with one album carries on with it.
- **Ride alerts.** Open a ride and pick a wait, such as 30 minutes, and Aurora tells you when the line gets there, or, for a ride that is down, when it is running again. The news goes across the top of the board and onto the photo frame for half an hour, and the iPad reads it aloud by day, never over the briefing or the emergency page (Settings → Parks can switch that off). Each alert goes off once and ends with the park's day. A ride with an alert shows a bell in the ride lists.
- **Family photos and more emoji.** A family member's picture can be a photo from the iPad's library instead of an emoji, and the emoji to choose from have grown from 24 to over 130, in groups such as Faces, Animals and Sports. Aurora cuts a square around the faces in it, and it shows wherever their emoji did: the home board, the calendar, the family view and the emergency page, with a ring in their color. The photo stays on the device and is not part of the iCloud backup, so a backup taken up elsewhere shows the emoji.
- **iCloud backup.** Built with iCloud, Aurora keeps a copy of its settings in your own iCloud and updates it whenever something changes. A new install on a device signed in to the same iCloud account takes the setup up by itself, and if something has already been set up there, the home board asks first. An iPad and an iPhone each keep a backup of their own. Settings has a new iCloud backup page to switch it off, restore another backup, or delete them. It is off unless `Config/Local.xcconfig` says `AURORA_ICLOUD = YES`, since iCloud needs the paid Apple Developer Program.
- **Countdowns from anywhere.** A countdown no longer needs a countdowns calendar. Tap + on the countdowns screen to make one that stays on the iPad, with a color, as many days as a trip lasts, and a picture from nearly 150 emoji in groups such as Holidays, Trips and Sports (or any emoji at the start of its name), or to pick a single event from any calendar, such as the family trip or a holiday. A countdown made on the iPad can come round every year, for birthdays. Countdown calendars work as before, and all three can be mixed. Siri and the morning briefing count down to them all.

## 1.0

The first release of Aurora: a family hub for an iPad on a stand or a wall, with a companion on the iPhone. It needs iPadOS 17 or iOS 17 and is built from source with Xcode 16 or later; the [README](README.md) has the steps.

- **Home board.** A clock, the date and one tile per feature on a moving northern-lights sky. Touch and hold a tile to move and resize the tiles, with a layout of its own for landscape and portrait.
- **Calendar.** Family, week, month and agenda views of the calendars already on the device. Each person has a color and an emoji, and the family view gives each a column for the day. Events can be added and changed.
- **Parks.** Live ride waits, hours, parades and fireworks for the Walt Disney World and Universal Orlando parks, and any other park ThemeParks.wiki covers. Starred rides sit on the home board, each ride charts its typical waits by the hour, and crowd levels come from Queue-Times.com's crowd calendar.
- **Park days.** A park visit on the calendar turns the board to that park: its hours, the crowd level, when rain is likely, the shows, and the best time for each of your rides.
- **Traffic.** Live drive times to each park from Apple Maps, colored by how they compare with the usual drive, with the route on a map.
- **Weather.** Current conditions, the hours and week ahead, an animated rain radar, and National Weather Service warnings across the top of the board.
- **Countdowns and meals.** Sleeps until the next big day and tonight's dinner, each from a calendar the whole family can edit.
- **Photo frame.** Photos from an album you choose when nobody is at the screen, and a dim clock at night.
- **Morning briefing.** The day read aloud at a time you choose, with the words on screen.
- **Emergency page.** What a babysitter needs behind one red button: the number to call, your address, an emergency contact, family numbers, allergies, medicines and doctors.
- **Siri.** Questions about the day, waits, park hours, shows, the drive, dinner and countdowns, answered while the app is closed.
- **On iPhone.** The same tiles as a list to scroll, with drive times from wherever the phone is.

Aurora has no accounts, no server and no analytics. Settings, calendar events, photos and emergency details stay on the device.
