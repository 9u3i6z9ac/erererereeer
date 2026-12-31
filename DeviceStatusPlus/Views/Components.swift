import SwiftUI

struct Sparkline: View {
    var values: [Double]
    var color: Color
    var maxValue: Double? = nil

    var body: some View {
        GeometryReader { geometry in
            Path { path in
                guard values.count > 1 else { return }
                let maxV = maxValue ?? max(values.max() ?? 1, 1)
                let stepX = geometry.size.width / CGFloat(values.count - 1)
                for (index, value) in values.enumerated() {
                    let x = CGFloat(index) * stepX
                    let ratio = min(1, max(0, value / maxV))
                    let y = geometry.size.height * (1 - CGFloat(ratio))
                    if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
        .animation(.easeInOut(duration: 0.5), value: values)
    }
}

struct MetricCard<Content: View>: View {
    var title: String
    var subtitle: String
    var icon: String
    var iconColor: Color
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(iconColor.opacity(0.85), in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            content
        }
        .padding(16)
        .glassCard(cornerRadius: 20)
    }
}

struct ProgressBar: View {
    var percent: Double
    var color: Color = .green

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(color)
                    .frame(width: geometry.size.width * CGFloat(min(100, max(0, percent)) / 100))
                    .animation(.easeInOut(duration: 0.5), value: percent)
            }
        }
        .frame(height: 8)
    }
}

struct ListRow: View {
    var title: String
    var icon: String
    var color: Color
    var value: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(color, in: RoundedRectangle(cornerRadius: 8))
            Text(title)
            Spacer()
            if let value {
                Text(value).foregroundStyle(.secondary).font(.subheadline)
            }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

struct DetailPage: View {
    var title: String
    var lines: [String]

    var body: some View {
        List {
            ForEach(lines, id: \.self) { line in
                Text(line).font(.body)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
