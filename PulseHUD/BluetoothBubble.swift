#if os(macOS)
import SwiftUI

/// A slim single-row strip of connected devices.
struct BluetoothBubble: View {
    let monitor: BluetoothMonitor

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .foregroundStyle(.secondary)
                .help("Bluetooth")
                .accessibilityLabel("Bluetooth")

            if monitor.isDenied {
                placeholder("Allow Bluetooth in System Settings > Privacy & Security.")
            } else if monitor.devices.isEmpty {
                placeholder("No Bluetooth devices connected")
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(monitor.devices) { device in
                            DevicePill(device: device)
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DevicePill: View {
    let device: BluetoothDevice

    /// Drops the owner prefix, as in "Sam's AirPods".
    private var shortName: String {
        device.name.replacing(#/^.+?['’]s /#, with: "")
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: device.symbol)
            Text(shortName)
                .lineLimit(1)
                .frame(maxWidth: 140)
                .fixedSize()
            if let battery = device.battery {
                Text("\(battery)%")
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(battery <= 20 ? .red : .green)
            }
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.primary.opacity(0.1), in: .capsule)
        .help(device.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(device.name)
        .accessibilityValue(device.battery.map { "\($0) percent" } ?? "Battery unknown")
    }
}
#endif
