import Foundation

/// A page background taken from artwork, dark enough for light text. Components are sRGB, from 0 to 1.
public struct BackgroundColor: Hashable, Sendable {
    public let red, green, blue: Double

    /// Gray text on top keeps a contrast of about 4.5 to 1 up to this brightness.
    static let maxLuminance = 0.04

    /// How much of an image has to be dark for only its dark parts to count.
    static let darkShare = 0.2

    /// The most common color in an image, or in its dark parts if it has enough of them. The image is given as red, green, blue and alpha bytes. Nil if there is nothing to see.
    public init?(dominantIn pixels: [UInt8]) {
        var colors: [SIMD3<Double>] = []
        for start in stride(from: 0, to: pixels.count - 3, by: 4) where pixels[start + 3] >= 128 {
            colors.append(SIMD3(Double(pixels[start]), Double(pixels[start + 1]), Double(pixels[start + 2])) / 255)
        }
        // Otherwise black and white would average to a gray that is in neither.
        let dark = colors.filter { Self.luminance(ofLinear: Self.linear($0)) <= Self.maxLuminance }
        if Double(dark.count) >= Double(colors.count) * Self.darkShare { colors = dark }

        // One group for each of 12 hues, plus one for grays.
        var groups = Array(repeating: (weight: 0.0, sum: SIMD3<Double>.zero), count: 13)
        for color in colors {
            let chroma = color.max() - color.min()
            // Favors colors a little, so that a white or black border does not decide.
            let weight = 0.3 + chroma
            let group = chroma < 0.1 ? 12 : Self.hue(of: color, chroma: chroma)
            groups[group].weight += weight
            groups[group].sum += color * weight
        }
        guard let largest = groups.max(by: { $0.weight < $1.weight }), largest.weight > 0 else { return nil }

        var linear = Self.linear(largest.sum / largest.weight)
        let luminance = Self.luminance(ofLinear: linear)
        if luminance > Self.maxLuminance { linear *= Self.maxLuminance / luminance }
        red = pow(linear.x, 1 / 2.2)
        green = pow(linear.y, 1 / 2.2)
        blue = pow(linear.z, 1 / 2.2)
    }

    private static func linear(_ color: SIMD3<Double>) -> SIMD3<Double> {
        SIMD3(pow(color.x, 2.2), pow(color.y, 2.2), pow(color.z, 2.2))
    }

    private static func luminance(ofLinear color: SIMD3<Double>) -> Double {
        0.2126 * color.x + 0.7152 * color.y + 0.0722 * color.z
    }

    /// From 0 to 11, with pure red in the middle of 0.
    private static func hue(of color: SIMD3<Double>, chroma: Double) -> Int {
        let sixth = if color.x == color.max() {
            (color.y - color.z) / chroma
        } else if color.y == color.max() {
            (color.z - color.x) / chroma + 2
        } else {
            (color.x - color.y) / chroma + 4
        }
        return (Int((sixth * 2).rounded()) + 12) % 12
    }
}
