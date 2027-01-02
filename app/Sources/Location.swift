// The place for the weather: found by macOS Location Services, or the city chosen in the window (City.swift).
// Coordinates are rounded to 0.1° (~11 km) and written only locally: ~/Library/Application Support/touch-bar-ai-sidekick/location.json.

import AppKit
import CoreLocation

enum Place {
    static let city = "city", found = "corelocation"

    static func read() -> [String: Any]? {
        (try? Data(contentsOf: Paths.location)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    // True when it is another place.
    @discardableResult static func save(lat: Double, lon: Double, source: String, at: Date = Date()) -> Bool {
        let round1 = { (x: Double) in (x * 10).rounded() / 10 }
        let prev = read()
        let o: [String: Any] = ["lat": round1(lat), "lon": round1(lon), "at": ISO8601DateFormatter().string(from: at), "source": source]
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        do {
            try JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted]).write(to: Paths.location, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Paths.location.path)
        } catch { log("location not saved: \(error.localizedDescription)") }
        return prev?["lat"] as? Double != round1(lat) || prev?["lon"] as? Double != round1(lon)
    }
}

final class LocationTracker: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var timer: Timer?
    var onDenied: () -> Void = {}
    var denied: Bool { [.denied, .restricted].contains(manager.authorizationStatus) }

    func start() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        log("location: status \(manager.authorizationStatus.rawValue)")
        if manager.authorizationStatus == .notDetermined { manager.requestAlwaysAuthorization() }
        // One reading at a time (the first when macOS reports the permission), not a constant watch: the weather does not need more.
        timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 60
    }

    func refresh() { if manager.authorizationStatus == .authorizedAlways { manager.requestLocation() } }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let l = locs.last else { return }
        if Place.save(lat: l.coordinate.latitude, lon: l.coordinate.longitude, source: Place.found, at: l.timestamp) {
            log("location changed, refreshing weather")
            refreshQuota()
        }
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        log("location error: \(error.localizedDescription)")
        // No network yet, as right after waking up.
        if (error as? CLError)?.code == .locationUnknown { DispatchQueue.main.asyncAfter(deadline: .now() + 300) { [weak self] in self?.refresh() } }
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        log("location: authorization \(m.authorizationStatus.rawValue)")
        guard denied else { refresh(); return }
        // A place found while it was allowed is not used after the permission is taken away.
        if let p = Place.read(), p["source"] as? String != Place.city {
            try? FileManager.default.removeItem(at: Paths.location)
            refreshQuota()
        }
        onDenied()
    }
}
