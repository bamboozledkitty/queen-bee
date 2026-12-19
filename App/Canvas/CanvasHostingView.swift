import AppKit
import QueenBeeDesign
import SwiftUI

/// SwiftUI drawn on the canvas, with buttons that can be clicked at any zoom.
///
/// Inside a zoomed scroll view, SwiftUI takes a click for one somewhere else: it leaves the zoom out, so a button only
/// answers at 100%. Here SwiftUI draws the buttons and says where they are, and an AppKit view over them, which does
/// allow for the zoom, takes the clicks. Use `CanvasButton` for each button in `Content`.
final class CanvasHostingView<Content: View>: NSView {
    private let map = CanvasButtonMap()
    private let host: NSHostingView<CanvasHostRoot<Content>>
    private let clicks: CanvasClickView

    var rootView: Content {
        didSet { host.rootView = CanvasHostRoot(map: map, content: rootView) }
    }

    init(rootView: Content) {
        self.rootView = rootView
        host = NSHostingView(rootView: CanvasHostRoot(map: map, content: rootView))
        clicks = CanvasClickView(map: map)
        super.init(frame: .zero)
        addSubview(host)
        addSubview(clicks)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

    override var isFlipped: Bool { true }
    override var fittingSize: NSSize { host.fittingSize }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        host.frame = bounds
        clicks.frame = bounds
    }
}

/// Where the buttons are, in the hosting view's own points, and what each does.
final class CanvasButtonMap {
    struct Entry {
        var frame: CGRect = .null
        var action: () -> Void = {}
        /// The button drawn under this id now. One it took over from may go away after it has come.
        var owner: UUID?
    }
    var entries: [String: Entry] = [:]

    func button(at point: CGPoint) -> String? { entries.first { $0.value.frame.contains(point) }?.key }
}

private nonisolated let canvasHostSpace = "canvas-host"

struct CanvasHostRoot<Content: View>: View {
    let map: CanvasButtonMap
    var content: Content

    var body: some View {
        content
            .coordinateSpace(.named(canvasHostSpace))
            .environment(\.canvasButtons, map)
    }
}

extension EnvironmentValues {
    @Entry var canvasButtons: CanvasButtonMap?
}

/// A button inside a `CanvasHostingView`. `id` is its own among the buttons there.
struct CanvasButton<Label: View>: View {
    let id: String
    var kind: DSButtonStyle.Kind
    var action: () -> Void
    @ViewBuilder var label: Label
    @Environment(\.canvasButtons) private var map
    @State private var me = UUID()

    var body: some View {
        let _ = claim()
        Button(action: action) { label }
            .buttonStyle(.ds(kind))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(canvasHostSpace)) } action: {
                map?.entries[id, default: .init()].frame = $0
            }
            .onDisappear { if map?.entries[id]?.owner == me { map?.entries[id] = nil } }
    }

    private func claim() {
        map?.entries[id, default: .init()].action = action
        map?.entries[id]?.owner = me
    }
}

extension CanvasButton where Label == Text {
    init(_ title: String, id: String, kind: DSButtonStyle.Kind, action: @escaping () -> Void) {
        self.init(id: id, kind: kind, action: action) { Text(title) }
    }
}

/// Takes the clicks on the buttons below it and lets every other one through.
final class CanvasClickView: NSView {
    private let map: CanvasButtonMap
    private var pressed: String? { didSet { needsDisplay = true } }
    private var isOver = false { didSet { if isOver != oldValue { needsDisplay = true } } }

    init(map: CanvasButtonMap) {
        self.map = map
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHiddenOrHasHiddenAncestor else { return nil }
        return map.button(at: convert(point, from: superview)) == nil ? nil : self
    }

    // As SwiftUI's own buttons do, so one click is enough when another app is in front.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        pressed = map.button(at: convert(event.locationInWindow, from: nil))
        isOver = pressed != nil
    }

    override func mouseDragged(with event: NSEvent) {
        isOver = pressed != nil && map.button(at: convert(event.locationInWindow, from: nil)) == pressed
    }

    // Let go off the button, it does nothing, as any button.
    override func mouseUp(with event: NSEvent) {
        let released = map.button(at: convert(event.locationInWindow, from: nil))
        let action = pressed != nil && released == pressed ? pressed.flatMap { map.entries[$0]?.action } : nil
        pressed = nil
        isOver = false
        action?()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isOver, let pressed, let frame = map.entries[pressed]?.frame else { return }
        NSColor(Palette.hover.color).setFill()
        NSBezierPath(roundedRect: frame, xRadius: DS.Radius.s, yRadius: DS.Radius.s).fill()
    }
}
