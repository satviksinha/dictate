import SwiftUI

struct RootView: View {
    let model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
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
            guard pending, scenePhase == .active else { return }
            model.pendingStart = false
            model.startDictation()
        }
    }
}
