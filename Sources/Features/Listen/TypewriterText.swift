import SwiftUI

/// A reusable, game-dialogue-style text reveal.
///
/// Copied from parso-voxglass's TypewriterText. The full string is laid out
/// invisibly so the surrounding view keeps a stable height while the visible
/// copy types on. Reduce Motion and VoiceOver get the complete string
/// immediately.
struct TypewriterText: View {
    let text: String
    var characterDelay: Duration = .milliseconds(14)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealedCount = 0

    private var revealed: String {
        String(text.prefix(revealedCount))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Reserve the final size so a two-line blurb never jumps between
            // one and two lines while it types.
            Text(text)
                .opacity(0)
                .accessibilityHidden(true)

            Text(revealed)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .task(id: text) {
            if reduceMotion {
                revealedCount = text.count
                return
            }
            revealedCount = 0
            for count in 0...text.count {
                guard !Task.isCancelled else { return }
                revealedCount = count
                if count < text.count {
                    try? await Task.sleep(for: characterDelay)
                }
            }
        }
    }
}
