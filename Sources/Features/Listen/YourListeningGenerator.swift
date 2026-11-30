import Foundation
import TonearmCore

#if canImport(FoundationModels)
import FoundationModels
#endif

/// Generates the short "Your Listening" blurb with Apple's on-device
/// Foundation Model. Every failure path falls back to the deterministic
/// composer so Listen still explains the week when Apple Intelligence is
/// unavailable.
enum YourListeningGenerator {
    @MainActor
    @available(iOS 27.0, *)
    static func summary(for context: YourListeningContext) async -> String {
        let fallback = YourListeningSummaryComposer.fallback(for: context)

        #if canImport(FoundationModels)
        guard case .available = SystemLanguageModel.default.availability else {
            return fallback
        }
        do {
            let session = LanguageModelSession(instructions: """
                You write short, friendly listening summaries for Platterhead, \
                a music player. Keep the tone encouraging and specific. Never \
                invent artists, songs, or listening time.
                """)
            let response = try await session.respond(
                to: YourListeningSummaryComposer.prompt(for: context))
            let cleaned = YourListeningSummaryComposer.sanitized(response.content)
            return cleaned.isEmpty ? fallback : cleaned
        } catch {
            return fallback
        }
        #else
        return fallback
        #endif
    }
}
