import AppKit

guard CommandLine.arguments.count > 2, CommandLine.arguments[1] == "--preview" else { exit(0) }

let app = NSApplication.shared
let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
let preview = try render(icon, pixels: 256)
guard let png = preview.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
