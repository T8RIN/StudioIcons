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
        throw Failure(text("install.existing"))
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
            throw Failure(text("error.start"))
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
        throw Failure(text("error.stop"))
    }
    try delivery.restore()
    if files.fileExists(atPath: agent.path) { try files.removeItem(at: agent) }
}

let app = NSApplication.shared
let command = CommandLine.arguments.dropFirst().first
if ["--apply", "--install", "--disable"].contains(command) {
    app.setActivationPolicy(.accessory)
    do {
        switch command {
        case "--install": print(try install() ? "Installed" : "Waiting for Android Studio")
        case "--disable": try disable()
        default: if files.fileExists(atPath: agent.path) { try delivery.apply() }
        }
    } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
    }
} else {
    let controller = SettingsWindow()
    app.setActivationPolicy(.regular)
    app.delegate = controller
    withExtendedLifetime(controller) { app.run() }
}
