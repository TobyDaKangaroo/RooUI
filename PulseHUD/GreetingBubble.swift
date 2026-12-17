import SwiftUI

enum DayPeriod {
    case morning, afternoon, evening, night

    init(date: Date, calendar: Calendar = .current) {
        switch calendar.component(.hour, from: date) {
        case 5..<12: self = .morning
        case 12..<17: self = .afternoon
        case 17..<22: self = .evening
        default: self = .night
        }
    }

    var greeting: String {
        switch self {
        case .morning: "Good morning"
        case .afternoon: "Good afternoon"
        case .evening: "Good evening"
        // "Good night" is a farewell, so late hours get their own wording.
        case .night: "Working late"
        }
    }

    var glow: Color {
        switch self {
        case .morning: .orange
        case .afternoon: .yellow
        case .evening: .pink
        case .night: .indigo
        }
    }

    var symbol: String {
        switch self {
        case .morning: "sunrise.fill"
        case .afternoon: "sun.max.fill"
        case .evening: "sunset.fill"
        case .night: "moon.stars.fill"
        }
    }
}

/// The first name from the macOS account's full name, if it has one.
func firstName(from fullName: String) -> String? {
    let parsed = try? PersonNameComponents(fullName).givenName
    let name = parsed ?? fullName.split(separator: " ").first.map(String.init)
    return name?.isEmpty == false ? name : nil
}

struct GreetingBubble: View {
    /// What the student told the setup wizard, else their macOS first name.
    @AppStorage("userDisplayName") private var savedName = ""

    private var name: String? {
        let chosen = savedName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !chosen.isEmpty { return chosen }
        #if os(macOS)
        return firstName(from: NSFullUserName())
        #else
        return nil
        #endif
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let period = DayPeriod(date: context.date)

            HStack(spacing: 28) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(["Hello", name].compactMap(\.self).joined(separator: ", "))
                        .font(.system(size: 42, weight: .bold, design: .rounded))
                        .lineLimit(2)
                        .minimumScaleFactor(0.5)
                    Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text(context.date, format: .dateTime.hour().minute())
                        .font(.system(size: 28, weight: .light, design: .rounded))
                        .monospacedDigit()
                }

                Spacer(minLength: 0)

                Image(systemName: period.symbol)
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 72))
                    .shadow(color: period.glow.opacity(0.6), radius: 30)
            }
        }
    }
}
