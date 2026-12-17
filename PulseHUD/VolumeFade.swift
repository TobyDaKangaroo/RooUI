#if os(macOS)
import Foundation

/// Steps a player's volume down to zero, pauses it, then puts the volume back.
enum VolumeFade {
    /// The quiet starting point for easing music in.
    static let floor = 5

    /// Raises the volume in small steps to `target`.
    static func rise(
        to target: Int,
        duration: TimeInterval = 3.5,
        steps: Int = 14,
        write: (Int) async -> Void,
        read: () async -> Int?
    ) async {
        let start = min(floor, target)
        for step in 1...steps {
            try? await Task.sleep(for: .seconds(duration / Double(steps)))
            await write(start + (target - start) * step / steps)
        }
        // Spotify can report one less than it was set to.
        if let reached = await read(), reached == target - 1 {
            await write(target + 1)
        }
    }

    static func run(
        duration: TimeInterval,
        steps: Int = 20,
        read: () async -> Int?,
        write: (Int) async -> Void,
        pause: () async -> Void
    ) async {
        guard let original = await read() else {
            await pause()
            return
        }
        for step in 1...steps {
            await write(original * (steps - step) / steps)
            try? await Task.sleep(for: .seconds(duration / Double(steps)))
        }
        await pause()
        await write(original)
        // Spotify can report one less than it was set to. Without this the volume would creep down.
        if let restored = await read(), restored == original - 1 {
            await write(original + 1)
        }
    }
}
#endif
