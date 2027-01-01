import SwiftUI

extension Color {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.345, green: 0.769, blue: 0.580, alpha: 1)
            : UIColor(red: 0.078, green: 0.408, blue: 0.290, alpha: 1)
    })
}
