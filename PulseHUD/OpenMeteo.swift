import Foundation

struct CurrentWeather {
    let temperature: Measurement<UnitTemperature>
    let code: Int
    let isDay: Bool
    /// Pressure reduced to sea level, in hPa. Close to the QNH pilots use.
    var pressure: Double?
    var windKnots: Double?

    /// Text for a WMO weather interpretation code, as used by Open-Meteo.
    var condition: String {
        switch code {
        case 0: "Clear"
        case 1: "Mostly clear"
        case 2: "Partly cloudy"
        case 3: "Overcast"
        case 45, 48: "Fog"
        case 51...57: "Drizzle"
        case 61...67: "Rain"
        case 71...77: "Snow"
        case 80...82: "Rain showers"
        case 85, 86: "Snow showers"
        case 95...99: "Thunderstorm"
        default: "Unknown"
        }
    }

    var symbol: String {
        switch code {
        case 0, 1: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...65, 80...82: "cloud.rain.fill"
        case 66, 67: "cloud.sleet.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "questionmark.circle"
        }
    }
}

/// Client for the free Open-Meteo forecast API. No API key is needed.
enum OpenMeteo {
    private struct Response: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let weather_code: Int
            let is_day: Int
            let pressure_msl: Double?
            let wind_speed_10m: Double?
        }
        let current: Current
    }

    static func currentWeather(latitude: Double, longitude: Double) async throws -> CurrentWeather {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        // Two decimals (about 1 km) is enough for weather and avoids sending a precise position.
        let coordinate = FloatingPointFormatStyle<Double>.number
            .precision(.fractionLength(2))
            .locale(Locale(identifier: "en_US_POSIX"))
        components.queryItems = [
            URLQueryItem(name: "latitude", value: latitude.formatted(coordinate)),
            URLQueryItem(name: "longitude", value: longitude.formatted(coordinate)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day,pressure_msl,wind_speed_10m"),
            URLQueryItem(name: "wind_speed_unit", value: "kn"),
        ]

        let (data, response) = try await URLSession.shared.data(from: components.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }

        let current = try JSONDecoder().decode(Response.self, from: data).current
        return CurrentWeather(
            temperature: Measurement(value: current.temperature_2m, unit: .celsius),
            code: current.weather_code,
            isDay: current.is_day == 1,
            pressure: current.pressure_msl,
            windKnots: current.wind_speed_10m
        )
    }
}
