import Foundation

/// Why the phone isn't at the chosen spot, in words for the person, with the one thing to press.
enum Problem: Error, Equatable {
    case pairing, clashOff, mobileData, noAnswer, offline, image(String), broke(String)

    enum Fix {
        case setup, clashMi, retry

        var label: String {
            switch self {
            case .setup: "Show me how"
            case .clashMi: "Turn on Clash Mi"
            case .retry: "Try now"
            }
        }
    }

    var title: String {
        switch self {
        case .pairing: "Pair with your PC again"
        case .clashOff: "Clash Mi is off"
        case .mobileData: "Turn on Airplane Mode"
        case .noAnswer: "Your iPhone isn't answering"
        case .offline: "Connect to the internet"
        case .image: "Apple's files didn't load"
        case .broke: "The connection dropped"
        }
    }

    var detail: String {
        switch self {
        case .pairing: "Your iPhone no longer accepts the app."
        case .clashOff: "Your location changes by itself once it's on."
        case .mobileData: "iOS won't connect on mobile data alone. Turn it off again once your location has changed."
        case .noAnswer: "Still trying. If this lasts, restart your iPhone."
        case .offline: "Apple's files still need to download, about 20 MB."
        case .image(let detail): "This step needs the internet. Still trying. (\(detail))"
        case .broke(let detail): "Still trying. (\(detail))"
        }
    }

    var fix: Fix {
        switch self {
        case .pairing: .setup
        case .clashOff: .clashMi
        default: .retry
        }
    }
}
