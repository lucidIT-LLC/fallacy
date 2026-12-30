import Foundation

public enum FallacyError: Error, LocalizedError, Sendable, Equatable {
    case notConfigured(String)
    case sandboxDenied(String)
    case unreadable(String)
    case invalidInput(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured(let msg): msg
        case .sandboxDenied(let msg): msg
        case .unreadable(let msg): msg
        case .invalidInput(let msg): msg
        }
    }
}
