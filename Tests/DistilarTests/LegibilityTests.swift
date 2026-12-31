import SwiftUI
import Testing

@testable import Distilar

/// What a voted button writes over the app's tint.
@MainActor
@Suite struct LegibilityTests {
    struct Tint: CustomTestStringConvertible {
        let name: String
        let red, green, blue: Double
        /// What must show on it: 1 for white, 0 for black.
        let content: Double
        var color: Color { Color(.sRGB, red: red / 255, green: green / 255, blue: blue / 255) }
        var testDescription: String { name }
    }

    @Test(arguments: [
        Tint(name: "deep indigo", red: 52, green: 71, blue: 204, content: 1),
        Tint(name: "system blue", red: 0, green: 122, blue: 255, content: 1),
        Tint(name: "system red", red: 255, green: 59, blue: 48, content: 1),
        Tint(name: "black", red: 0, green: 0, blue: 0, content: 1),
        Tint(name: "system orange", red: 255, green: 149, blue: 0, content: 0),
        Tint(name: "system green", red: 52, green: 199, blue: 89, content: 0),
        Tint(name: "system yellow", red: 255, green: 204, blue: 0, content: 0),
        Tint(name: "white", red: 255, green: 255, blue: 255, content: 0),
    ], [ColorScheme.light, .dark])
    func contentStandsOutFromTheTint(tint: Tint, scheme: ColorScheme) throws {
        let drawn = try centre(of: Rectangle().legible(onTint: true), tint: tint.color, scheme: scheme)
        for part in drawn { #expect(abs(part - tint.content) < 0.02) }
    }

    @Test func contentKeepsThePrimaryColourOffTheTint() throws {
        let light = try centre(of: Rectangle().legible(onTint: false), tint: .red, scheme: .light)
        let dark = try centre(of: Rectangle().legible(onTint: false), tint: .red, scheme: .dark)
        #expect(light.allSatisfy { $0 < 0.2 })
        #expect(dark.allSatisfy { $0 > 0.8 })
    }

    /// The red, green and blue in the middle of a view, from 0 to 1.
    private func centre(of view: some View, tint: Color, scheme: ColorScheme) throws -> [Double] {
        let renderer = ImageRenderer(
            content: view.frame(width: 20, height: 20)
                .background(scheme == .dark ? .black : .white)
                .tint(tint).environment(\.colorScheme, scheme)
        )
        let image = try #require(renderer.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: -10, y: -10, width: 20, height: 20))
        return pixel.prefix(3).map { Double($0) / 255 }
    }
}
