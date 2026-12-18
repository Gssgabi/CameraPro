import SwiftUI
import UIKit

public enum CPUIAppearanceTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case obsidianCinema = "Obsidiana Cinema"
    case frostedAmber = "Âmbar Analógico"
    case cobaltStudio = "Estúdio Cobalto"
    case pureDark = "Preto OLED"

    public var id: String { rawValue }

    public var accentColor: Color {
        switch self {
        case .obsidianCinema: return Color(red: 0.94, green: 0.25, blue: 0.34)
        case .frostedAmber: return Color(red: 0.96, green: 0.68, blue: 0.22)
        case .cobaltStudio: return Color(red: 0.24, green: 0.64, blue: 0.98)
        case .pureDark: return Color.white
        }
    }

    public var canvasBackground: Color {
        switch self {
        case .obsidianCinema: return Color(red: 0.05, green: 0.055, blue: 0.07)
        case .frostedAmber: return Color(red: 0.06, green: 0.055, blue: 0.05)
        case .cobaltStudio: return Color(red: 0.04, green: 0.06, blue: 0.09)
        case .pureDark: return .black
        }
    }
}

public enum CPCameraInterfaceMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case minimalist = "Minimalista"
    case simple = "Simples"
    case professional = "Profissional"

    public var id: String { rawValue }
}

public enum CPAdaptiveGlassShape: Sendable {
    case roundedRectangle(cornerRadius: CGFloat)
    case circle
    case capsule
}

public enum CPHaptics {
    @MainActor
    public static func tick() {
        let g = UISelectionFeedbackGenerator()
        g.selectionChanged()
    }

    @MainActor
    public static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        let g = UIImpactFeedbackGenerator(style: style)
        g.impactOccurred()
    }

    @MainActor
    public static func success() {
        let g = UINotificationFeedbackGenerator()
        g.notificationOccurred(.success)
    }
}

public extension View {
    /// Vidro Líquido Adaptativo inspirado no `VideoEditorKit` (didisouzacosta):
    /// Utiliza Liquid Glass nativo no iOS 26+ quando compilado com SDK compatível,
    /// e aplica vidro fosco translúcido de alta sofisticação (`.ultraThinMaterial` + borda especular) no iOS 17–18.
    func cpAdaptiveGlass(
        _ shape: CPAdaptiveGlassShape = .roundedRectangle(cornerRadius: 16),
        prominent: Bool = false,
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        modifier(CPAdaptiveGlassModifier(shape: shape, prominent: prominent, tint: tint, interactive: interactive))
    }
}

private struct CPAdaptiveGlassModifier: ViewModifier {
    let shape: CPAdaptiveGlassShape
    let prominent: Bool
    let tint: Color?
    let interactive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2) && canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            nativeLiquidGlass(content)
        } else {
            frostedFallback(content)
        }
        #else
        frostedFallback(content)
        #endif
    }

    #if compiler(>=6.2) && canImport(FoundationModels)
    @available(iOS 26.0, *)
    @ViewBuilder
    private func nativeLiquidGlass(_ content: Content) -> some View {
        let glass: Glass = {
            let opacity = prominent ? 0.28 : 0.16
            if let tint {
                let g = Glass.regular.tint(tint.opacity(opacity))
                return interactive ? g.interactive() : g
            }
            return interactive ? .regular.interactive() : .regular
        }()
        switch shape {
        case .roundedRectangle(let r):
            content.glassEffect(glass, in: .rect(cornerRadius: r))
        case .circle:
            content.glassEffect(glass, in: .circle)
        case .capsule:
            content.glassEffect(glass, in: .capsule)
        }
    }
    #endif

    @ViewBuilder
    private func frostedFallback(_ content: Content) -> some View {
        let borderGrad = LinearGradient(
            colors: [
                Color.white.opacity(prominent ? 0.34 : 0.22),
                Color.white.opacity(0.05),
                (tint ?? .white).opacity(0.16)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        switch shape {
        case .roundedRectangle(let r):
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: r, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .strokeBorder(borderGrad, lineWidth: 0.75)
                )
        case .circle:
            content
                .background(.ultraThinMaterial, in: Circle())
                .overlay(
                    Circle().strokeBorder(borderGrad, lineWidth: 0.75)
                )
        case .capsule:
            content
                .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                .overlay(
                    Capsule(style: .continuous).strokeBorder(borderGrad, lineWidth: 0.75)
                )
        }
    }
}

public struct CPScopeHistogramShape: View {
    public let binsR: [Float]
    public let binsG: [Float]
    public let binsB: [Float]
    public let binsLuma: [Float]

    public init(binsR: [Float], binsG: [Float], binsB: [Float], binsLuma: [Float]) {
        self.binsR = binsR
        self.binsG = binsG
        self.binsB = binsB
        self.binsLuma = binsLuma
    }

    public var body: some View {
        Canvas { ctx, size in
            func strokeChannel(_ bins: [Float], color: Color) {
                guard bins.count > 1 else { return }
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for (i, val) in bins.enumerated() {
                    let x = CGFloat(i) / CGFloat(bins.count - 1) * size.width
                    let y = size.height * (1.0 - CGFloat(min(max(val, 0), 1)))
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                ctx.fill(path, with: .color(color.opacity(0.28)))
                ctx.stroke(path, with: .color(color.opacity(0.85)), lineWidth: 1.0)
            }
            strokeChannel(binsR, color: .red)
            strokeChannel(binsG, color: .green)
            strokeChannel(binsB, color: .blue)
            strokeChannel(binsLuma, color: .white)
        }
    }
}
