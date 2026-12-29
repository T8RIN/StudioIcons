import AppKit

let home = files.homeDirectoryForCurrentUser
let applications = home.appendingPathComponent("Applications", isDirectory: true)
let systemApplications = URL(fileURLWithPath: "/Applications", isDirectory: true)
let library = home.appendingPathComponent("Library", isDirectory: true)
let tool = applications.appendingPathComponent("Studio Icons.app", isDirectory: true)
let source = Bundle.main.bundleURL
let label = "local.studioicons.agent"
let agent = library.appendingPathComponent("LaunchAgents/\(label).plist")
let domain = "gui/\(getuid())"
let delivery = IconDelivery(
    tool: tool,
    candidates: [applications, systemApplications].map { $0.appendingPathComponent("Android Studio.app", isDirectory: true) },
    state: library.appendingPathComponent("Application Support/Studio Icons/receipt.plist")
)

func launchctl(_ arguments: String...) throws -> Bool {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    task.arguments = arguments
    task.standardOutput = FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    try task.run()
    task.waitUntilExit()
    return task.terminationStatus == 0
}

func install(accent: Accent = .selected) throws -> Bool {
    try files.createDirectory(at: applications, withIntermediateDirectories: true)
    if !files.fileExists(atPath: tool.path) {
        try files.copyItem(at: source, to: tool)
    }
    guard Bundle(url: tool)?.bundleIdentifier == Bundle.main.bundleIdentifier,
          let executable = Bundle(url: tool)?.executableURL, let original = Bundle.main.executableURL,
          files.contentsEqual(atPath: executable.path, andPath: original.path),
          tool.resolvingSymlinksInPath().path == tool.path else {
        throw Failure(text("В ~/Applications уже есть другая версия Studio Icons. Открой её или убери перед установкой.",
                           "Another version of Studio Icons is in ~/Applications. Open it or move it before installing."))
    }
    let found = try delivery.apply(interactive: true, preference: accent)
    Accent.selected = accent
    if try launchctl("print", "\(domain)/\(label)") { return found }

    let paths = [applications.path, systemApplications.path, library.appendingPathComponent("Preferences/.GlobalPreferences.plist").path]
        + delivery.candidates.flatMap { [$0.path, $0.appendingPathComponent("Contents/Info.plist").path] }
    let job: [String: Any] = [
        "Label": label,
        "ProgramArguments": [executable.path, "--apply"],
        "RunAtLoad": true,
        "WatchPaths": paths,
        "ThrottleInterval": 3
    ]
    do {
        try files.createDirectory(at: agent.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
        try data.write(to: agent, options: .atomic)
        guard try launchctl("bootstrap", domain, agent.path) else {
            throw Failure(text("Не удалось включить LaunchAgent. Проверь разрешения в разделе «Объекты входа и расширения».",
                               "Could not enable the LaunchAgent. Check Login Items & Extensions in System Settings."))
        }
    } catch {
        try? files.removeItem(at: agent)
        try delivery.restore()
        throw error
    }
    return found
}

func disable() throws {
    let service = "\(domain)/\(label)"
    if try launchctl("print", service), try !launchctl("bootout", service) {
        throw Failure(text("Не удалось остановить LaunchAgent.", "Could not stop the LaunchAgent."))
    }
    try delivery.restore()
    if files.fileExists(atPath: agent.path) { try files.removeItem(at: agent) }
}

func show(_ title: String, _ body: String, buttons: [String], picker: AccentPicker? = nil) -> NSApplication.ModalResponse {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = body
    for title in buttons { alert.addButton(withTitle: title) }
    alert.accessoryView = picker
    NSApp.activate(ignoringOtherApps: true)
    defer {
        if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.orderOut(nil) }
    }
    return alert.runModal()
}

func appManagement() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AppBundles") {
        workspace.open(url)
    }
}

func manage() throws {
    let done = text("Готово", "Done")
    let picker = AccentPicker()
    if files.fileExists(atPath: agent.path) {
        let reply = show(
            text("Цвет циркуля", "Compass color"),
            text("Выбери цвет для светлого и тёмного значка Android Studio. Для прозрачного и тонированного цвет задаёт macOS.",
                 "Choose a color for the light and dark Android Studio icons. macOS handles Clear and Tinted styles."),
            buttons: [text("Применить", "Apply"), text("Управление приложениями", "App Management"), text("Отключить", "Disable")], picker: picker
        )
        if reply == .alertFirstButtonReturn { _ = try install(accent: picker.selection) }
        if reply == .alertSecondButtonReturn { appManagement() }
        if reply == .alertThirdButtonReturn { try disable() }
        return
    }
    let reply = show(
        text("Значок Android Studio", "Android Studio icon"),
        text("Выбери цвет циркуля. Значок подстроится под оформление macOS. LaunchAgent вернёт его после обновления Android Studio.",
             "Pick a compass color. The icon follows macOS, and a user LaunchAgent restores it after Android Studio updates."),
        buttons: [text("Установить", "Install"), text("Отмена", "Cancel")], picker: picker
    )
    guard reply == .alertFirstButtonReturn else { return }
    let found = try install(accent: picker.selection)
    let body = found
        ? text("Если в Dock остался старый значок, он обновится при следующем запуске Android Studio.", "If the old icon is still in the Dock, it will refresh the next time Android Studio opens.")
        : text("Значок появится, когда Android Studio будет в ~/Applications или /Applications.", "The icon will be applied when Android Studio appears in ~/Applications or /Applications.")
    _ = show(text("Установка завершена", "Studio Icons installed"), body + "\n\n" + text("Чтобы отключить, снова открой Studio Icons.", "Open Studio Icons again to disable it."), buttons: [done])
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let command = CommandLine.arguments.dropFirst().first
do {
    switch command {
    case "--apply":
        if files.fileExists(atPath: agent.path) { try delivery.apply() }
    case "--install": print(try install() ? "Installed" : "Waiting for Android Studio")
    case "--disable": try disable()
    default: try manage()
    }
} catch CocoaError.userCancelled {
    exit(0)
} catch {
    if ["--apply", "--install", "--disable"].contains(command) {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    } else if error is AccessDenied {
        let reply = show("Studio Icons", error.localizedDescription,
                         buttons: [text("Управление приложениями", "App Management"), text("Отмена", "Cancel")])
        if reply == .alertFirstButtonReturn { appManagement() }
    } else {
        _ = show("Studio Icons", error.localizedDescription, buttons: ["OK"])
    }
    exit(1)
}
