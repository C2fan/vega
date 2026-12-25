import SwiftUI

enum Theme {
    static let night = Color(red: 0.075, green: 0.055, blue: 0.098)
    static let plum = Color(red: 0.137, green: 0.102, blue: 0.173)
    static let sand = Color(red: 0.961, green: 0.918, blue: 0.867)
    static let dust = Color(red: 0.710, green: 0.651, blue: 0.690)
    static let ember = Color(red: 1.0, green: 0.478, blue: 0.349)
    static let moss = Color(red: 0.663, green: 0.812, blue: 0.549)
}

extension View {
    /// Einheitlicher Hintergrund für Listen und Formulare.
    func nightList() -> some View {
        scrollContentBackground(.hidden).background(Theme.night).foregroundStyle(Theme.sand)
    }
}
