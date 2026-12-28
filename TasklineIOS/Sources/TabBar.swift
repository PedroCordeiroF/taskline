import SwiftUI
import TasklineCore

/// As quatro abas e o "+". Fundo e borda são da peça de baixo (`BottomChrome`).
struct TabBar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 4) {
            item(.today, "Hoje", "sun.max")
            item(.week, "Semana", "calendar")
            plus
            item(.list, "Lista", "checklist", badge: model.snapshot.pendingProposals.count)
            item(.metrics, "Métricas", "chart.bar")
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 2)
        .sensoryFeedback(.selection, trigger: model.tab)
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
            .frame(maxWidth: .infinity, minHeight: 48)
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
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Captura rápida")
    }
}
