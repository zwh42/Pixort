import Foundation
import CoreLocation

@MainActor protocol PhotoPlaceResolving {
    func resolve(_ photo: PhotoItem) async throws -> PhotoPlace
    func cancel()
}

/// Only reverse geocodes coordinates already attached to authorized photos.
/// No map rendering, place search requests, or live device location permission.
@MainActor final class PhotoPlaceResolver: PhotoPlaceResolving {
    private var active: CLGeocoder?
    private var lastRequest: Date?
    enum Failure: Error { case missingCoordinates, noPlace }

    func cancel() { active?.cancelGeocode(); active = nil }

    func resolve(_ photo: PhotoItem) async throws -> PhotoPlace {
        guard PhotoPlaceIndex.coordinateKey(photo) != nil, let lat = photo.latitude, let lon = photo.longitude else {
            throw Failure.missingCoordinates
        }
        let coordinate = CLLocation(latitude: lat, longitude: lon)
        let chinese = try await lookup(coordinate, locale: "zh-Hans")
        let english = try await lookup(coordinate, locale: "en")
        let fields: [(PlaceName.Level, String?, String?)] = [
            (.country, chinese.country, english.country),
            (.region, chinese.administrativeArea, english.administrativeArea),
            (.city, chinese.locality ?? chinese.subAdministrativeArea, english.locality ?? english.subAdministrativeArea),
            (.district, Self.district(chinese), Self.district(english))
        ]
        let names = fields.compactMap { level, zh, en -> PlaceName? in
            guard let name = CameraMetadata.clean(zh) ?? CameraMetadata.clean(en) else { return nil }
            return PlaceName(level: level, name: name, englishName: CameraMetadata.clean(en))
        }
        guard !names.isEmpty else { throw Failure.noPlace }
        return PhotoPlace(names: names)
    }

    private static func district(_ placemark: CLPlacemark) -> String? {
        if let area = CameraMetadata.clean(placemark.subLocality) { return area }
        // Depending on the region Apple reports a district/county at this level instead.
        if let area = CameraMetadata.clean(placemark.subAdministrativeArea),
           area != placemark.locality, area != placemark.administrativeArea { return area }
        return nil
    }

    private func lookup(_ location: CLLocation, locale: String) async throws -> CLPlacemark {
        try Task.checkCancellation()
        // Serialized requests, with spacing across batches too. Stop on a service error rather than retrying in a loop.
        if let lastRequest {
            let delay = 2 - Date().timeIntervalSince(lastRequest)
            if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
        }
        try Task.checkCancellation()
        let geocoder = CLGeocoder()
        active = geocoder
        lastRequest = Date()
        let timeout = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(25)) } catch { return }
            geocoder.cancelGeocode()
        }
        defer { timeout.cancel(); if active === geocoder { active = nil } }
        let placemarks: [CLPlacemark]
        do { placemarks = try await geocoder.reverseGeocodeLocation(location, preferredLocale: Locale(identifier: locale)) }
        catch let error as CLError where error.code == .geocodeFoundNoResult { throw Failure.noPlace }
        try Task.checkCancellation()
        guard let placemark = placemarks.first else { throw Failure.noPlace }
        return placemark
    }
}
