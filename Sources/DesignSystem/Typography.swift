import SwiftUI

/// One type scale, three sizes: title, body, footnote.
///
/// Every call site keeps its semantic name (`callout`, `caption`, `micro`, …)
/// so behavior and intent stay readable, but each alias resolves to one of the
/// three sizes above. Weight and monospacing are modifiers of those sizes, not
/// additional text sizes. This is the phone-side half of the Watch's matching
/// `WatchTypography` scale.
enum Typography {
    static let title = Font.title2.weight(.bold)
    static let body = Font.body
    static let footnote = Font.footnote

    // Display and headline are weights/roles of the three sizes.
    static let display = title.weight(.heavy)
    static let headline = body.weight(.semibold)
    static let titleStrong = title
    static let bodyStrong = body.weight(.semibold)

    // Legacy semantic aliases intentionally converge on the three sizes.
    static let callout = body
    static let calloutStrong = bodyStrong
    static let caption = footnote
    static let captionStrong = footnote.weight(.semibold)
    static let micro = footnote
    static let microStrong = footnote.weight(.semibold)
    static let mono = footnote.monospacedDigit()
    static let monoStrong = footnote.weight(.semibold).monospacedDigit()
}
