import ActivityKit
import SwiftUI
import WidgetKit

@main
struct CareWidgets: WidgetBundle {
  var body: some Widget {
    QuickCareWidget()
    if #available(iOSApplicationExtension 16.2, *) {
      CareLiveActivity()
    }
  }
}

private struct Entry: TimelineEntry {
  let date = Date()
  let data: CareData

  static var preview: Entry {
    Entry(data: CareData(
      quick: String(localized: "Quick actions"),
      feed: String(localized: "Feed"), diaper: String(localized: "Diaper"),
      sleep: String(localized: "Sleep"), nurse: String(localized: "Nurse"), timers: []
    ))
  }
}

private struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> Entry { .preview }

  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    completion(context.isPreview ? .preview : latest)
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    completion(Timeline(entries: [latest], policy: .never))
  }

  private var latest: Entry {
    guard let data = CareData.saved else { return .preview }
    return Entry(data: data)
  }
}

private struct QuickCareWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: CareData.widgetKind, provider: Provider()) { entry in
      QuickCareView(data: entry.data)
    }
    .configurationDisplayName("Quick actions")
    .description("Log care and follow active timers.")
    .supportedFamilies(families)
  }

  private var families: [WidgetFamily] {
    if #available(iOSApplicationExtension 16.0, *) {
      return [.systemMedium, .accessoryRectangular]
    }
    return [.systemMedium]
  }
}

private struct ClockText: View {
  let clock: CareClock
  var compact = false

  var body: some View {
    Group {
      if let date = clock.start {
        Text(date, style: .timer)
          .multilineTextAlignment(.trailing)
      } else if compact {
        Image(systemName: "pause.fill")
      } else {
        Text(clock.paused ?? "")
      }
    }
    .monospacedDigit()
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .privacySensitive()
  }
}

private struct QuickCareView: View {
  let data: CareData
  @Environment(\.widgetFamily) private var family
  @Environment(\.colorScheme) private var scheme

  private var card: Color {
    scheme == .dark ? Color(red: 0.08, green: 0.1, blue: 0.09)
      : Color(red: 0.98, green: 0.97, blue: 0.95)
  }

  @ViewBuilder var body: some View {
    if #available(iOSApplicationExtension 17.0, *) {
      content.containerBackground(for: .widget) { card }
    } else if family == .systemMedium {
      content.padding(12).background(card)
    } else {
      content
    }
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: 6) {
      if data.timers.isEmpty {
        Label("Enfold", systemImage: "leaf.fill")
          .font(.headline)
        Text(data.quick).font(.caption).foregroundStyle(.secondary)
      } else {
        ForEach(data.timers, id: \.kind) { clock in
          HStack(spacing: 5) {
            Image(systemName: clock.symbol)
            Text(family == .systemMedium ? clock.title : clock.short)
              .lineLimit(1).minimumScaleFactor(0.65).fixedSize()
            ClockText(clock: clock)
          }
          .font(.subheadline.bold())
          .privacySensitive()
        }
      }
      if family == .systemMedium {
        Spacer(minLength: 0)
        HStack(spacing: 6) {
          tile("feed", data.feed, "fork.knife", .green)
          tile("diaper", data.diaper, "drop.fill", .pink)
          tile("sleep", data.sleep, "moon.fill", .blue)
          tile("nurse", data.nurse, "timer", .purple)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .widgetURL(CareData.url("open"))
  }

  private func tile(_ command: String, _ label: String, _ symbol: String, _ tint: Color) -> some View {
    Link(destination: CareData.url(command)) {
      VStack(spacing: 6) {
        Image(systemName: symbol).font(.system(size: 19, weight: .semibold))
        Text(label).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
      }
      .frame(maxWidth: .infinity, minHeight: 54, maxHeight: 70)
      .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 15))
    }
    .accessibilityLabel(label)
  }
}

@available(iOSApplicationExtension 16.2, *)
private struct Controls: View {
  let clock: CareClock

  var body: some View {
    HStack(spacing: 8) {
      ForEach(clock.actions, id: \.command) { action in
        Link(destination: CareData.url(action.command)) {
          Text(action.title)
            .font(.subheadline.bold())
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(.primary.opacity(0.1), in: Capsule())
        }
      }
    }
  }
}

@available(iOSApplicationExtension 16.2, *)
private struct CareLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: CareAttributes.self) { context in
      let clock = context.state
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Label("Enfold", systemImage: clock.symbol)
            .font(.subheadline.bold()).fixedSize()
          ClockText(clock: clock).font(.title2.bold())
        }
        Text(clock.title).font(.headline).privacySensitive()
        if !clock.actions.isEmpty { Controls(clock: clock) }
      }
      .padding(16)
      .widgetURL(CareData.url("open"))
      .activityBackgroundTint(Color(red: 0.13, green: 0.21, blue: 0.18))
      .activitySystemActionForegroundColor(.white)
      .foregroundStyle(.white)
    } dynamicIsland: { context in
      let clock = context.state
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label(clock.title, systemImage: clock.symbol)
            .font(.subheadline.bold()).privacySensitive()
        }
        DynamicIslandExpandedRegion(.trailing) {
          ClockText(clock: clock).font(.headline).frame(maxWidth: 140)
        }
        DynamicIslandExpandedRegion(.bottom) {
          if !clock.actions.isEmpty { Controls(clock: clock) }
        }
      } compactLeading: {
        Image(systemName: clock.symbol)
      } compactTrailing: {
        ClockText(clock: clock, compact: true).font(.caption.bold())
          .frame(width: clock.start == nil ? 16 : 54)
      } minimal: {
        Image(systemName: clock.start == nil ? "pause.fill" : clock.symbol)
      }
      .widgetURL(CareData.url("open"))
      .keylineTint(Color(red: 0.62, green: 0.8, blue: 0.71))
    }
  }
}
