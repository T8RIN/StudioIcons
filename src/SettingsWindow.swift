import AppKit

final class SettingsWindow: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let window = NSWindow(
        contentRect: .zero,
        styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
        backing: .buffered,
        defer: false
    )
    private let picker = AccentPicker()
    private let installed = files.fileExists(atPath: agent.path)

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenu()
        window.title = text("window.title")
        window.isOpaque = false
        window.backgroundColor = .clear
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.toolbarStyle = .unified
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self

        let title = NSTextField(labelWithString: text(installed ? "color.title" : "install.title"))
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        let subtitle = NSTextField(wrappingLabelWithString: text(installed ? "color.subtitle" : "install.subtitle"))
        subtitle.textColor = .secondaryLabelColor
        subtitle.alignment = .center
        subtitle.preferredMaxLayoutWidth = 330

        let primary = NSButton(title: text(installed ? "action.apply" : "action.install"), target: self, action: #selector(apply))
        primary.keyEquivalent = "\r"
        let action = installed ? #selector(turnOff) : #selector(closeWindow)
        let secondary = NSButton(title: text(installed ? "action.disable" : "action.cancel"), target: self, action: action)
        let buttons = NSStackView(views: [secondary, primary])
        buttons.distribution = .fillEqually
        buttons.spacing = 10
        for button in [primary, secondary] {
            button.bezelStyle = .push
            button.controlSize = .large
        }

        let stack = NSStackView(views: [title, subtitle, picker, buttons])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.setCustomSpacing(6, after: title)
        stack.setCustomSpacing(18, after: picker)
        if installed {
            let settings = NSButton(title: text("action.management"), target: self, action: #selector(manageAccess))
            settings.bezelStyle = .accessoryBarAction
            settings.controlSize = .small
            settings.contentTintColor = .secondaryLabelColor
            stack.addArrangedSubview(settings)
        }
        subtitle.widthAnchor.constraint(equalToConstant: 330).isActive = true
        buttons.widthAnchor.constraint(equalTo: subtitle.widthAnchor).isActive = true
        let background = NSVisualEffectView()
        background.material = .sidebar
        background.blendingMode = .behindWindow
        background.state = .active
        stack.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: background.topAnchor, constant: 52),
            stack.centerXAnchor.constraint(equalTo: background.centerXAnchor),
            stack.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -22)
        ])
        let size = stack.fittingSize
        window.setContentSize(NSSize(width: size.width + 48, height: size.height + 74))
        window.contentView = background
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func setupMenu() {
        let bar = NSMenu()
        func submenu(_ key: String) -> NSMenu {
            let item = bar.addItem(withTitle: text(key), action: nil, keyEquivalent: "")
            let menu = NSMenu(title: text(key))
            item.submenu = menu
            return menu
        }
        let main = submenu("app.name")
        main.addItem(withTitle: text("action.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = submenu("menu.edit")
        edit.addItem(withTitle: text("menu.copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: text("menu.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: text("menu.selectAll"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let windows = submenu("menu.window")
        windows.addItem(withTitle: text("action.minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: text("action.close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
        NSApp.windowsMenu = windows
    }

    private func handle(_ error: Error) {
        if (error as? CocoaError)?.code == .userCancelled { return }
        let alert = NSAlert()
        alert.messageText = text("app.name")
        alert.informativeText = error.localizedDescription
        if error is AccessDenied {
            alert.addButton(withTitle: text("action.management"))
            alert.addButton(withTitle: text("action.cancel"))
        }
        alert.beginSheetModal(for: window) { response in
            if error is AccessDenied && response == .alertFirstButtonReturn { self.manageAccess() }
        }
    }

    @objc private func apply() {
        if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.orderOut(nil) }
        do {
            let found = try install(accent: picker.selection)
            if installed && found {
                closeWindow()
            } else {
                let alert = NSAlert()
                alert.messageText = text("install.done")
                alert.informativeText = text(found ? "install.restart" : "install.wait")
                alert.beginSheetModal(for: window) { _ in self.closeWindow() }
            }
        } catch { handle(error) }
    }

    @objc private func turnOff() {
        let alert = NSAlert()
        alert.messageText = text("confirm.disable")
        alert.addButton(withTitle: text("action.cancel"))
        alert.addButton(withTitle: text("action.disable")).hasDestructiveAction = true
        alert.beginSheetModal(for: window) { response in
            guard response == .alertSecondButtonReturn else { return }
            do {
                try disable()
                self.closeWindow()
            } catch { self.handle(error) }
        }
    }

    @objc private func manageAccess() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AppBundles") {
            workspace.open(url)
        }
    }

    @objc private func closeWindow() { window.close() }

    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }
}
