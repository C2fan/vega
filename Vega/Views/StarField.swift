import SwiftUI

/// Punktraster in Rautenform. Es atmet im Ruhezustand und schlägt beim Sprechen Wellen.
struct StarField: View {
    let phase: Assistant.Phase
    let level: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in draw(context, size, time) }
        }
        .accessibilityHidden(true)
    }

    private var color: Color {
        switch phase {
        case .idle: Theme.dust
        case .listening: Theme.ember
        case .thinking: Theme.sand
        case .speaking: Theme.moss
        }
    }

    /// Punktgröße zwischen 0 und 1. In kleine Schritte zerlegt, damit der Compiler schnell bleibt.
    private func strength(_ time: Double, _ distance: Double, _ diagonal: Double) -> Double {
        switch phase {
        case .idle:
            return 0.30 + 0.10 * sin(time * 1.2 - distance * 3)
        case .listening:
            let ring: Double = 0.5 + 0.5 * sin(time * 7 - distance * 7)
            let push: Double = 0.15 + level * 0.75
            return 0.28 + push * ring
        case .thinking:
            let sweep: Double = 0.5 + 0.5 * sin(time * 4 + diagonal * 0.45)
            return 0.25 + 0.55 * sweep * sweep * sweep
        case .speaking:
            let ring: Double = 0.5 + 0.5 * sin(time * 6 - distance * 9)
            let swell: Double = 0.6 + 0.4 * sin(time * 2.3)
            return 0.28 + 0.5 * ring * swell
        }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ time: Double) {
        let radius = 9
        let step = min(size.width, size.height) / Double(radius * 2 + 2)
        for row in -radius...radius {
            for column in -radius...radius where abs(row) + abs(column) <= radius {
                let distance = Double(abs(row) + abs(column)) / Double(radius)
                let wave = strength(time, distance, Double(column - row))
                let scale: Double = 1.25 - distance * 0.55
                let diameter: Double = step * min(0.92, wave * scale)
                let x: Double = size.width / 2 + Double(column) * step - diameter / 2
                let y: Double = size.height / 2 + Double(row) * step - diameter / 2
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: diameter, height: diameter)),
                             with: .color(color.opacity(1 - distance * 0.45)))
            }
        }
    }
}
