import SwiftUI
import WidgetKit

struct LauncherWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SimplePhoneLauncher", provider: LauncherProvider()) { entry in
            LauncherWidgetView(entry: entry)
        }
        // Both strings are keys into Localizable.xcstrings; change one there too.
        .configurationDisplayName("TSP - The Simple Phone")
        .description("Your apps as a calm text list.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
