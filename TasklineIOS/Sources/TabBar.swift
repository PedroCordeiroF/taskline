import SwiftUI
import TasklineCore

/// Pílula de vidro por cima do conteúdo. No fim da rolagem, encaixa na largura toda.
struct TabBar: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var docked: Bool { model.barDocked }

    var body: some View {
        HStack(spacing: 4) {
            item(.today, "Hoje", "sun.max")
            item(.week, "Semana", "calendar")
            plus
            item(.list, "Lista", "checklist", badge: model.snapshot.pendingProposals.count)
            item(.metrics, "Métricas", "chart.bar")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background { glass }
        .padding(.horizontal, docked ? 0 : 14)
        .padding(.bottom, docked ? 0 : 4)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85), value: docked)
    }

    private var fill: AnyShapeStyle {
        reduceTransparency ? AnyShapeStyle(TLColor.dock) : AnyShapeStyle(.regularMaterial)
    }

    private var glass: some View {
        let bottom: CGFloat = docked ? 0 : 30
        let top: CGFloat = docked ? 0 : 30
        let shape = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                           bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
        return shape
            .fill(fill)
            .overlay(shape.stroke(TLColor.line))
            .ignoresSafeArea(edges: docked ? .bottom : [])
    }

    private func item(_ tab: AppTab, _ label: String, _ icon: String, badge: Int = 0) -> some View {
        let active = model.tab == tab
        return Button { model.go(tab) } label: {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text("\(badge)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 5)
                                .background(TLColor.red, in: Capsule())
                                .offset(x: 12, y: -6)
                        }
                    }
                Text(label).font(.caption2.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .foregroundStyle(active ? TLColor.text : TLColor.muted)
            .background(active ? TLColor.card2 : Color.clear, in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var plus: some View {
        Button { model.captureOpen = true } label: {
            Image(systemName: "plus")
                .font(.title2.weight(.bold))
                .foregroundStyle(TLColor.ink)
                .frame(width: 50, height: 50)
                .background(TLColor.butter, in: Circle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Captura rápida")
    }
}
