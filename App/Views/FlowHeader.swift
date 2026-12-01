import QueenBeeCore
import QueenBeeDesign
import SwiftUI

/// The strip across the top of the flow: where you are (project › flow), and what you can do with the
/// flow (answer what waits on you, choose where it works, run or stop it, show the side panel).
struct FlowHeader: View {
    let controller: FlowController?
    @Binding var showsSidebar: Bool
    @Binding var showsPanel: Bool
    @State private var isRenaming = false
    @State private var draft = ""
    @FocusState private var isFocused: Bool
    @State private var deleting: FlowController?
    private var services: AppServices { AppServices.shared }
    @State private var showsHistory = false

    var body: some View {
        HStack(spacing: DS.Space.s) {
            if !showsSidebar {
                // The window's buttons sit over this corner when the sidebar is hidden.
                Spacer().frame(width: DS.Size.windowControlsInset)
            }
            Button { showsSidebar.toggle() } label: { Image(systemName: "sidebar.leading") }
                .buttonStyle(.dsIcon)
                .accessibilityLabel(showsSidebar ? "Hide projects" : "Show projects")
                .help("Show or hide projects and flows")
            breadcrumb
            if let controller {
                Button { services.togglePin(controller) } label: {
                    Image(systemName: services.isPinned(controller) ? "pin.fill" : "pin")
                }
                .buttonStyle(.dsIcon)
                .accessibilityLabel(services.isPinned(controller) ? "Unpin" : "Pin")
                .help("Pin this flow to the top of the sidebar")
                Button { showsHistory.toggle() } label: { Image(systemName: "clock.arrow.circlepath") }
                    .buttonStyle(.dsIcon)
                    .accessibilityLabel("History")
                    .help("Earlier versions of this flow: look at one, or restore it")
                    .popover(isPresented: $showsHistory, arrowEdge: .bottom) { HistoryList(controller: controller) }
                Menu {
                    Button("Rename…") { startRenaming(controller) }
                    Button("Flow Settings…") {
                        controller.select(.none)
                        controller.showsFlowSettings = true
                    }
                    Button(services.isPinned(controller) ? "Unpin" : "Pin") { services.togglePin(controller) }
                    Button("Stop Its Agents") { controller.shutDown() }
                    Divider()
                    Button("Move to Trash…", role: .destructive) { deleting = controller }
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(.dsIcon)
                    .fixedSize()
                    .accessibilityLabel("More")
            }
            Spacer(minLength: DS.Space.s)
            if let controller { actions(controller) }
            if controller != nil {
                Button { showsPanel.toggle() } label: { Image(systemName: "sidebar.trailing") }
                    .buttonStyle(.dsIcon)
                    .accessibilityLabel(showsPanel ? "Hide panel" : "Show panel")
                    .help("Show or hide the orchestrator, the log and the run's output")
            }
        }
        .padding(.leading, DS.Space.s)
        .padding(.trailing, DS.Space.m)
        .frame(height: DS.Size.header)
        .movesToTrash($deleting)
        // Run during a rehearsal, from the button, its menu or ⌘R.
        .confirmationDialog("Stop the rehearsal and run for real?",
                            isPresented: Binding(get: { controller?.realRunAsked != nil }, set: { if !$0 { controller?.realRunAsked = nil } }),
                            titleVisibility: .visible, presenting: controller?.realRunAsked) { asked in
            Button("Run for Real") {
                guard let controller else { return }
                // Starting a real run stops the rehearsal first.
                Task { await controller.run(startCardID: asked.startCardID) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The rehearsal stops where it is, and the flow runs with its own agents.")
        }
    }

    // MARK: Where you are

    private var breadcrumb: some View {
        HStack(spacing: DS.Space.tight) {
            if let controller {
                Text(controller.project.name)
                    .foregroundStyle(Palette.textMuted.color)
                chevron
                // Inside a sub-flow, the flows it was opened from lead the way back.
                ForEach(trail, id: \.objectID) { outer in
                    Button { services.goBack(to: outer) } label: { Text(outer.flow.name) }
                        .buttonStyle(.plain)
                        .foregroundStyle(Palette.textMuted.color)
                        .help("Back to \(outer.flow.name)")
                    chevron
                }
                if isRenaming {
                    TextField("Flow name", text: $draft)
                        .textFieldStyle(.plain)
                        .fontWeight(.medium)
                        .frame(minWidth: 140)
                        .focused($isFocused)
                        .onSubmit {
                            controller.rename(to: draft)
                            isRenaming = false
                        }
                        .onExitCommand { isRenaming = false }
                        .onChange(of: isFocused) { if !isFocused { isRenaming = false } }
                } else {
                    Text(controller.flow.name)
                        .fontWeight(.medium)
                        .foregroundStyle(Palette.text.color)
                        .onTapGesture(count: 2) { startRenaming(controller) }
                        .help("Double-click to rename this flow")
                }
            } else {
                Text("Queen Bee").fontWeight(.medium).foregroundStyle(Palette.text.color)
            }
        }
        .textRole(.body)
        .lineLimit(1)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .dsIcon(DS.IconSize.xs, .semibold)
            .foregroundStyle(Palette.textFaint.color)
            .accessibilityHidden(true)
    }

    /// The flows this one was opened from, outermost first.
    private var trail: [FlowController] {
        services.flowTrail.dropLast().filter { outer in services.allFlows.contains { $0 === outer } }
    }

    private func startRenaming(_ controller: FlowController) {
        draft = controller.flow.name
        isRenaming = true
        isFocused = true
    }

    // MARK: What you can do

    @ViewBuilder
    private func actions(_ controller: FlowController) -> some View {
        let waiting = controller.cardsNeedingYou
        if let first = waiting.first {
            Button {
                controller.showsFlowSettings = false
                controller.select(.card(first.id))
                controller.canvas?.zoom(toCard: first.id)
            } label: {
                StatusPill(waiting.count == 1 ? "1 needs you" : "\(waiting.count) need you", tone: .live)
            }
            .buttonStyle(.plain)
            .help("Go to the card that is waiting on you")
        } else if controller.isRunning {
            StatusPill((controller.isRehearsing ? "Rehearsing" : "Running") + RunsList.handOffs(controller.handOffs), tone: .live)
        } else if controller.previewVersion == nil, let problem = controller.firstProblem, let card = controller.flow.card(problem.cardID) {
            // The flow reads top to bottom, left to right, and so do its problems: the first one is named, and Show
            // goes to it. Fixing it moves this on to the next.
            Button {
                controller.showsFlowSettings = false
                controller.select(.card(card.id))
                controller.canvas?.zoom(toCard: card.id)
            } label: {
                StatusPill((problem.count == 1 ? "1 problem: " : "\(problem.count) problems: ") + "\(card.name): \(problem.text)", tone: .fail)
                    .lineLimit(1)
                    .frame(maxWidth: 420)
            }
            .buttonStyle(.plain)
            .help("Go to the card with this problem")
        }
        // The branch the flow works on, or its worktree's: one place for the whole flow.
        if let chip = controller.workplaceChip {
            WorkplaceChip(controller: controller, text: chip)
        }
        // Run and Stop are named, so it is plain which one is on offer and whether it can be pressed.
        // Greyed out means there is nothing to run yet.
        if controller.isRunning {
            Button { Task { await controller.stop() } } label: { Label("Stop", systemImage: "stop.fill") }
                .buttonStyle(.ds(.live))
                .help(controller.isRehearsing ? "Stop the rehearsal (⌘.)" : "Stop the run (⌘.)")
        }
        // During a rehearsal Run stays on offer: running for real stops the rehearsal, once the person says so.
        if !controller.isRunning || controller.isRehearsing {
            let several = controller.startCards.count > 1
            HStack(spacing: 0) {
                Button { controller.askToRun() } label: { Label("Run", systemImage: "play.fill") }
                    .buttonStyle(.ds(.primary, joined: .trailing))
                    .disabled(!controller.canRun || controller.previewVersion != nil)
                    .help(runHelp(controller))
                // The arrow is the other half of the Run button, as the Restart button's arrow is inside it. With
                // several Start cards it says which one: a plain click on Run uses the selected one, or the first.
                Menu {
                    if several {
                        ForEach(controller.startCards) { start in
                            Button("Run from \(start.name)") { controller.askToRun(startCardID: start.id) }
                        }
                        Divider()
                    }
                    Button("Rehearse") { Task { _ = await controller.start(rehearse: true) } }
                        .disabled(controller.isRunning || controller.isStartingRun || !controller.canRun)
                        .help("Run the whole flow on Haiku at low effort, by throwaway copies of its agents, in a throwaway copy of the project")
                } label: { Image(systemName: "chevron.down").dsIcon(DS.IconSize.xs, .semibold) }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(.ds(.primary, joined: .leading))
                    .fixedSize()
                    .disabled(!controller.canRun || controller.previewVersion != nil)
                    .accessibilityLabel(several ? "Run from…" : "More ways to run")
                    .help(several ? "This flow has \(controller.startCards.count) Start cards. Choose which one to run from, or rehearse the flow."
                          : "Rehearse the flow: a cheap run on Haiku that leaves your files and your agents' conversations alone")
            }
        }
        RestartMenuButton(controller: controller)
    }

    private func runHelp(_ controller: FlowController) -> String {
        if controller.canRun, controller.isRehearsing { return "Stop the rehearsal and run the flow for real (⌘R)" }
        if controller.canRun { return "Run the flow from its Start card (⌘R)" }
        return controller.flow.isSubflow == true
            ? "To try this sub-flow by itself, give its Input something to start with and link it to a card"
            : "Nothing to run yet: give the Start card something to start with and link it to a card"
    }
}

/// Restarts the flow's agents together: all of them, the ones selected on the canvas, or the ones waiting to
/// use new settings. Each keeps its conversation so far.
private struct RestartMenuButton: View {
    let controller: FlowController

    var body: some View {
        // The items and their words come from Core, which a paired device's menu is made from too, so the two can't drift.
        let menu = RestartMenu(selected: controller.selectedAgents.map(\.id),
                               awaiting: controller.agentsAwaitingRestart.count + (controller.orchestratorNeedsRestart ? 1 : 0))
        Menu {
            ForEach(menu.items) { item in
                if item.startsGroup { Divider() }
                Button(item.title) { restart(item.which) }
                    .disabled(!item.isEnabled)
            }
        } label: {
            HStack(spacing: DS.Space.tight) {
                Label("Restart", systemImage: "arrow.clockwise")
                // The same arrow as the branch chip's, to say this opens a menu.
                Image(systemName: "chevron.down").dsIcon(DS.IconSize.xxs, .semibold)
                    .foregroundStyle(Palette.textFaint.color)
                    .accessibilityHidden(true)
            }
        }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.ds(.secondary))
            .fixedSize()
            .disabled(!controller.canRestartAgents)
            .help("Restart every agent, with or without the orchestrator, or only the agents selected on the canvas. Each keeps its conversation so far.")
    }

    private func restart(_ which: RemoteRestart) {
        switch which {
        case .all(let withOrchestrator): controller.restartAllAgents(withOrchestrator: withOrchestrator)
        case .cards: controller.restartSelectedAgents()
        case .awaitingNewSettings: controller.restartAgentsAwaitingRestart()
        }
    }
}

/// The way to the flow's settings, floating in the canvas's top right corner: a gear that says "Settings" when
/// the pointer is on it. It opens them in a sheet over the canvas.
struct FlowSettingsButton: View {
    let controller: FlowController
    @State private var isHovering = false

    var body: some View {
        Button {
            controller.select(.none)
            controller.showsFlowSettings = true
        } label: {
            HStack(spacing: DS.Space.xs) {
                Image(systemName: "gearshape")
                    .dsIcon(DS.IconSize.l, .medium)
                if isHovering {
                    Text("Settings")
                        .textRole(.label)
                        .fixedSize()
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                }
            }
            .foregroundStyle((isHovering ? Palette.text : Palette.textMuted).color)
            .padding(.horizontal, DS.Space.s)
            .frame(minWidth: DS.Size.bar, minHeight: DS.Size.bar)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .floatingPanel()
        .onHover { isHovering = $0 }
        .animation(Theme.Motion.standard, value: isHovering)
        .accessibilityLabel("Flow settings")
        .help("The flow's settings")
    }
}
