import DictationCore
import SwiftUI

struct RootView: View {
    let model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var startedInOnboarding = AppModel.shared.onboarding.isShowing
    @State private var tab = HomeTab.home
    /// The dictation that is open, however the screen is showing it.
    @State private var selection: UUID?
    /// The page that is open from Settings.
    @State private var settingsSelection: SettingsPage?
    /// Set while the screen is wide enough for two pages: an unfolded iPhone.
    @State private var split: PageSplit?
    @State private var hinge = Hinge()

    var body: some View {
        ZStack {
            // The reader only measures: its own size never depends on the pages inside it.
            GeometryReader { proxy in
                let insets = proxy.safeAreaInsets
                Group {
                    if model.onboarding.isShowing {
                        OnboardingView(model: model)
                            .transition(.opacity)
                    } else {
                        home
                            .transition(.opacity)
                    }
                }
                // Two pages meet at the middle of the glass, so they start at its edge and run
                // under the status strip. Each keeps its own words clear of it.
                .offset(x: split == nil ? 0 : -insets.leading)
                .environment(\.pages, split)
                .onChange(of: [proxy.size.width, insets.leading, insets.trailing], initial: true) { old, new in
                    let pages = PageSplit(
                        width: proxy.size.width, leadingInset: insets.leading, trailingInset: insets.trailing)
                    // Going from one page to two is the phone unfolding, not the app opening.
                    if split == nil, pages != nil, old != new { hinge.screenUnfolded() }
                    split = pages
                }
            }
            .background(Theme.background)
            .background { HingeReader(hinge: hinge).frame(width: 0, height: 0) }
            // The welcome screen is its own opening, so the intro only plays on the home screen.
            if !startedInOnboarding { LaunchIntro() }
        }
        .animation(.easeInOut(duration: 0.3), value: model.onboarding.isShowing)
        .tint(Theme.accentText)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                model.autoStartIfNeeded()
                model.downloaders.values.forEach { $0.appBecameActive() }
            }
            if phase == .background {
                model.appDidEnterBackground()
                model.downloaders.values.forEach { $0.appDidEnterBackground() }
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

    /// One page on an ordinary screen. On an unfolded one, the feed keeps the left page and
    /// whatever is open, a dictation or the recorder, takes the right.
    private var home: some View {
        pages
            .sheet(isPresented: recorderSheetShown) {
                RecordingSheet(model: model) { model.showsRecorder = false }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(Theme.background)
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { model.onboarding.refresh() }
            }
            .onChange(of: selection) { _, _ in
                // Choosing a dictation on the left page puts a finished recorder away.
                if split != nil, !model.session.isBusy { model.showsRecorder = false }
            }
            .onChange(of: settingsSelection) { _, _ in
                if split != nil, !model.session.isBusy { model.showsRecorder = false }
            }
    }

    private var pages: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                Group {
                    switch tab {
                    case .home:
                        NavigationStack(path: split == nil ? pushed : .constant([])) {
                            HomeView(model: model, selection: $selection, highlighted: split == nil ? nil : shownID)
                        }
                    case .settings:
                        NavigationStack(path: split == nil ? settingsPushed : .constant([])) {
                            SettingsView(
                                model: model, selection: $settingsSelection,
                                highlighted: split == nil ? nil : shownSettingsPage)
                        }
                    }
                }
                TabBar(tab: $tab) { model.startDictation() }
            }
            .frame(width: split.map { CGFloat($0.leftFrame) })
            .background(Theme.background)
            // Above the right page, which comes out from under the fold.
            .zIndex(1)
            if let split {
                rightPage(split)
                    .frame(width: CGFloat(split.rightFrame), alignment: .leading)
                    .comesOutFromTheFold(reveal)
            }
        }
    }

    private func rightPage(_ split: PageSplit) -> some View {
        Group {
            if model.showsRecorder {
                RecordingSheet(model: model) {
                    // The dictation just made is the newest, which shows when nothing is chosen.
                    if case .done = model.session.state { selection = nil }
                    model.showsRecorder = false
                }
                .frame(width: CGFloat(split.right))
            } else if tab == .settings {
                // Settings keeps the left page and the page it opens takes this one.
                NavigationStack { SettingsPageView(model: model, page: shownSettingsPage) }
                    .id(shownSettingsPage)
            } else if let id = shownID {
                NavigationStack { DictationDetailView(model: model, id: id) }
                    .id(id)
            } else {
                // The left page already says there is nothing yet. This one only says what it is for.
                Text("What you say opens on this page.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .padding(24)
                    .frame(width: CGFloat(split.right), alignment: .leading)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.2), value: model.showsRecorder)
    }

    /// The dictation on the right page: the one chosen, or else the newest.
    private var shownID: UUID? {
        if let selection, model.dictations.contains(where: { $0.id == selection }) { return selection }
        return model.dictations.max { $0.createdAt < $1.createdAt }?.id
    }

    /// The Settings page on the right page: the one chosen, or else the dictionary.
    private var shownSettingsPage: SettingsPage { settingsSelection ?? .dictionary }

    /// How far the right page has come out as the phone unfolds.
    private var reveal: Double { PageSplit.reveal(hingeAngle: hinge.angle, moving: hinge.moving) }

    /// On one page an open dictation is pushed over the feed.
    private var pushed: Binding<[UUID]> {
        Binding(get: { selection.map { [$0] } ?? [] }, set: { selection = $0.last })
    }

    /// On one page a page opened from Settings is pushed over it.
    private var settingsPushed: Binding<[SettingsPage]> {
        Binding(get: { settingsSelection.map { [$0] } ?? [] }, set: { settingsSelection = $0.last })
    }

    /// The recorder is a sheet on one page. On two it is the right-hand page.
    private var recorderSheetShown: Binding<Bool> {
        Binding(
            get: { model.showsRecorder && split == nil },
            set: { if split == nil { model.showsRecorder = $0 } })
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

