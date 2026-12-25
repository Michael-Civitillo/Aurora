import AuroraCore
import SwiftUI

@main
struct AuroraApp: App {
    @State private var hub = HubModel()
    /// The phase of all the app's windows together, so a second window going to the
    /// background does not stop the hub while another is still on screen.
    @Environment(\.scenePhase) private var scenePhase

    init() {
        BackgroundAlerts.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(hub)
                // A new hub gets new views, so nothing goes on with the old one, such as the
                // beat that dims the screen at night.
                .id(ObjectIdentifier(hub))
                // The widget is the only thing that opens Aurora with an address.
                .onOpenURL { _ in hub.openRide(nil) }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            var current = hub
            if phase != .background, current.hasUnreadSettings, SiriData.canReadSettings {
                // Started before the iPad was unlocked, Aurora couldn't read anything it keeps.
                // Someone has it open now, so it starts over with the family's own settings.
                current = HubModel()
                hub = current
            }
            switch phase {
            case .active: current.activate()
            case .background: current.deactivate()
            default: break
            }
        }
    }
}

/// The home board, plus the screens that open over it.
struct RootView: View {
    @Environment(HubModel.self) private var hub

    var body: some View {
        // Bindings into the hub come from this wrapper; everything else reads `hub` directly.
        @Bindable var bindableHub = hub
        HomeBoardView()
            .nightDimming()
            .overlay {
                // The photo frame or night clock covers the board once nobody has touched it for a while.
                ZStack {
                    if hub.idleScreen != .none {
                        IdleScreenView(screen: hub.idleScreen)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 1.2), value: hub.idleScreen)
            }
            .overlay {
                // The morning briefing's words, or a ride alert's, while they are read aloud.
                ZStack {
                    if let speech = hub.speaker.speech {
                        BriefingOverlay(speech: speech)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.4), value: hub.speaker.speech)
            }
            // A tile's screen covers an iPad's board. On a phone it is a sheet, which a
            // swipe down closes, as phone screens do.
            .fullScreenCover(item: hub.isPhone ? .constant(nil) : $bindableHub.openModule) { reference in
                moduleScreen(reference)
            }
            .sheet(item: hub.isPhone ? $bindableHub.openModule : .constant(nil)) { reference in
                moduleScreen(reference)
            }
            .fullScreenCover(isPresented: emergencyBinding) {
                // Never dimmed: it may be read during a phone call at night.
                EmergencyView()
                    .environment(hub)
                    .hubAppearance(hub.theme)
            }
            .sheet(isPresented: $bindableHub.isShowingSettings) {
                SettingsView()
                    .environment(hub)
                    .hubAppearance(hub.theme)
                    .nightDimming()
            }
            .background(TouchObserver { hub.noteTouch() })
            .hubAppearance(hub.theme)
            .task {
                // Night dimming and the return to the home board are checked on this beat.
                while !Task.isCancelled {
                    hub.tick()
                    try? await Task.sleep(for: .seconds(15))
                }
            }
    }

    private func moduleScreen(_ reference: ModuleReference) -> some View {
        ModuleScreen(moduleID: reference.id)
            .environment(hub)
            .hubAppearance(hub.theme)
            .nightDimming()
    }

    private var emergencyBinding: Binding<Bool> {
        Binding(
            get: { hub.isShowingEmergency },
            set: { isShowing in
                if !isShowing { hub.closeEmergency() }
            }
        )
    }
}

/// A module's full screen, wrapped with a title bar and a way back.
struct ModuleScreen: View {
    @Environment(HubModel.self) private var hub
    let moduleID: String

    var body: some View {
        NavigationStack {
            Group {
                if let module = hub.module(moduleID) {
                    module.detail()
                        .navigationTitle(module.title)
                        .toolbar {
                            if !module.hasTitleBarControls {
                                ToolbarItem(placement: .principal) {
                                    HStack(spacing: 10) {
                                        IconChip(symbol: module.symbol, tint: module.tint, size: 28)
                                        Text(module.title)
                                            .font(.headline)
                                    }
                                    .accessibilityElement(children: .combine)
                                    .accessibilityAddTraits(.isHeader)
                                }
                            }
                        }
                        // The screen's cards take on a soft wash of the tile's color.
                        .environment(\.hubTint, module.tint)
                } else {
                    ContentUnavailableView("This tile is no longer available", systemImage: "questionmark.square.dashed")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        hub.openModule = nil
                    } label: {
                        Label("Home", systemImage: "house.fill")
                            .labelStyle(.titleAndIcon)
                    }
                    .skyBarButton()
                }
            }
            .background(AuroraBackground(theme: hub.theme))
        }
    }
}

extension View {
    /// Applies the theme's light or dark appearance, the hub's rounded type, and its accent
    /// color.
    ///
    /// Most of what takes the accent is text: buttons, links, and the choices in menus. So
    /// the tint is the accent's ink, which reads on the cards of either kind of theme where
    /// the color itself is too close to both. Switches and filled buttons keep the color
    /// itself, with white on it.
    func hubAppearance(_ theme: AuroraTheme) -> some View {
        self
            .preferredColorScheme(theme.isDark ? .dark : .light)
            .fontDesign(.rounded)
            .tint(PaletteColor.grape.ink)
            .toggleStyle(AccentToggleStyle())
    }
}
