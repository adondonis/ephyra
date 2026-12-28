import SwiftUI

extension EnvironmentValues {
    /// The accent color. Only for what stands out from the rest: the song that plays, the current tab or account,
    /// switches that are on, and the main button of a page. Everything else has the color of text.
    @Entry var highlight = Color.blue
}

/// A switch in the accent color, while the buttons around it have the color of text.
struct HighlightToggleStyle: ToggleStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .tint(color)
    }
}
