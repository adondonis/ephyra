@testable import EphyraCore
import Foundation
import Testing

struct BackgroundColorTests {
    private func pixels(_ colors: (count: Int, rgba: [UInt8])...) -> [UInt8] {
        colors.flatMap { color in (0..<color.count).flatMap { _ in color.rgba } }
    }

    private func luminance(_ color: BackgroundColor) -> Double {
        0.2126 * pow(color.red, 2.2) + 0.7152 * pow(color.green, 2.2) + 0.0722 * pow(color.blue, 2.2)
    }

    @Test(arguments: [
        [255, 255, 255, 255], [255, 255, 0, 255], [255, 0, 0, 255], [0, 255, 255, 255], [0, 0, 255, 255],
    ] as [[UInt8]])
    func brightColorsAreDarkened(rgba: [UInt8]) throws {
        let color = try #require(BackgroundColor(dominantIn: rgba))
        #expect(abs(luminance(color) - BackgroundColor.maxLuminance) < 0.0001)
    }

    @Test func darkColorsStayAsTheyAre() throws {
        let color = try #require(BackgroundColor(dominantIn: [20, 10, 40, 255]))
        #expect(abs(color.red - 20 / 255) < 0.001)
        #expect(abs(color.green - 10 / 255) < 0.001)
        #expect(abs(color.blue - 40 / 255) < 0.001)
    }

    @Test func mostCommonColorWins() throws {
        let color = try #require(BackgroundColor(dominantIn: pixels((60, [200, 30, 30, 255]), (40, [30, 30, 200, 255]))))
        #expect(color.red > color.blue * 2)
    }

    @Test func colorBeatsAPlainBorderButNotASmallDetail() throws {
        let border = try #require(BackgroundColor(dominantIn: pixels((60, [255, 255, 255, 255]), (40, [200, 30, 30, 255]))))
        #expect(border.red > border.green * 2)
        let detail = try #require(BackgroundColor(dominantIn: pixels((95, [128, 128, 128, 255]), (5, [200, 30, 30, 255]))))
        #expect(abs(detail.red - detail.green) < 0.001)
    }

    @Test func darkPartsWinIfThereAreEnough() throws {
        let white: [UInt8] = [255, 255, 255, 255], black: [UInt8] = [15, 15, 15, 255]
        let photo = try #require(BackgroundColor(dominantIn: pixels((70, white), (30, black))))
        #expect(abs(photo.red - 15 / 255) < 0.001)
        let caption = try #require(BackgroundColor(dominantIn: pixels((90, white), (10, black))))
        #expect(abs(luminance(caption) - BackgroundColor.maxLuminance) < 0.0001)
    }

    @Test func nothingVisibleIsNil() {
        #expect(BackgroundColor(dominantIn: []) == nil)
        #expect(BackgroundColor(dominantIn: [255, 0, 0, 0]) == nil)
    }
}
