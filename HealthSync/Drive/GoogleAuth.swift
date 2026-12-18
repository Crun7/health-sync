import CryptoKit
@preconcurrency import GoogleSignIn
import UIKit

@MainActor
final class GoogleAuth {
    static let scope = "https://www.googleapis.com/auth/drive.file"
    private let sdk = GIDSignIn.sharedInstance
    private var ownerHash: String {
        Bundle.main.object(forInfoDictionaryKey: "HealthSyncOwnerHash") as? String ?? ""
    }

    var ready: Bool { sdk.currentUser.map(allowed) == true }
    var email: String? { ready ? sdk.currentUser?.profile?.email : nil }
    var configured: Bool {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String else { return false }
        return id.hasSuffix(".apps.googleusercontent.com") && ownerHash.count == 64
    }

    static func matches(_ email: String, hash: String) -> Bool {
        SHA256.hash(data: Data(email.lowercased().utf8)).map { String(format: "%02x", $0) }.joined() == hash
    }

    private func allowed(_ user: GIDGoogleUser) -> Bool {
        guard let email = user.profile?.email, Self.matches(email, hash: ownerHash) else { return false }
        return user.grantedScopes?.contains(Self.scope) == true
    }

    func signIn() async throws {
        guard configured else { throw DriveError.other(String(localized: "OAuth configuration missing")) }
        guard
            let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }),
            let presenter = scene.keyWindow?.rootViewController
        else { throw DriveError.other(String(localized: "Sign in while the app is open")) }
        do {
            let result = try await sdk.signIn(withPresenting: presenter, hint: nil, additionalScopes: [Self.scope])
            guard allowed(result.user) else {
                sdk.signOut()
                throw DriveError.authExpired
            }
        } catch let error as NSError where error.domain == kGIDSignInErrorDomain && error.code == -5 {
            throw CancellationError()
        }
    }

    func restore() async throws {
        guard configured else { throw DriveError.authExpired }
        if ready { return }
        guard sdk.hasPreviousSignIn() else { throw DriveError.authExpired }
        do {
            let user = try await sdk.restorePreviousSignIn()
            guard allowed(user) else { throw DriveError.authExpired }
        } catch { throw classified(error) }
    }

    func accessToken() async throws -> String {
        guard let user = sdk.currentUser, allowed(user) else { throw DriveError.authExpired }
        do {
            let refreshed = try await user.refreshTokensIfNeeded()
            guard allowed(refreshed), refreshed.userID == sdk.currentUser?.userID else {
                throw DriveError.authExpired
            }
            return refreshed.accessToken.tokenString
        } catch { throw classified(error) }
    }

    func signOut() { sdk.signOut() }
    func handle(_ url: URL) -> Bool { sdk.handle(url) }

    private func classified(_ error: Error) -> DriveError {
        if let error = error as? DriveError { return error }
        var underlying: NSError? = error as NSError
        for _ in 0..<5 {
            guard let current = underlying else { break }
            if current.domain == NSURLErrorDomain { return .transient }
            if current.domain == kGIDSignInErrorDomain && current.code == -2 { return .transient }
            underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return .authExpired
    }
}
