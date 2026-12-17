import ActivityKit
import Flutter
import UIKit
import WidgetKit

@MainActor
final class CareBridge {
  static let shared = CareBridge()
  private var channel: FlutterMethodChannel?
  private var pendingAction: String?
  private var refresh: Task<Void, Never>?

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "baby.enfold.app/care", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      switch call.method {
      case "takeAction":
        let command = self.pendingAction
        self.pendingAction = nil
        result(command)
      case "availability":
        if #available(iOS 16.2, *) {
          result(ActivityAuthorizationInfo().areActivitiesEnabled ? "allowed" : "blocked")
        } else {
          result("unsupported")
        }
      case "settings":
        if let url = URL(string: UIApplication.openSettingsURLString) {
          UIApplication.shared.open(url)
        }
        result(nil)
      case "publish":
        guard let raw = call.arguments as? String, let data = raw.data(using: .utf8),
          let snapshot = CareData.decode(data)
        else { return result(FlutterError(code: "snapshot", message: nil, details: nil)) }
        let defaults = UserDefaults(suiteName: CareData.group)
        if defaults?.data(forKey: CareData.key) != data {
          defaults?.set(data, forKey: CareData.key)
          WidgetCenter.shared.reloadTimelines(ofKind: CareData.widgetKind)
        }
        self.update(snapshot.timers)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func accept(_ url: URL) -> Bool {
    guard url.scheme == CareData.scheme, let host = url.host else { return false }
    let command = host + url.path
    // Shortcut links only open UI. Timer actions must match a control the
    // current snapshot actually offers, then Flutter checks the DB again.
    if ["open", "feed", "diaper", "sleep", "nurse"].contains(command) ||
      CareData.saved?.timers.contains(where: { clock in
        clock.actions.contains { $0.command == command }
      }) == true {
      pendingAction = command
      channel?.invokeMethod("actionReady", arguments: nil)
    }
    return true
  }

  private func update(_ clocks: [CareClock]) {
    guard #available(iOS 16.2, *) else { return }
    // Serialize updates so a quick start/pause/finish cannot leave a
    // duplicate or resurrect an activity that was just ended.
    let previous = refresh
    refresh = Task {
      await previous?.value
      var remaining = clocks
      for activity in Activity<CareAttributes>.activities {
        if let index = remaining.firstIndex(where: { $0.kind == activity.attributes.kind }) {
          let clock = remaining.remove(at: index)
          if activity.content.state != clock {
            await activity.update(ActivityContent(state: clock, staleDate: nil))
          }
        } else {
          await activity.end(nil, dismissalPolicy: .immediate)
        }
      }
      guard ActivityAuthorizationInfo().areActivitiesEnabled,
        UIApplication.shared.applicationState == .active else { return }
      for clock in remaining {
        do {
          _ = try Activity<CareAttributes>.request(
            attributes: CareAttributes(kind: clock.kind),
            content: ActivityContent(state: clock, staleDate: nil),
            pushType: nil
          )
        } catch {
          // A system limit must never interfere with saving a care log.
          // Flutter republishes the current state on foreground entry.
          NSLog("Enfold could not start a Live Activity")
        }
      }
    }
  }
}
