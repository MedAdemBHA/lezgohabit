import Foundation
import CoreLocation

// MARK: - A place we show prayer times for

struct SavedLocation: Codable, Equatable, Identifiable {
    var name: String
    var latitude: Double
    var longitude: Double
    var timeZoneID: String
    var countryCode: String?

    var id: String { "\(latitude),\(longitude)" }
    var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }

    /// 18 = Tunisia (Ministry of Religious Affairs). Elsewhere we leave it out
    /// and Aladhan picks the calculation method closest to the coordinates.
    var method: Int? { countryCode == "TN" ? 18 : nil }
    var methodLabel: String { method == 18 ? "Tunisian Ministry method" : "nearest local calculation method" }

    static let monastir = SavedLocation(name: "Monastir, Tunisia", latitude: 35.7643, longitude: 10.8113,
                                        timeZoneID: "Africa/Tunis", countryCode: "TN")

    init(name: String, latitude: Double, longitude: Double, timeZoneID: String, countryCode: String?) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.timeZoneID = timeZoneID
        self.countryCode = countryCode
    }

    init?(placemark p: CLPlacemark, coordinate fallback: CLLocationCoordinate2D? = nil) {
        guard let c = p.location?.coordinate ?? fallback else { return nil }
        let place = p.locality ?? p.subAdministrativeArea ?? p.administrativeArea ?? p.name
        let label = [place, p.country].compactMap { $0 }.joined(separator: ", ")
        self.init(name: label.isEmpty ? String(format: "%.3f, %.3f", c.latitude, c.longitude) : label,
                  latitude: c.latitude, longitude: c.longitude,
                  timeZoneID: p.timeZone?.identifier ?? TimeZone.current.identifier,
                  countryCode: p.isoCountryCode)
    }

    // Saved in UserDefaults so the last place is used right away at launch
    private static let key = "savedLocation"

    static func load() -> SavedLocation {
        guard let data = UserDefaults.standard.data(forKey: key),
              let loc = try? JSONDecoder().decode(SavedLocation.self, from: data) else { return .monastir }
        return loc
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

enum LocationMode: String { case automatic, manual }

// MARK: - One-shot location requests through CoreLocation

final class LocationService: NSObject, CLLocationManagerDelegate {
    var onUpdate: ((CLLocation) -> Void)?
    /// `denied` is true when location access is off for the app or the whole Mac
    var onError: ((_ denied: Bool) -> Void)?

    private let manager = CLLocationManager()
    private var wantsLocation = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer   // city level is plenty
    }

    func request() {
        wantsLocation = true
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()   // continues in didChangeAuthorization
        case .restricted, .denied:
            wantsLocation = false
            onError?(true)
        default:
            manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard wantsLocation else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            break
        case .restricted, .denied:
            wantsLocation = false
            onError?(true)
        default:
            manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        wantsLocation = false
        onUpdate?(location)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        wantsLocation = false
        onError?((error as? CLError)?.code == .denied)
    }
}
