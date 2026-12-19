import SwiftUI

/// Base map picker and overlays, in a glass panel under the search pill.
struct LayersPanel: View {
    @Environment(FeedStore.self) private var store
    @Binding var isPresented: Bool

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("MAP").font(.system(size: 11, weight: .semibold)).tracking(0.6).foregroundStyle(Theme.faint)
                Spacer()
                Button { isPresented = false } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.muted).frame(width: 32, height: 32) }
                    .accessibilityLabel("Close map layers")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Basemap.allCases) { b in
                    Button { store.basemap = b } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            RoundedRectangle(cornerRadius: 9)
                                .fill(LinearGradient(colors: [Color(hex: b.swatch.0), Color(hex: b.swatch.1)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(height: 40)
                            Text(b.name).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            if b.isAviation { Text("Aviation · US").font(.system(size: 9)).foregroundStyle(Theme.faint) }
                        }
                        .padding(6)
                        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 13))
                        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(store.basemap == b ? Theme.cyanHi.opacity(0.8) : .white.opacity(0.1)))
                        .shadow(color: store.basemap == b ? Theme.cyan.opacity(0.4) : .clear, radius: 8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(store.basemap == b ? .isSelected : [])
                }
            }
            Text("OVERLAYS").font(.system(size: 11, weight: .semibold)).tracking(0.6).foregroundStyle(Theme.faint).padding(.top, 4)
            Toggle("Weather radar", isOn: $store.weather).font(.system(size: 14, weight: .medium))
            Toggle("Trails for all aircraft", isOn: $store.allTrails).font(.system(size: 14, weight: .medium))
            Text("Aviation charts cover the United States only and are not for navigation.")
                .font(.system(size: 11)).foregroundStyle(Theme.faint)
        }
        .tint(Theme.cyan)
        .padding(12)
        .frame(width: 300)
        .glass(radius: 20)
    }
}
