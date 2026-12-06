import SwiftUI

struct RootView: View {
    let model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var startedInOnboarding = AppModel.shared.onboarding.isShowing
    @State private var tab = HomeTab.home

    var body: some View {
        ZStack {
            if model.onboarding.isShowing {
                OnboardingView(model: model)
                    .transition(.opacity)
            } else {
                home
                    .transition(.opacity)
            }
            // The welcome screen is its own opening, so the intro only plays on the home screen.
            if !startedInOnboarding { LaunchIntro() }
        }
        .animation(.easeInOut(duration: 0.3), value: model.onboarding.isShowing)
        .tint(Theme.accentText)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                model.autoStartIfNeeded()
                model.downloader.appBecameActive()
            }
            if phase == .background {
                model.appDidEnterBackground()
                model.downloader.appDidEnterBackground()
            }
        }
        .onOpenURL { model.open($0) }
        #if DEBUG
            .task { SelfTest.runIfAsked(model) }
        #endif
        .onChange(of: model.pendingStart) { _, pending in
            guard pending, scenePhase == .active, !model.onboarding.isShowing else { return }
            model.pendingStart = false
            model.startDictation()
        }
    }

    private var home: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case .home: NavigationStack { HomeView(model: model) }
                case .settings: NavigationStack { SettingsView(model: model) }
                }
            }
            TabBar(tab: $tab) { model.startDictation() }
        }
        .background(Theme.background)
        .sheet(isPresented: recorderShown) {
            RecordingSheet(model: model)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.background)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.onboarding.refresh() }
        }
    }

    private var recorderShown: Binding<Bool> {
        Binding(get: { model.showsRecorder }, set: { model.showsRecorder = $0 })
    }
}

enum HomeTab { case home, settings }

/// The bar along the bottom: Home, the mic, Settings, on glass.
private struct TabBar: View {
    @Binding var tab: HomeTab
    let record: () -> Void

    var body: some View {
        // The mic sits on its own layer above the glass, so the bar never draws over it.
        ZStack(alignment: .top) {
            HStack {
                item(.home, "Home", symbol: "house")
                Spacer()
                item(.settings, "Settings", symbol: "gearshape")
            }
            .padding(.horizontal, 34)
            .frame(height: 62)
            .glassEffect(.regular, in: Capsule())
            .padding(.top, 18)
            Button(action: record) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 64, height: 64)
                    .background(Theme.accent, in: Circle())
                    .shadow(color: Theme.accent.opacity(0.35), radius: 12, y: 6)
            }
            .accessibilityLabel("Start dictation")
            .accessibilityIdentifier("recordButton")
            .zIndex(1)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 4)
    }

    private func item(_ target: HomeTab, _ title: String, symbol: String) -> some View {
        Button {
            tab = target
        } label: {
            VStack(spacing: 3) {
                Image(systemName: tab == target ? symbol + ".fill" : symbol).font(.system(size: 18))
                Text(title).font(.caption2.weight(tab == target ? .semibold : .regular))
            }
            .foregroundStyle(tab == target ? Theme.text : Theme.secondary)
            .frame(width: 64)
        }
        .accessibilityAddTraits(tab == target ? .isSelected : [])
    }
}
