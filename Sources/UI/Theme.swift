import SwiftUI

enum SwimTheme {
    static let lime = Color(red: 234/255, green: 1, blue: 0)
    static let cyan = Color(red: 100/255, green: 210/255, blue: 1)
    static let orange = Color(red: 1, green: 159/255, blue: 10/255)
    static let pink = Color(red: 1, green: 55/255, blue: 95/255)
    static let purple = Color(red: 191/255, green: 90/255, blue: 242/255)
    static func accent(_ name: String) -> Color {
        switch name { case "cyan": return cyan; case "orange": return orange; case "green": return .green; default: return lime }
    }
    static func background(_ name: String) -> Color {
        switch name { case "black": return .black; case "navy": return Color(red: 10/255, green: 20/255, blue: 32/255); default: return Color(red: 20/255, green: 17/255, blue: 54/255) }
    }
}

struct MetricNumber: View {
    var value: String
    var color: Color = .white
    var size: CGFloat = 34
    var body: some View {
        Text(value).font(.system(size: size, weight: .semibold, design: .rounded))
            .fontWidth(.condensed).monospacedDigit().foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.6)
    }
}

struct Eyebrow: View {
    var title: String
    var color: Color = .white.opacity(0.55)
    var body: some View { Text(title.uppercased()).font(.system(size: 9, weight: .medium)).tracking(0.8).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7) }
}

struct ValueRow: View {
    var title: String
    var value: String
    var color: Color = .white
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary).font(.system(size: 12))
            Spacer(minLength: 5)
            Text(value).font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(color).multilineTextAlignment(.trailing)
        }.padding(.vertical, 3)
    }
}

struct CapsuleAction: View {
    var title: String
    var systemImage: String
    var color: Color = SwimTheme.lime
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage).font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 4)
        }.buttonStyle(.borderedProminent).tint(color).foregroundStyle(.black)
    }
}
