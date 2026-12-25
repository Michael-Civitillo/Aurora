import AuroraCore
import SwiftUI

/// The briefing's words, or a ride alert's, over the board while they are read aloud,
/// so little ones can read along. Stop ends it early.
struct BriefingOverlay: View {
    @Environment(HubModel.self) private var hub
    let speech: Speech

    private var isRideAlert: Bool {
        speech.kind == .rideAlert
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
                .onTapGesture { hub.stopBriefing() }
            VStack(alignment: .leading, spacing: 18) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) {
                        mark
                        title
                        Spacer(minLength: 12)
                        stopButton
                    }
                    // A phone has no room for the title beside the button.
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 14) {
                            mark
                            Spacer(minLength: 12)
                            stopButton
                        }
                        title
                    }
                }
                // A long briefing is in smaller type, to show all at once. One that would be too
                // small to read along with scrolls instead.
                ViewThatFits(in: .vertical) {
                    words(.title2)
                    words(.title3)
                    words(.body)
                    ScrollView {
                        words(.title2)
                    }
                }
            }
            .padding(30)
            .frame(maxWidth: 760)
            .hubCard(tint: isRideAlert ? .mint : .grape)
            .adaptivePadding(40)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(isRideAlert ? "ride-alert-speech" : "briefing")
        }
    }

    private var mark: some View {
        Image(systemName: isRideAlert ? "bell.and.waves.left.and.right.fill" : "waveform")
            .font(.title.weight(.bold))
            .foregroundStyle(isRideAlert ? PaletteColor.mint.ink : PaletteColor.grape.ink)
            .symbolEffect(.variableColor.iterative, isActive: !DemoMode.isSilent)
    }

    private var title: some View {
        Text(isRideAlert ? "Ride alert" : "Today in Aurora")
            .font(.title2.weight(.heavy))
    }

    private var stopButton: some View {
        Button {
            hub.stopBriefing()
        } label: {
            Label("Stop", systemImage: "stop.fill")
                .font(.headline)
        }
        .prominentButtonStyle()
        .controlSize(.large)
    }

    private func words(_ font: Font) -> some View {
        Text(speech.text)
            .font(font.weight(.semibold))
            .lineSpacing(6)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// When the hub reads the briefing, and a preview of what it would say.
struct BriefingSettingsView: View {
    @Environment(HubModel.self) private var hub

    var body: some View {
        Form {
            // A phone in a pocket shouldn't start talking; there, the briefing plays on request.
            if !hub.isPhone {
                Section {
                    Toggle("Read it aloud each morning", isOn: hub.binding(\.briefing.speaksAloud))
                    if hub.settings.briefing.speaksAloud {
                        DatePicker("At", selection: hub.timeOfDay(\.briefing.minuteOfDay), displayedComponents: .hourAndMinute)
                        Toggle("Weekdays only", isOn: hub.binding(\.briefing.weekdaysOnly))
                    }
                } footer: {
                    Text("While Aurora is on screen, it says good morning and reads the day: the weather, what's on the calendar, a park day, dinner, and the next countdown. Keep the iPad's volume up.")
                }
            }

            Section {
                Button {
                    hub.playBriefing()
                } label: {
                    Label("Play it now", systemImage: "play.circle.fill")
                }
            } footer: {
                Text("Siri reads it too: \"What's happening today in Aurora?\"")
            }

            Section("What Aurora would say now") {
                TimelineView(.everyMinute) { timeline in
                    Text(BriefingComposer.text(for: hub, at: timeline.date))
                        .font(.callout)
                        .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("Morning briefing")
    }
}
