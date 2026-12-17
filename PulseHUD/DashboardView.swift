#if os(macOS)
import SwiftUI

/// The bento grid: everyday bubbles on the left, reminders and Study Mode on the right.
struct DashboardView: View {
    let controller: PanelController
    let hasAppeared: Bool

    var body: some View {
        HStack(spacing: 16) {
            VStack(spacing: 14) {
                let extras = controller.extras
                let hasWidgets = extras.weather || extras.energy || extras.music || extras.bluetooth

                // The glow colour follows the time of day.
                TimelineView(.everyMinute) { context in
                    GreetingBubble()
                        .glassBubble(glow: DayPeriod(date: context.date).glow)
                }
                .appear(hasAppeared, order: 0)
                // With every widget hidden, the greeting takes the whole column.
                .frame(minHeight: 190, maxHeight: hasWidgets ? 190 : .infinity)

                if extras.weather || extras.energy {
                    HStack(spacing: 14) {
                        if extras.weather {
                            WeatherBubble(model: controller.weather, showsAdvanced: extras.showsAdvancedWeather)
                                .glassBubble(glow: .cyan, padding: 18)
                                // The battery card gets the room it needs.
                                .frame(maxWidth: extras.energy ? (extras.showsAdvancedWeather ? 300 : 250) : .infinity)
                                .appear(hasAppeared, order: 1)
                        }
                        if extras.energy {
                            EnergyCard(controller: controller)
                                .appear(hasAppeared, order: 2)
                        }
                    }
                    .frame(height: 200)
                }

                if extras.music {
                    MusicBubble(music: controller.music, isHUDVisible: controller.isVisible)
                        .glassBubble(glow: controller.music.source == .spotify ? .green : .pink)
                        .appear(hasAppeared, order: 3)
                        .frame(height: 200)
                }

                if extras.bluetooth {
                    BluetoothBubble(monitor: controller.bluetooth)
                        .glassBubble(glow: .blue, padding: 14)
                        .appear(hasAppeared, order: 4)
                        .frame(height: 64)
                }
                if hasWidgets {
                    Spacer(minLength: 0)
                }
            }

            if !controller.extras.isCompact {
                HomeStudyColumn(controller: controller, hasAppeared: hasAppeared)
                    .frame(width: 320)
            }

            VStack(spacing: 16) {
                RemindersBubble(controller: controller)
                    .glassBubble(glow: .orange)
                    .appear(hasAppeared, order: 5)
                StudyBubble(timer: controller.pomodoro) { controller.isStudyMode = true }
                    .glassBubble(glow: .indigo)
                    .appear(hasAppeared, order: 6)
                    .frame(height: 170)
            }
            .frame(width: 340)
        }
    }
}
#endif
