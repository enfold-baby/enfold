import ActivityKit
import Foundation

struct CareAction: Codable, Hashable {
  let command: String
  let title: String
}

struct CareClock: Codable, Hashable {
  let kind: String
  let title: String
  let short: String
  let base: Int64?
  let paused: String?
  let actions: [CareAction]

  var start: Date? { base.map { Date(timeIntervalSince1970: Double($0) / 1000) } }
  var symbol: String { kind == "sleep" ? "moon.fill" : "timer" }
}

struct CareData: Codable {
  static let group = "group.baby.enfold.app.care"
  static let widgetKind = "EnfoldCare"
  static let key = "care.snapshot"
  static let scheme = "enfoldcare"

  let quick: String
  let feed: String
  let diaper: String
  let sleep: String
  let nurse: String
  let timers: [CareClock]

  static func url(_ command: String) -> URL {
    URL(string: "\(scheme)://\(command)")!
  }

  static func decode(_ data: Data?) -> CareData? {
    guard let data else { return nil }
    return try? JSONDecoder().decode(Self.self, from: data)
  }

  static var saved: CareData? {
    decode(UserDefaults(suiteName: group)?.data(forKey: key))
  }
}

@available(iOS 16.2, *)
struct CareAttributes: ActivityAttributes {
  typealias ContentState = CareClock
  let kind: String
}
