import SwiftUI

enum Theme {
    static let bgTop = Color(red: 0.03, green: 0.05, blue: 0.14)
    static let bgBottom = Color(red: 0.02, green: 0.10, blue: 0.16)
    static let accent = Color(red: 0.25, green: 0.85, blue: 0.95)
}

struct AppBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.bgTop, Theme.bgBottom], startPoint: .top, endPoint: .bottom)
            Circle().fill(Color.cyan.opacity(0.35)).frame(width: 320, height: 320)
                .blur(radius: 90).offset(x: 130, y: -260)
            Circle().fill(Color.purple.opacity(0.30)).frame(width: 300, height: 300)
                .blur(radius: 100).offset(x: -140, y: 80)
            Circle().fill(Color.blue.opacity(0.30)).frame(width: 280, height: 280)
                .blur(radius: 90).offset(x: 100, y: 330)
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// Liquid Glass on iOS 26+, frosted material fallback on older systems.
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat = 24, tint: Color? = nil) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            if let tint = tint {
                self.glassEffect(Glass.regular.tint(tint.opacity(0.22)), in: shape)
            } else {
                self.glassEffect(Glass.regular, in: shape)
            }
        } else {
            self.legacyGlass(cornerRadius: cornerRadius, tint: tint)
        }
        #else
        self.legacyGlass(cornerRadius: cornerRadius, tint: tint)
        #endif
    }

    func legacyGlass(cornerRadius: CGFloat, tint: Color?) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(shape.fill(.ultraThinMaterial))
            .background(shape.fill((tint ?? .white).opacity(0.08)))
            .overlay(
                shape.stroke(
                    LinearGradient(colors: [Color.white.opacity(0.40), Color.white.opacity(0.05)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1)
            )
    }
}

struct GlowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                Capsule().fill(LinearGradient(colors: [Color.cyan, Color.blue],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 1))
            .shadow(color: Color.cyan.opacity(0.45), radius: 14, y: 6)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
    }
}

struct ScreenHeader: View {
    let title: String
    let subtitle: String
    let icon: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title)).font(.system(size: 32, weight: .bold, design: .rounded))
                if !subtitle.isEmpty {
                    Text(LocalizedStringKey(subtitle)).font(.subheadline).foregroundColor(.secondary)
                }
            }
            Spacer()
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(Theme.accent)
                .frame(width: 52, height: 52)
                .glassCard(cornerRadius: 26)
        }
        .padding(.top, 8)
    }
}

struct SectionTitle: View {
    let text: String
    let icon: String
    var count: Int? = nil
    var body: some View {
        HStack(spacing: 4) {
            Label(LocalizedStringKey(text), systemImage: icon)
            if let count = count {
                Text("(\(count))")
            }
        }
        .font(.footnote.weight(.semibold))
        .foregroundColor(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }
}

struct InfoRow: View {
    let icon: String
    let title: String
    let value: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Theme.accent)
                .frame(width: 24)
            Text(LocalizedStringKey(title)).foregroundColor(.secondary)
            Spacer()
            Text(LocalizedStringKey(value)).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.vertical, 6)
    }
}

struct MetricTile: View {
    let icon: String
    let title: String
    let value: String
    let unit: String
    var color: Color = Theme.accent

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title3).foregroundStyle(color)
            Text(value)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.6).lineLimit(1)
            Text(unit).font(.caption).foregroundColor(.secondary)
            Text(LocalizedStringKey(title)).font(.footnote.weight(.medium)).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .glassCard(cornerRadius: 24)
    }
}

struct RingGauge: View {
    let progress: Double
    let color: Color
    let top: String
    let bottom: String

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: 16)
            Circle()
                .trim(from: 0, to: CGFloat(progress))
                .stroke(color, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(0.6), radius: 10)
            VStack(spacing: 2) {
                Text(top).font(.system(size: 40, weight: .bold, design: .rounded)).foregroundColor(color)
                Text(LocalizedStringKey(bottom)).font(.caption).foregroundColor(.secondary)
            }
        }
        .frame(width: 170, height: 170)
        .animation(.easeOut(duration: 0.8), value: progress)
    }
}
