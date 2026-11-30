import ServiceManagement
import SwiftUI

/// Segmented-style switcher that shows an icon and a title in each segment
/// (the system segmented Picker drops images when a segment also has text).
struct TabSwitcher: View {
    @Binding var selection: Tab
    var glassy = false
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Tab.allCases) { t in
                Button {
                    withAnimation(.snappy(duration: 0.2)) { selection = t }
                } label: {
                    HStack(spacing: 6) {
                        t.icon
                        Text(t.rawValue)
                    }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(selection == t ? Color.primary : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background {
                        if selection == t {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(glassy ? Color.white.opacity(0.28) : Color.primary.opacity(0.12))
                                .matchedGeometryEffect(id: "sel", in: ns)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background {
            if glassy {
                Color.clear.glass(radius: 9)
            } else {
                RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05))
            }
        }
        .frame(width: 380)
    }
}
