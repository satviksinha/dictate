import SwiftUI

struct RootView: View {
    let model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var startedInOnboarding = AppModel.shared.onboarding.isShowing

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
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { model.autoStartIfNeeded() }
            if phase == .background { model.appDidEnterBackground() }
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
        NavigationStack {
            VStack(spacing: 12) {
                SetupCard(model: model)
                RecordView(model: model)
                    .frame(maxHeight: .infinity)
                HistoryList(model: model)
                    .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, 16)
            .background(Theme.background)
            .navigationTitle("Dictate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsView(model: model)
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .navigationDestination(for: UUID.self) { id in
                DictationDetailView(model: model, id: id)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.onboarding.refresh() }
        }
    }
}

/// A reminder on the home screen for setup that was skipped or is still under way.
private struct SetupCard: View {
    let model: AppModel

    var body: some View {
        if !model.onboarding.keyboardEnabled {
            card(
                title: "Finish setup", detail: "Add the Dictate keyboard to dictate in any app.", action: "Set it up"
            ) { model.onboarding.open(at: .keyboardSetup) }
        } else if case .downloading(let fraction) = model.downloader.state {
            card(title: "Downloading the model", detail: "\(Int(fraction * 100))%. Keep Dictate open until it finishes.")
        } else if case .failed = model.downloader.state {
            card(title: "Model download stopped", detail: "It picks up where it left off.", action: "Try again") {
                Task { await model.downloader.download() }
            }
        }
    }

    private func card(title: String, detail: String, action: String? = nil, perform: (() -> Void)? = nil) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                Text(detail).font(.footnote).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 0)
            if let action, let perform {
                Button(action, action: perform)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.accent.opacity(0.4), lineWidth: 1))
        .accessibilityIdentifier("setupCard")
    }
}
