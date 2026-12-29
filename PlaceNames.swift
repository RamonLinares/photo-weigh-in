import MapKit

// Use only the rounded grid point for Maps requests and cache keys.
struct MapGridPoint: Hashable {
    let north: Int
    let east: Int

    init(_ location: CaptureLocation) {
        north = Int((location.coordinate.latitude * 100).rounded())
        east = Int((location.coordinate.longitude * 100).rounded())
    }

    var point: CLLocation {
        CLLocation(latitude: Double(north) / 100, longitude: Double(east) / 100)
    }
}

@MainActor
final class PlaceNames {
    static let shared = PlaceNames()
    private(set) var resolvedPlaces = [MapGridPoint: SearchPlace]()
    private var cache = [MapGridPoint: String]()
    private var pending = [MapGridPoint: Task<String?, Never>]()

    static func label(city: String?, country: String?) -> String? {
        var parts = [String]()
        for value in [city, country].compactMap({ $0 }) {
            let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty, !parts.contains(name) { parts.append(name) }
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    func name(for key: MapGridPoint) async -> String? {
        if let name = cache[key] { return name }
        do { try await Task.sleep(for: .milliseconds(450)) } catch { return nil }
        guard !Task.isCancelled else { return nil }
        if let name = cache[key] { return name }
        if let request = pending[key] { return await request.value }
        let request = Task<String?, Never> {
            guard let lookup = MKReverseGeocodingRequest(location: key.point) else { return nil }
            lookup.preferredLocale = .current
            guard let result = try? await lookup.mapItems.first?.addressRepresentations else { return nil }
            let label = Self.label(city: result.cityName, country: result.regionName)
            if label != nil {
                resolvedPlaces[key] = SearchPlace(city: result.cityName ?? "", alias: "",
                                                  country: result.regionName ?? "", code: "")
            }
            return label
        }
        pending[key] = request
        let result = await request.value
        pending[key] = nil
        if let result { cache[key] = result }
        return result
    }
}

// Local nearest-town index. The search never needs a network request.
struct CityIndex {
    struct Town {
        let latitude: Double
        let longitude: Double
        let place: SearchPlace
    }
    private var cells = [Int: [Town]]()
    private static func cell(_ y: Int, _ x: Int) -> Int { y * 360 + (x + 540) % 360 }

    init(url: URL) throws {
        let data = try String(contentsOf: url, encoding: .utf8)
        var countries = [String: String]()
        for line in data.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count == 5, let y = Double(f[0]), let x = Double(f[1]) else { continue }
            let code = String(f[2])
            if countries[code] == nil {
                countries[code] = Locale.current.localizedString(forRegionCode: code) ?? code
            }
            let place = SearchPlace(city: String(f[3]), alias: String(f[4]), country: countries[code]!, code: code)
            cells[Self.cell(Int(floor(y)), Int(floor(x))), default: []].append(Town(latitude: y, longitude: x, place: place))
        }
    }

    func nearest(_ location: CaptureLocation) -> SearchPlace? {
        let y = location.coordinate.latitude, x = location.coordinate.longitude
        let scale = max(0.001, cos(y * .pi / 180))
        let radius = 50.0 / 111.2
        var distance = radius * radius
        var best: SearchPlace?
        for lat in Int(floor(y-radius))...Int(floor(y+radius)) {
            for lon in Int(floor(x-radius/scale))...Int(floor(x+radius/scale)) {
                guard let towns = cells[Self.cell(lat, lon)] else { continue }
                for town in towns {
                    let delta = abs(town.longitude - x)
                    let dx = min(delta, 360 - delta) * scale
                    let dy = town.latitude - y
                    let d = dx*dx + dy*dy
                    if d < distance { distance = d; best = town.place }
                }
            }
        }
        return best
    }

    static func index(_ items: [Item]) -> [Item] {
        guard items.contains(where: { $0.location != nil }),
              let url = Bundle.main.url(forResource: "Cities", withExtension: "tsv"),
              let index = try? CityIndex(url: url) else { return items }
        var result = items
        for i in result.indices {
            if let location = result[i].location { result[i].place = index.nearest(location) }
        }
        return result
    }
}
