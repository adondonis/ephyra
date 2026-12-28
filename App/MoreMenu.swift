import SwiftUI

/// A menu behind three dots, which are easier to hit than they look.
struct MoreMenu<Content: View>: View {
    var title: LocalizedStringKey = "More"
    /// The room that the dots take up, with them in the middle. Nil is as small as they are.
    var width: CGFloat?
    var height: CGFloat?
    /// How far beyond that a touch still counts. Does not move anything else.
    let reach: EdgeInsets
    @ViewBuilder let content: Content

    var body: some View {
        Menu { content } label: {
            // All of it inside the label, because a menu ignores touches next to that.
            Label(title, systemImage: "ellipsis")
                .labelStyle(.iconOnly)
                .frame(width: width, height: height)
                .padding(reach)
                .contentShape(.rect)
        }
        .menuOrder(.fixed)
        .padding(EdgeInsets(
            top: -reach.top, leading: -reach.leading, bottom: -reach.bottom, trailing: -reach.trailing
        ))
    }
}
