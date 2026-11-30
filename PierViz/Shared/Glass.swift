import Charts
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension View {
    /// Frosted-glass card: translucent fill, hairline highlight edge and soft shadow.
    func glass(radius: CGFloat = 14, tint: Color = Color.white.opacity(0.12)) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(tint)
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.38), Color.white.opacity(0.12)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 0.6)
                )
                .shadow(color: .black.opacity(0.16), radius: 10, y: 5)
        )
    }
}
