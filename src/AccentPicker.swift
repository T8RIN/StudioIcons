import AppKit

final class AccentPicker: NSStackView {
    private(set) var selection = Accent.selected
    private var previews: [(NSImage, NSImageView)] = []
    private let label = NSTextField(labelWithString: "")
    private var swatches: [NSButton] = []

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .centerX
        spacing = 6

        let icons = NSStackView()
        icons.spacing = 0
        for style in ["RegularLight", "RegularDark"] {
            guard let url = Bundle.main.url(forResource: style, withExtension: "png", subdirectory: "Previews"),
                  let image = NSImage(contentsOf: url) else { continue }
            let view = NSImageView()
            previews.append((image, view))
            icons.addArrangedSubview(view)
        }
        addArrangedSubview(icons)

        let row = NSStackView()
        row.spacing = 7
        for accent in Accent.presets {
            let button = NSButton(image: NSImage(), target: self, action: #selector(selectColor))
            button.isBordered = false
            button.toolTip = accent.title
            swatches.append(button)
            row.addArrangedSubview(button)
        }
        let custom = NSButton(image: NSImage(), target: self, action: #selector(chooseColor))
        custom.isBordered = false
        custom.toolTip = text("color.custom")
        swatches.append(custom)
        row.addArrangedSubview(custom)
        row.edgeInsets = NSEdgeInsets(top: 7, left: 9, bottom: 7, right: 9)
        row.heightAnchor.constraint(equalToConstant: 49).isActive = true
        let glass = NSGlassEffectView()
        glass.cornerRadius = 25
        glass.contentView = row
        addArrangedSubview(glass)

        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        label.textColor = .secondaryLabelColor
        addArrangedSubview(label)
        refresh()
        frame.size = fittingSize
    }

    required init?(coder: NSCoder) { nil }

    @objc private func selectColor(_ sender: NSButton) {
        guard let index = swatches.firstIndex(of: sender) else { return }
        if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.orderOut(nil) }
        selection = Accent.presets[index]
        refresh()
    }

    @objc private func chooseColor() {
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.isContinuous = true
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSColorPanel.colorDidChangeNotification, object: panel)
        panel.color = selection.color
        center.addObserver(self, selector: #selector(colorChanged),
                           name: NSColorPanel.colorDidChangeNotification, object: panel)
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func colorChanged(_ note: Notification) {
        guard let panel = note.object as? NSColorPanel, panel.isVisible else { return }
        let color = Accent.from(panel.color)
        guard color != selection else { return }
        selection = color
        refresh()
    }

    private func refresh() {
        label.stringValue = selection.title
        for (image, view) in previews {
            guard let bitmap = try? render(image, pixels: 224) else { continue }
            selection.apply(to: bitmap)
            let result = NSImage(size: NSSize(width: 112, height: 112))
            bitmap.size = result.size
            result.addRepresentation(bitmap)
            view.image = result
        }
        for (index, button) in swatches.enumerated() {
            let custom = index == Accent.presets.count
            let accent = custom ? selection : Accent.presets[index]
            let selected = custom ? !Accent.presets.contains(selection) : selection == accent
            button.image = NSImage(size: NSSize(width: 35, height: 35), flipped: false) { rect in
                let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 4, dy: 4))
                if custom && !selected {
                    let colors = (0...5).map { NSColor(hue: CGFloat($0) / 6, saturation: 0.85, brightness: 1, alpha: 1) }
                    NSGradient(colors: colors)?.draw(in: circle, angle: 50)
                    let plus = NSBezierPath()
                    plus.move(to: NSPoint(x: 11, y: 17.5))
                    plus.line(to: NSPoint(x: 24, y: 17.5))
                    plus.move(to: NSPoint(x: 17.5, y: 11))
                    plus.line(to: NSPoint(x: 17.5, y: 24))
                    plus.lineWidth = 2.5
                    plus.lineCapStyle = .round
                    NSColor.white.setStroke()
                    plus.stroke()
                    return true
                }
                accent.color.set()
                circle.fill()
                if selected {
                    let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
                    ring.lineWidth = 2
                    ring.stroke()
                    let check = NSBezierPath()
                    check.move(to: NSPoint(x: 11.5, y: 17.5))
                    check.line(to: NSPoint(x: 16, y: 13))
                    check.line(to: NSPoint(x: 24, y: 22))
                    check.lineWidth = 2.5
                    check.lineCapStyle = .round
                    check.lineJoinStyle = .round
                    let light = (accent.color.usingColorSpace(.genericGray)?.whiteComponent ?? 0) > 0.8
                    (light ? NSColor.black : .white).setStroke()
                    check.stroke()
                }
                return true
            }
        }
    }
}
