import AppKit
import SwiftUI

/// Owns the menu bar item. Left click opens the clipboard popup,
/// right click (or Control-click) opens a small menu with "Settings".
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = ClipboardStore()
    private var statusItem: NSStatusItem?
    private var panel: PopupPanel?
    private var outsideClickMonitor: Any?
    private var lastOutsideCloseDate = Date.distantPast
    private var hotKey: GlobalHotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(
            withLength: NSStatusItem.variableLength
        )
        if let button = item.button {
            button.image = NSImage(
                systemSymbolName: "doc.on.clipboard",
                accessibilityDescription: "Clipboard"
            )
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
        panel = makePanel()

        // Global shortcut: ⌥V opens or closes the popup from anywhere.
        hotKey = GlobalHotKey.cmdOptionV { [weak self] in
            self?.togglePanelFromHotKey()
        }
        #if DEBUG
            if hotKey == nil {
                print("quickboard: could not register ⌥V (is another app using it?)")
            }
        #endif

        // Close the popup when Settings opens or the app is switched away from.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(closePanel),
            name: .quickboardClosePopover,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(closePanel),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )
    }

    // MARK: - Popup panel

    /// A borderless, rounded, blurred panel (no arrow), like SwiftUI's MenuBarExtra window.
    private func makePanel() -> PopupPanel {
        let hosting = NSHostingView(
            rootView: ContentView().environmentObject(store)
        )
        let size = hosting.fittingSize  // ContentView has its own fixed size

        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true

        hosting.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            hosting.trailingAnchor.constraint(
                equalTo: background.trailingAnchor
            ),
            hosting.topAnchor.constraint(equalTo: background.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])

        let panel = PopupPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = background
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }

    private func showPanel(from button: NSStatusBarButton) {
        guard let panel, let buttonWindow = button.window else { return }

        let buttonFrame = buttonWindow.convertToScreen(
            button.convert(button.bounds, to: nil)
        )
        let size = panel.frame.size
        let visible =
            (buttonWindow.screen ?? NSScreen.main)?.visibleFrame ?? .zero

        // Right edge lines up with the menu bar icon, then stays inside the screen.
        var x = buttonFrame.maxX - size.width
        x = max(visible.minX + 8, min(x, visible.maxX - size.width - 8))
        let y = buttonFrame.minY - size.height - 2

        panel.setFrameOrigin(NSPoint(x: x, y: y))
        panel.makeKeyAndOrderFront(nil)
        startOutsideClickMonitor()
    }

    @objc private func closePanel() {
        panel?.orderOut(nil)
        stopOutsideClickMonitor()
    }

    private func togglePanelFromHotKey() {
        guard let button = statusItem?.button else { return }
        if panel?.isVisible == true {
            closePanel()
        } else {
            showPanel(from: button)
        }
    }

    // Clicks in other apps or on the desktop close the popup.
    private func startOutsideClickMonitor() {
        stopOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                strongSelf.lastOutsideCloseDate = Date()
                strongSelf.closePanel()
            }
        }
    }

    private func stopOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    // MARK: - Clicks

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRightClick =
            event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true

        #if DEBUG
            print(
                "quickboard: icon clicked, event = \(String(describing: event?.type)), popup visible = \(panel?.isVisible == true)"
            )
        #endif

        if isRightClick {
            showContextMenu(from: sender)
        } else if panel?.isVisible == true {
            closePanel()
        } else if Date().timeIntervalSince(lastOutsideCloseDate) < 0.4 {
            // This click is the one that just closed the popup (the outside-click
            // monitor saw the mouse-down), so don't open it again.
        } else {
            showPanel(from: sender)
        }
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        closePanel()

        let row = TrailingIconRow(title: "Settings", symbolName: "gear.circle")
        {
            SettingsWindowController.shared.show()
        }
        let menuItem = NSMenuItem()
        menuItem.view = row

        let menu = NSMenu()
        menu.addItem(menuItem)
        menu.popUp(
            positioning: nil,
            at: NSPoint(x: 0, y: button.bounds.height + 5),
            in: button
        )
    }
}

/// A panel that can take keyboard focus (for the search box) and closes with Esc.
private final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }
}

/// A menu row with the title on the left and an SF Symbol on the right.
/// (A normal NSMenuItem can only put its image on the left, so this draws the row itself.)
private final class TrailingIconRow: NSView {
    private let title: String
    private let symbolName: String
    private let onSelect: @MainActor () -> Void
    private var isHighlighted = false { didSet { needsDisplay = true } }

    init(
        title: String,
        symbolName: String,
        onSelect: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.symbolName = symbolName
        self.onSelect = onSelect
        super.init(frame: NSRect(x: 0, y: 0, width: 180, height: 24))
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [
                    .mouseEnteredAndExited, .activeAlways, .inVisibleRect,
                ],
                owner: self,
                userInfo: nil
            )
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHighlighted {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(
                roundedRect: bounds.insetBy(dx: 5, dy: 1),
                xRadius: 5,
                yRadius: 5
            ).fill()
        }
        let color: NSColor =
            isHighlighted ? .selectedMenuItemTextColor : .labelColor

        // Title, on the left
        let text = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.menuFont(ofSize: 0),
                .foregroundColor: color,
            ]
        )
        let textSize = text.size()
        text.draw(at: NSPoint(x: 16, y: (bounds.height - textSize.height) / 2))

        // Icon, on the right, tinted to match the text
        let config = NSImage.SymbolConfiguration(
            pointSize: 14,
            weight: .regular
        )
        guard
            let symbol = NSImage(
                systemSymbolName: symbolName,
                accessibilityDescription: nil
            )?
            .withSymbolConfiguration(config)
        else { return }
        let tinted = NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        let size = tinted.size
        tinted.draw(
            in: NSRect(
                x: bounds.width - 16 - size.width,
                y: (bounds.height - size.height) / 2,
                width: size.width,
                height: size.height
            )
        )
    }

    override func mouseEntered(with event: NSEvent) { isHighlighted = true }
    override func mouseExited(with event: NSEvent) { isHighlighted = false }

    override func mouseUp(with event: NSEvent) {
        enclosingMenuItem?.menu?.cancelTracking()
        let action = onSelect
        Task { @MainActor in action() }  // run after the menu has closed
    }
}

