import SwiftUI

struct WeatherBubble: View {
    let model: WeatherModel

    var body: some View {
        Group {
            switch model.state {
            case .locating:
                HStack(spacing: 20) {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 72)
                    Text("Finding your weather…")
                        .foregroundStyle(.secondary)
                }

            case let .loaded(weather, place):
                HStack(spacing: 20) {
                    Image(systemName: weather.symbol)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 56))
                        .frame(width: 72)

                    VStack(alignment: .leading, spacing: 6) {
                        // Formats in the user's preferred temperature unit.
                        Text(weather.temperature, format: .measurement(
                            width: .abbreviated,
                            usage: .weather,
                            numberFormatStyle: .number.precision(.fractionLength(0))
                        ))
                        .font(.system(size: 44, weight: .semibold, design: .rounded))

                        Text([weather.condition, place].compactMap(\.self).joined(separator: " · "))
                            .font(.title3)
                            .foregroundStyle(.secondary)

                        // Open-Meteo's license asks for attribution.
                        Link("Data: Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

            case let .failed(message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
