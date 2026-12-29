import AppKit

enum Accent: Equatable, Codable {
    case blue, violet, pink, orange, green, teal

    case custom(UInt32)

    static let presets: [Accent] = [.blue, .violet, .pink, .orange, .green, .teal]

    static func from(_ color: NSColor) -> Accent {
        guard let c = color.usingColorSpace(.sRGB) else { return .blue }
        func byte(_ value: CGFloat) -> UInt32 { UInt32((max(0, min(value, 1)) * 255).rounded()) }
        return .custom(byte(c.redComponent) << 16 | byte(c.greenComponent) << 8 | byte(c.blueComponent))
    }

    var title: String {
        switch self {
        case .blue: text("Синий", "Blue")
        case .violet: text("Фиолетовый", "Violet")
        case .pink: text("Розовый", "Pink")
        case .orange: text("Оранжевый", "Orange")
        case .green: text("Зелёный", "Green")
        case .teal: text("Бирюзовый", "Teal")
        case .custom(let rgb): String(format: "#%06X", rgb)
        }
    }

    private var palette: (base: SIMD3<Float>, light: SIMD3<Float>) {
        switch self {
        case .custom(let rgb):
            let color = SIMD3(Float(rgb >> 16), Float((rgb >> 8) & 255), Float(rgb & 255)) / 255
            let gain = SIMD3<Float>(repeating: 0.2) + color * 0.32
            return (color - gain * 0.52, gain)
        case .blue: return ([0, 0, 1], [0, 1, 0])
        case .violet: return ([0.42, 0, 1], [0.44, 0.54, 0])
        case .pink: return ([1, 0, 0.20], [0, 0.38, 0.65])
        case .orange: return ([1, 0.03, 0], [0, 1.04, 0.04])
        case .green: return ([0, 0.56, 0.24], [0.12, 0.64, 0.36])
        case .teal: return ([0, 0.42, 0.84], [0, 0.85, 0.18])
        }
    }

    var color: NSColor {
        let rgb = palette.base + palette.light * 0.52
        return NSColor(srgbRed: CGFloat(rgb.x), green: CGFloat(rgb.y), blue: CGFloat(rgb.z), alpha: 1)
    }

    func apply(to bitmap: NSBitmapImageRep) {
        guard self != .blue, let bytes = bitmap.bitmapData,
              bitmap.bitsPerPixel == 32, bitmap.samplesPerPixel == 4, !bitmap.isPlanar else { return }
        let (base, light) = palette
        let width = bitmap.pixelsWide
        let height = bitmap.pixelsHigh
        let pivotRadius = Float(width) * 0.075
        for y in 0..<height {
            let row = bytes.advanced(by: y * bitmap.bytesPerRow)
            let dy = Float(y) + 0.5 - Float(height) * 0.33
            for x in 0..<width {
                let pixel = row.advanced(by: 4 * x)
                let red = Float(pixel[0])
                let green = Float(pixel[1])
                let blue = Float(pixel[2])
                let chroma = blue - red
                guard blue > green, chroma > 18 else { continue }
                let dx = Float(x) + 0.5 - Float(width) * 0.5
                if dx * dx + dy * dy < pivotRadius * pivotRadius { continue }
                // Blue supplies the base pigment, green its highlight and red the neutral component.
                let shade = max(green - red, 0)
                let target = SIMD3(repeating: red) + base * chroma + light * shade
                let mix = min(1, (chroma - 18) / 32, (blue - green) / 20)
                let rgb = SIMD3(red, green, blue)
                let result = rgb + (target - rgb) * mix
                pixel[0] = UInt8(max(0, min(blue, result.x)) + 0.5)
                pixel[1] = UInt8(max(0, min(blue, result.y)) + 0.5)
                pixel[2] = UInt8(max(0, min(blue, result.z)) + 0.5)
            }
        }
    }
}

extension Accent {
    static var selected: Accent {
        get {
            guard let data = UserDefaults.standard.data(forKey: "accent") else { return .blue }
            return (try? JSONDecoder().decode(Accent.self, from: data)) ?? .blue
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "accent") }
    }
}
