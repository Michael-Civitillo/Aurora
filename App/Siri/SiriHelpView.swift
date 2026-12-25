import AppIntents
import SwiftUI

/// What the family can ask Siri. Every question ends with "in Aurora".
struct SiriHelpView: View {
    private let questions: [(title: String, examples: [String], note: String?)] = [
        ("Today", [
            "What's happening today in Aurora?",
            "Good morning, Aurora.",
        ], "Reads the morning briefing: the weather, what's on the calendar, a park day, dinner, and the next countdown."),
        ("Tonight's pick", [
            "Which park should we go to tonight in Aurora?",
            "What's tonight's pick in Aurora?",
        ], "Says which of your parks makes the best evening, and when to leave."),
        ("Ride waits", [
            "What's the wait for Slinky Dog Dash in Aurora?",
            "How long is the line for TRON Lightcycle Run in Aurora?",
        ], "Siri learns the names of your starred rides. For any other ride, say \"Check a ride wait in Aurora\" and Siri asks which one. Where a park doesn't publish predictions, Siri uses the typical waits Aurora has learned."),
        ("Your favorites", [
            "What are the waits in Aurora?",
        ], "Reads the waits for your starred rides."),
        ("Park hours", [
            "When does Magic Kingdom close in Aurora?",
            "What are the hours for EPCOT in Aurora?",
        ], nil),
        ("Parades and fireworks", [
            "When are the fireworks at Magic Kingdom in Aurora?",
            "When is the parade at Magic Kingdom in Aurora?",
        ], "Today's times, from the parks that post them. Universal posts its times in the morning."),
        ("Drive times", [
            "How long is the drive to Magic Kingdom in Aurora?",
            "How's traffic to Epic Universe in Aurora?",
        ], "From home, or the address chosen in Settings under Traffic, with live traffic from Apple Maps."),
        ("Dinner", [
            "What's for dinner in Aurora?",
        ], "Reads tonight's meal from your meals calendar."),
        ("Countdowns", [
            "How many sleeps until Christmas in Aurora?",
            "What's the next countdown in Aurora?",
        ], nil),
    ]

    var body: some View {
        Form {
            Section {
                Text("Say \"Hey Siri\", then any of these. Siri answers out loud, even when Aurora isn't on screen.")
                    .font(.callout)
            }
            ForEach(questions, id: \.title) { question in
                Section {
                    ForEach(question.examples, id: \.self) { example in
                        Label(example, systemImage: "quote.bubble")
                    }
                } header: {
                    Text(question.title)
                } footer: {
                    if let note = question.note {
                        Text(note)
                    }
                }
            }
            Section {
                ShortcutsLink()
            } footer: {
                Text("Aurora's questions also appear in the Shortcuts app, where you can add them to the Home Screen.")
            }
        }
        .navigationTitle("Ask Siri")
    }
}
