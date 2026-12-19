import Flutter
import StoreKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "EnfoldCsv") {
      CsvDocuments.register(registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "EnfoldCare") {
      CareBridge.shared.register(with: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "EnfoldStoreUpdates") {
      let channel = FlutterMethodChannel(
        name: "baby.enfold.app/store_updates", binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { call, result in
        if call.method == "requestReview" {
          guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive && $0.keyWindow != nil })
          else { return result(nil) }
          if #available(iOS 16.0, *) {
            AppStore.requestReview(in: scene)
          } else {
            SKStoreReviewController.requestReview(in: scene)
          }
          return result(nil)
        }
        guard call.method == "storefront" else { return result(FlutterMethodNotImplemented) }
        Task { @MainActor in
          guard let store = await Storefront.current else { return result(nil) }
          // StoreKit gives a three-letter country code. Lookup expects two letters.
          let locale = Locale(identifier: "und_" + store.countryCode)
          let country: String?
          if #available(iOS 16.0, *) {
            country = locale.region?.identifier
          } else {
            country = locale.regionCode
          }
          guard let country, country.count == 2 else { return result(nil) }
          let os = ProcessInfo.processInfo.operatingSystemVersion
          result(["country": country, "os": "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"])
        }
      }
    }
  }
}
