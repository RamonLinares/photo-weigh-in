import CoreLocation

@main
struct PlaceTests {
    @MainActor static func main() throws {
        let index = try CityIndex(url: URL(fileURLWithPath: "Cities.tsv"))
        let sample = CaptureLocation(CLLocation(latitude: 41.38879, longitude: 2.15899))!
        var item = Item(id: "photo", name: "IMG.JPG", kind: "Photo", date: nil, dimensions: "", favorite: false, bytes: nil)
        precondition(!LibrarySearch("Paris").matches(item))
        precondition(LibrarySearch("IMG").matches(item))
        item.place = index.nearest(sample)
        precondition(LibrarySearch("IMG barcelona, ES").matches(item))
        precondition(!LibrarySearch("Barcelona France").matches(item))
        precondition(LibrarySearch(" Spain ").matches(item))
        precondition(!LibrarySearch("Japan").matches(item))
        precondition(index.nearest(CaptureLocation(CLLocation(latitude: 0, longitude: 0))!) == nil)
        item.place = SearchPlace(city: "Tokyo", alias: "", country: "Japan", code: "JP")
        precondition(LibrarySearch("japan").matches(item))
        precondition(LibrarySearch("").matches(item))
        item.place = SearchPlace(city: "São Paulo", alias: "Sao Paulo", country: "Brazil", code: "BR")
        precondition(LibrarySearch("sao paulo brazil").matches(item))
        print("Unified search passed")
        let a = MapGridPoint(CaptureLocation(CLLocation(latitude: 12.34567, longitude: -67.89999))!)
        let b = MapGridPoint(CaptureLocation(CLLocation(latitude: 12.35123, longitude: -67.90123))!)
        precondition(a == b)
        precondition(a.point.coordinate.latitude == 12.35 && a.point.coordinate.longitude == -67.90)
        precondition(PlaceNames.label(city: " Barcelona ", country: "Spain") == "Barcelona, Spain")
        precondition(PlaceNames.label(city: nil, country: "Spain") == "Spain")
        precondition(PlaceNames.label(city: "Singapore", country: "Singapore") == "Singapore")
        precondition(PlaceNames.label(city: "", country: nil) == nil)
        print("Coordinate rounding, grouping and place labels passed")
    }
}
