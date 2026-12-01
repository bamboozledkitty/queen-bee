import QueenBeeCore
import QueenBeeDesign
import SwiftUI

/// The tabs of the panel beside the canvas.
enum PanelTab: String, CaseIterable {
    case orchestrator, log, output

    var label: String {
        switch self {
        case .orchestrator: "Orchestrator"
        case .log: "Log"
        case .output: "Output"
        }
    }
}

/// The app's one window, flat from edge to edge: the sidebar sits on the window's own colour, a hairline away
/// from the flow, which has its header and tabs along the top and the side panel down its right.
struct WorkspaceView: View {
    static let gap = DS.Space.m

    @AppStorage("showsSidebar") private var showsSidebar = true
    @AppStorage("showsPanel") private var showsPanel = true
    @AppStorage("panelWidth") private var panelWidth = 420.0
    @State private var tab = PanelTab.orchestrator
    @Environment(\.openWindow) private var openWindow
    private var services: AppServices { AppServices.shared }

    var body: some View {
        ZStack {
            Palette.chrome.color.ignoresSafeArea()
            HStack(spacing: 0) {
                if showsSidebar {
                    SidebarView()
                        .frame(width: DS.Size.sidebarWidth)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    DSDivider(vertical: true)
                }
                Group {
                    if services.place == .flow { panel } else { PlaceView(place: services.place, showsSidebar: $showsSidebar) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.panel.color)
            }
            .ignoresSafeArea()

            if services.showsFind {
                // Over everything, near the top, like a search field that came to you.
                VStack {
                    FindPanel { services.showsFind = false }
                        .padding(.top, DS.Size.findInset)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    Palette.scrim.color.ignoresSafeArea().contentShape(Rectangle()).onTapGesture { services.showsFind = false }
                }
                .transition(.opacity.combined(with: .offset(y: -8)))
            }

            if services.showsPalette, let controller = services.current {
                VStack {
                    CommandPalette(controller: controller) { services.showsPalette = false }
                        .padding(.top, DS.Size.commandInset)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    Palette.scrim.color.ignoresSafeArea().contentShape(Rectangle()).onTapGesture { services.showsPalette = false }
                }
                .transition(.opacity.combined(with: .offset(y: -8)))
            }

            if services.showsWelcome {
                OnboardingView { services.closeWelcome() }
                    .transition(.opacity)
            }
        }
        .animation(Theme.Motion.standard, value: services.showsWelcome)
        .animation(Theme.Motion.standard, value: services.showsFind)
        .animation(Theme.Motion.standard, value: services.showsPalette)
        // The menu bar item normally gives the way to open the window again; this is for when it hasn't appeared.
        .onAppear { if services.openWorkspace == nil { services.openWorkspace = { openWindow(id: AppServices.workspaceID) } } }
        .animation(Theme.Motion.standard, value: showsSidebar)
        .animation(Theme.Motion.standard, value: showsPanel)
        .onChange(of: obstruction, initial: true) { services.canvasObstruction = obstruction }
        .navigationTitle(services.current?.flow.name ?? "Queen Bee")
        // The first time a flow opens in a git repository, it asks where it works. Its agents wait for the answer.
        .sheet(isPresented: Binding(get: { services.current?.asksForWorkplace == true }, set: { shown in
            guard !shown, let controller = services.current, controller.asksForWorkplace else { return }
            Task { await controller.answerWorkplaceQuestion(nil) }
        })) {
            if let controller = services.current {
                WorkplaceForm(controller: controller, isFirstRun: true) {}
                    .presentationBackground(Theme.surface.ui)
            }
        }
        .frame(minWidth: 900, minHeight: 560)
    }

    /// The flow: the header, and the flow with the side panel beside it.
    private var panel: some View {
        VStack(spacing: 0) {
            FlowHeader(controller: services.current, showsSidebar: $showsSidebar, showsPanel: $showsPanel)
            DSDivider()
            HStack(spacing: 0) {
                ZStack {
                    if let controller = services.current {
                        CanvasRepresentable(controller: controller)
                            .id(controller.objectID)
                        CanvasControls(controller: controller) {
                            tab = .log
                            showsPanel = true
                        } showOrchestrator: {
                            tab = .orchestrator
                            showsPanel = true
                        }
                        .environment(\.orchestratorIsShowing, showsPanel && tab == .orchestrator)
                        .padding(Self.gap)
                        .id(controller.objectID)
                        // The selection's settings, on the canvas over it.
                        CardPanelLayer(controller: controller)
                            .id(controller.objectID)
                        FlowSettingsButton(controller: controller)
                            .padding(Self.gap)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                            .id(controller.objectID)
                    } else if services.projects.isEmpty {
                        WelcomeView()
                    } else {
                        ContentUnavailableView("No flow selected", systemImage: "point.3.connected.trianglepath.dotted",
                                               description: Text("Pick a flow on the left, or add one to a project."))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                if showsPanel, let controller = services.current {
                    DSDivider(vertical: true)
                    SidePanel(controller: controller, tab: $tab, width: $panelWidth)
                        .frame(width: panelWidth)
                        .id(controller.objectID)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
        // A sheet over the canvas, so the flow stays where it was behind it.
        .sheet(isPresented: Binding(get: { services.current?.showsFlowSettings == true },
                                    set: { if !$0 { services.current?.showsFlowSettings = false } })) {
            if let controller = services.current {
                FlowSettingsSheet(controller: controller)
                    // Another flow's settings are a new page, not this one's fields carried over.
                    .id(controller.objectID)
                    .presentationBackground(Palette.panel.color)
            }
        }
    }

    /// How much of the canvas's left and right the floating controls cover, so "fit" can keep the flow clear of them.
    private var obstruction: CanvasObstruction {
        CanvasObstruction(left: Self.gap + PaletteView.width + Self.gap, right: Self.gap)
    }

    static func pickProjectFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Add"
        panel.message = "Choose the folder your agents should work in. Your flows are saved inside it."
        if panel.runModal() == .OK, let url = panel.url, AppServices.shared.confirmTrust(url) {
            let project = AppServices.shared.addProject(url)
            if project.controllers.isEmpty { project.newFlow() }
        }
    }
}

/// What floats over the canvas between the two panels: the palette, the selected card's
/// settings, a banner, the status line, the zoom control, and an empty flow's pointer to the
/// orchestrator. Its empty
/// areas let clicks through to the canvas underneath.
struct CanvasControls: View {
    let controller: FlowController
    let showLog: () -> Void
    let showOrchestrator: () -> Void
    @Environment(\.orchestratorIsShowing) private var orchestratorIsShowing
    @AppStorage("showsMinimap") private var showsMinimap = true
    private var services: AppServices { AppServices.shared }

    /// An empty flow points at the orchestrator until it is built in, or the note is closed.
    private var showsCallout: Bool {
        controller.isBlank && controller.selection == .none && !services.dismissedHints.contains(controller.flow.id)
    }

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) { PaletteView(controller: controller) }
            .overlay(alignment: .top) {
                VStack(spacing: DS.Space.s) {
                    if let message = services.problem ?? controller.banner {
                        BannerView(text: message) {
                            if services.problem != nil { services.dismissProblem() } else { controller.banner = nil }
                        }
                    }
                    RunProgressPill(controller: controller)
                        .padding(.top, DS.Space.s)
                    OrchestratorChangesBar(controller: controller)
                    VersionPreviewBar(controller: controller)
                }
            }
            .overlay(alignment: .bottomLeading) { StatusStrip(controller: controller, showLog: showLog) }
            .overlay(alignment: .bottomTrailing) {
                VStack(alignment: .trailing, spacing: DS.Space.s) {
                    if showsMinimap, !controller.flow.cards.isEmpty, !controller.showsCost {
                        Minimap(controller: controller)
                            .transition(.opacity)
                    }
                    if controller.showsCost {
                        CostBreakdown(controller: controller) { controller.showsCost = false }
                            .transition(.opacity.combined(with: .offset(y: 6)))
                    }
                    HStack(spacing: DS.Space.s) {
                        CostPill(controller: controller, showsBreakdown: Binding(get: { controller.showsCost }, set: { controller.showsCost = $0 }))
                        ZoomPill(controller: controller)
                    }
                }
                .animation(Theme.Motion.standard, value: controller.showsCost)
            }
            .overlay(alignment: .trailing) {
                if showsCallout {
                    // Below the middle of the panel's edge: clear of a new flow's cards, which sit at
                    // the top or, in a sub-flow shown whole, across the middle, and of the map at the foot.
                    OrchestratorCallout(controller: controller, orchestratorIsShowing: orchestratorIsShowing, showOrchestrator: showOrchestrator)
                        .padding(.top, DS.Size.calloutInset)
                        .transition(.opacity.combined(with: .offset(x: -8)))
                }
            }
            .animation(Theme.Motion.standard, value: controller.selection)
            .animation(Theme.Motion.standard, value: showsCallout)
    }
}

extension EnvironmentValues {
    /// The side panel is open on the orchestrator's tab.
    @Entry var orchestratorIsShowing = false
}

struct WelcomeView: View {
    var body: some View {
        VStack(spacing: DS.Space.l) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .dsIcon(DS.IconSize.display, .light)
                .foregroundStyle(Theme.ink.ui)
            Text("Queen Bee")
                .textRole(.largeTitle)
                .foregroundStyle(Theme.ink.ui)
            Text("To start, choose the folder your agents should work in. Queen Bee saves your flows inside it.")
                .textRole(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.inkSecondary.ui)
                .frame(maxWidth: 420)
            Button("Add Project Folder…") { WorkspaceView.pickProjectFolder() }
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
        .padding(DS.Space.page)
    }
}

/// Says what the orchestrator just changed in the flow, while it is marked on the canvas: show it, undo all of it, or
/// keep it and take the marks away.
struct OrchestratorChangesBar: View {
    let controller: FlowController

    var body: some View {
        let changes = controller.orchestratorChanges
        // While an earlier version is on show, the bar would be about a flow that isn't on the canvas.
        if !changes.isEmpty, controller.previewVersion == nil {
            HStack(spacing: DS.Space.m) {
                Image(systemName: "sparkles").foregroundStyle(Palette.accent.color).accessibilityHidden(true)
                Text(changes.count == 1 ? "The orchestrator changed 1 thing" : "The orchestrator changed \(changes.count) things")
                    .textRole(.label)
                Button("Show") { controller.canvas?.zoom(toCards: changes.shown) }
                    .buttonStyle(.ds(.ghost))
                    .disabled(changes.shown.isEmpty)
                Button("Undo All") { controller.undoOrchestratorChanges() }
                    .buttonStyle(.ds(.secondary))
                Button { controller.keepOrchestratorChanges() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.ds(.ghost))
                    .accessibilityLabel("Keep the changes")
                    .help("Keep the changes and take the marks away")
            }
            .padding(.horizontal, DS.Space.m)
            .padding(.vertical, DS.Space.xs)
            .floatingPanel()
            .transition(.opacity)
        }
    }
}

/// While an earlier version of the flow is on the canvas: when it is from, and the two ways back.
struct VersionPreviewBar: View {
    let controller: FlowController

    var body: some View {
        if let version = controller.previewVersion {
            HStack(spacing: DS.Space.m) {
                Image(systemName: "clock.arrow.circlepath").foregroundStyle(Palette.accent.color).accessibilityHidden(true)
                Text("Looking at the flow as it was \(version.at.formatted(date: .abbreviated, time: .shortened)) · \(version.summary)")
                    .textRole(.label)
                    .lineLimit(1)
                Button("Back to Now") { controller.endPreview() }
                    .buttonStyle(.ds(.secondary))
                Button("Restore This Version") { controller.restore(version) }
                    .buttonStyle(.ds(.primary))
                    .help("Make this the flow again. You can undo it, and the flow as it is now stays in History.")
            }
            .padding(.horizontal, DS.Space.m)
            .padding(.vertical, DS.Space.xs)
            .floatingPanel()
            .transition(.opacity)
        }
    }
}

/// The flow's saved versions, newest first, with who made each and what it changed. Picking one shows it on the
/// canvas.
struct HistoryList: View {
    let controller: FlowController

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("History").textRole(.label)
                Spacer()
                Text("Kept for 30 days").textRole(.caption).foregroundStyle(Palette.textFaint.color)
            }
            .padding(.horizontal, DS.Space.m)
            .padding(.vertical, DS.Space.s)
            DSDivider()
            if controller.versions.isEmpty {
                Text("Versions appear here as the flow is changed and saved.")
                    .textRole(.caption)
                    .foregroundStyle(Palette.textMuted.color)
                    .padding(DS.Space.m)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(controller.versions.enumerated()), id: \.element.id) { index, version in
                            Button {
                                if index == 0 { controller.endPreview() } else { controller.preview(version) }
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                                    StatusPill(version.author.label, tone: version.author == .person ? .neutral : .accent, dot: false)
                                    VStack(alignment: .leading, spacing: DS.Space.xxs) {
                                        Text(index == 0 ? "Now · \(version.summary)" : version.summary).textRole(.body).lineLimit(1)
                                        Text(version.at.formatted(date: .abbreviated, time: .shortened))
                                            .textRole(.caption)
                                            .foregroundStyle(Palette.textFaint.color)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, DS.Space.m)
                                .padding(.vertical, DS.Space.s)
                                .contentShape(Rectangle())
                                .background(controller.previewVersion?.id == version.id ? Palette.selected.color : .clear)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 360)
            }
        }
        .frame(width: 340)
        .onAppear { controller.loadVersions() }
    }
}
