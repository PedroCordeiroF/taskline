import CoreLocation
import MapKit
import SwiftUI
import TasklineCore

/// Mapa em miniatura com cache em memória. Sem rede ou sem endereço, mostra só o ícone.
/// O texto do local é enviado ao serviço de mapas da Apple para achar o ponto.
@MainActor
enum MapCache {
    static let images = NSCache<NSString, UIImage>()

    static func image(for place: String, dark: Bool) async -> UIImage? {
        let cacheKey = "\(dark ? "d" : "l")|\(place)" as NSString
        if let cached = images.object(forKey: cacheKey) { return cached }
        guard let found = try? await CLGeocoder().geocodeAddressString(place),
              let location = found.first?.location else { return nil }
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: location.coordinate, latitudinalMeters: 600, longitudinalMeters: 600)
        options.size = CGSize(width: 340, height: 96)
        options.traitCollection = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        guard let shot = try? await MKMapSnapshotter(options: options).start() else { return nil }
        let renderer = UIGraphicsImageRenderer(size: options.size)
        let result = renderer.image { _ in
            shot.image.draw(at: .zero)
            let point = shot.point(for: location.coordinate)
            let pin = UIImage(systemName: "mappin.circle.fill")?.withTintColor(.systemRed, renderingMode: .alwaysOriginal)
            pin?.draw(in: CGRect(x: point.x - 11, y: point.y - 11, width: 22, height: 22))
        }
        images.setObject(result, forKey: cacheKey)
        return result
    }
}

struct PlaceView: View {
    let place: String
    @Environment(\.colorScheme) private var scheme
    @State private var image: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let image {
                Button { Links.maps(place) } label: {
                    Color.clear
                        .frame(height: 96)
                        .overlay(Image(uiImage: image).resizable().scaledToFill())
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Abrir \(place) no Mapas")
            }
            HStack(spacing: 6) {
                Image(systemName: "mappin.and.ellipse")
                Text(place).font(.footnote).lineLimit(1)
                Spacer(minLength: 4)
                Button("Mapas") { Links.maps(place) }.buttonStyle(PillStyle(onPastel: true))
            }
        }
        .task(id: "\(scheme == .dark)|\(place)") {
            image = await MapCache.image(for: place, dark: scheme == .dark)
        }
    }
}
