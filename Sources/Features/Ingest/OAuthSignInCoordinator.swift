import AuthenticationServices
import Foundation
import TonearmCore
import UIKit

@MainActor
final class OAuthSignInCoordinator: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    private var webSession: ASWebAuthenticationSession?
    private let tokenClient = OAuthTokenClient()

    func signIn(config: OAuthProviderConfig) async throws -> OAuthToken {
        let authSession = try OAuthAuthorizationSession(config: config)
        let callbackURL = try await callbackURL(for: authSession)
        return try await tokenClient.exchange(session: authSession, callbackURL: callbackURL)
    }

    /// Prototype Google Picker flow: the same OAuth callback also carries the
    /// file IDs the user selected. The token is exchanged normally; the IDs are
    /// returned alongside it so the caller can persist the selection.
    func signInWithPicker(config: OAuthProviderConfig) async throws -> (OAuthToken, [String]) {
        let authSession = try OAuthAuthorizationSession(config: config)
        let callbackURL = try await callbackURL(for: authSession)
        let pickedFileIDs = try authSession.pickedFileIDs(from: callbackURL)
        let token = try await tokenClient.exchange(session: authSession, callbackURL: callbackURL)
        return (token, pickedFileIDs)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let key = scenes.flatMap(\.windows).first(where: \.isKeyWindow) { return key }
        // Sign-in only starts from a sheet on screen, so there is always a connected window scene.
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            preconditionFailure("OAuth sign-in started with no connected window scene")
        }
        return ASPresentationAnchor(windowScene: scene)
    }

    private func callbackURL(for authSession: OAuthAuthorizationSession) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: authSession.authorizationURL,
                callbackURLScheme: authSession.config.redirectURI.scheme
            ) { [weak self] url, error in
                defer { self?.webSession = nil }
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let url else {
                    continuation.resume(throwing: OAuthError.invalidRedirect)
                    return
                }
                continuation.resume(returning: url)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            webSession = session
            if !session.start() {
                webSession = nil
                continuation.resume(throwing: OAuthError.invalidRedirect)
            }
        }
    }
}
