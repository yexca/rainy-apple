import Foundation
import RainyAPI
import RainyScreens

extension SignInProblem {
    var message: LocalizedStringResource {
        switch self {
        case .address(.invalid): "That isn’t a valid server address."
        case .address(.hasPath): "Enter the address only up to the port, such as https://music.example.com."
        case .refused(let error): error.message
        case .notKept: "You signed in, but the account couldn’t be saved on this device."
        }
    }
}

private extension SignInError {
    var message: LocalizedStringResource {
        switch self {
        case .notRainy: "There is no Rainy server at this address."
        case .outdated(let version): "This server runs Rainy \(version). The app needs v0.4.4 or later."
        case .notSetUp: "This server has no account yet. Open it in a browser to set it up."
        case .wrongCredentials: "Incorrect username or password."
        case .codeRequired: "Enter the 6-digit code from your authenticator app."
        case .wrongCode: "That code is incorrect or was already used. Enter the current code."
        case .tooManyAttempts: "Too many failed attempts. Please wait a few minutes before trying again."
        case .failed(let error): error.message
        }
    }
}
