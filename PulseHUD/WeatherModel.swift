import CoreLocation
import MapKit
import Observation

@Observable
final class WeatherModel {
    enum State {
        case locating
        case loaded(CurrentWeather, place: String?)
        case failed(String)
    }

    private(set) var state = State.locating

    @ObservationIgnored var refreshInterval = Duration.seconds(15 * 60)
    @ObservationIgnored private var lastLoaded: ContinuousClock.Instant?

    private static let retryInterval = Duration.seconds(60)

    /// Refreshes until the surrounding task is cancelled.
    func run() async {
        // Triggers the system prompt the first time. The manager must outlive the prompt.
        let manager = CLLocationManager()
        manager.requestWhenInUseAuthorization()
        defer { withExtendedLifetime(manager) {} }

        while !Task.isCancelled {
            // Reopening the HUD must not fetch again while the reading is still fresh.
            if let lastLoaded, lastLoaded.duration(to: .now) < refreshInterval {
                try? await Task.sleep(for: refreshInterval - lastLoaded.duration(to: .now))
                continue
            }
            var delay = refreshInterval
            do {
                let location = try await currentLocation()
                let weather = try await OpenMeteo.currentWeather(
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude
                )
                state = .loaded(weather, place: await placeName(for: location))
                lastLoaded = .now
            } catch is CancellationError {
                return
            } catch {
                // Keep showing the last reading through temporary failures, but not
                // once location access has been taken away.
                let isDenied = if case LocationError.denied = error { true } else { false }
                let hasReading = if case .loaded = state { true } else { false }
                if isDenied || !hasReading {
                    state = .failed(error.localizedDescription)
                }
                delay = Self.retryInterval
            }
            try? await Task.sleep(for: delay)
        }
    }

    private enum LocationError: LocalizedError {
        case denied, unavailable

        var errorDescription: String? {
            switch self {
            case .denied: "Allow location access in System Settings > Privacy & Security."
            case .unavailable: "Your location is unavailable."
            }
        }
    }

    private func currentLocation() async throws -> CLLocation {
        for try await update in CLLocationUpdate.liveUpdates() {
            if let location = update.location {
                return location
            }
            if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted {
                throw LocationError.denied
            }
            if update.locationUnavailable {
                throw LocationError.unavailable
            }
            // Otherwise we are still waiting, e.g. for the user to answer the prompt.
        }
        try Task.checkCancellation()
        throw LocationError.unavailable
    }

    /// The city name is optional decoration, so failures are ignored.
    private func placeName(for location: CLLocation) async -> String? {
        let request = MKReverseGeocodingRequest(location: location)
        let items = try? await request?.mapItems
        return items?.first?.addressRepresentations?.cityName
    }
}
