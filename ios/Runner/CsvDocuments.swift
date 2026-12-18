import Flutter
import UIKit
import UniformTypeIdentifiers

/// Exports use a private temporary file until the system picker has copied it.
/// Read imports in place under the user's security-scoped grant.
final class CsvDocuments: NSObject, UIDocumentPickerDelegate {
  private var reply: FlutterResult?
  private var exportFolder: URL?
  private var limit = 0

  static func register(_ registrar: FlutterPluginRegistrar) {
    let picker = CsvDocuments()
    let channel = FlutterMethodChannel(
      name: "baby.enfold.app/csv", binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard picker.reply == nil, let presenter = registrar.viewController,
            presenter.presentedViewController == nil else {
        return result(FlutterError(code: "busy", message: nil, details: nil))
      }
      picker.reply = result
      let controller: UIDocumentPickerViewController
      switch call.method {
      case "save":
        guard let args = call.arguments as? [String: Any],
              let name = args["name"] as? String, name == (name as NSString).lastPathComponent,
              let data = args["bytes"] as? FlutterStandardTypedData else {
          return picker.fail()
        }
        let folder = FileManager.default.temporaryDirectory
          .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = folder.appendingPathComponent(name)
        do {
          try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
          picker.exportFolder = folder
          try data.data.write(to: url, options: [.atomic, .completeFileProtection])
        } catch {
          return picker.fail()
        }
        controller = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
      case "open":
        guard let bytes = call.arguments as? Int else { return picker.fail() }
        picker.limit = bytes
        controller = UIDocumentPickerViewController(
          forOpeningContentTypes: [.commaSeparatedText, .plainText], asCopy: false
        )
      default:
        return picker.finish(FlutterMethodNotImplemented)
      }
      controller.delegate = picker
      presenter.present(controller, animated: true)
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(nil)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first, url.isFileURL else { return fail() }
    if exportFolder != nil { return finish(true) }
    let maxBytes = limit
    DispatchQueue.global(qos: .userInitiated).async {
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      var coordinationError: NSError?
      var bytes: Data?
      NSFileCoordinator().coordinate(
        readingItemAt: url, options: [], error: &coordinationError
      ) { local in
        do {
          let file = try FileHandle(forReadingFrom: local)
          defer { try? file.close() }
          var data = Data()
          while let chunk = try file.read(upToCount: 65536), !chunk.isEmpty {
            data.append(chunk)
            if data.count > maxBytes { break }
          }
          bytes = data
        } catch { bytes = nil }
      }
      let contents = coordinationError == nil ? bytes : nil
      DispatchQueue.main.async {
        guard let data = contents else { return self.fail() }
        guard data.count <= maxBytes else { return self.fail("too_large") }
        self.finish(FlutterStandardTypedData(bytes: data))
      }
    }
  }

  private func fail(_ code: String = "document") {
    finish(FlutterError(code: code, message: nil, details: nil))
  }

  private func finish(_ value: Any?) {
    if let folder = exportFolder { try? FileManager.default.removeItem(at: folder) }
    exportFolder = nil
    let callback = reply
    reply = nil
    callback?(value)
  }
}
