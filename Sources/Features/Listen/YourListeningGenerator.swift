import Foundation
import TonearmCore

#if canImport(FoundationModels)
import FoundationModels

/// The only free-text the model is allowed to invent. The leading facts
/// sentence is composed deterministically in `YourListeningSummaryComposer`,
/// so the small model cannot misstate the play count, artist, or track.
@Generable
struct ListeningBlurb: Sendable {
    @Guide(description: "One sentence interpreting the week, at most 18 words.")
    var observation: String

    @Guide(description: "One practical suggestion, at most 14 words.")
    var suggestion: String
}
#endif

/// Generates the short "Your Listening" blurb with Apple's on-device
/// Foundation Model. Every failure path falls back to the deterministic
/// composer so Listen still explains the week when Apple Intelligence is
/// unavailable.
///
/// Context budget: a session spends the same window on instructions, prompt,
/// the generable schema, and the response. This task sends one leading artist
/// and one leading track, never the whole library; it measures the real token
/// counts before asking the model, and falls back instead of pushing a small
/// model past its window.
enum YourListeningGenerator {
    @MainActor
    @available(iOS 27.0, *)
    static func summary(for context: YourListeningContext) async -> String {
        let fallback = YourListeningSummaryComposer.fallback(for: context)
        guard context.hasHistory else { return fallback }

        #if canImport(FoundationModels)
        let model = SystemLanguageModel.default
        guard case .available = model.availability else { return fallback }
        guard model.supportsLocale(.current) else { return fallback }

        let instructionsText = YourListeningSummaryComposer.instructions
        let promptText = YourListeningSummaryComposer.prompt(for: context)
        let prompt = Prompt { promptText }

        do {
            let instructionTokens = try await model.tokenCount(
                for: Instructions { instructionsText })
            let promptTokens = try await model.tokenCount(for: prompt)
            guard YourListeningPromptBudget.fits(
                promptTokens: promptTokens,
                instructionTokens: instructionTokens,
                contextSize: model.contextSize
            ) else {
                return fallback
            }

            let session = LanguageModelSession(instructions: {
                instructionsText
            })
            let response = try await session.respond(
                to: prompt,
                generating: ListeningBlurb.self,
                options: GenerationOptions(
                    temperature: 0.4,
                    maximumResponseTokens: YourListeningPromptBudget.responseTokens)
            )
            return YourListeningSummaryComposer.compose(
                lead: fallback,
                observation: response.content.observation,
                suggestion: response.content.suggestion,
                fallback: fallback,
                languageName: context.languageName
            )
        } catch let error as LanguageModelError {
            if case .contextSizeExceeded(_) = error {
                return fallback
            }
            return fallback
        } catch {
            return fallback
        }
        #else
        return fallback
        #endif
    }
}
