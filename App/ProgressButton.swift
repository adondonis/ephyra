import SwiftUI

/// A full-width form button that shows a spinner while its work is running.
struct ProgressButton: View {
    let title: LocalizedStringKey
    let isBusy: Bool
    let action: () -> Void

    @Environment(\.highlight) private var highlight

    init(_ title: LocalizedStringKey, isBusy: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isBusy = isBusy
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if isBusy {
                    ProgressView()
                }
            }
        }
        .tint(highlight)
        .disabled(isBusy)
    }
}
