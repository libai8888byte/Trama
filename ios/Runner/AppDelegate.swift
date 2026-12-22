import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var completion: FlutterResult?

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(name: "casa.trama/files",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "excludeBackup", let directory = call.arguments as? String {
        do {
          var url = URL(fileURLWithPath: directory, isDirectory: true)
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try url.setResourceValues(values)
          result(nil)
        } catch { result(FlutterError(code: "backup", message: nil, details: nil)) }
        return
      }
      guard call.method == "save", let paths = call.arguments as? [String],
            let self, self.completion == nil,
            let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
            let controller = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
        result(FlutterError(code: "unavailable", message: nil, details: nil))
        return
      }
      let picker = UIDocumentPickerViewController(forExporting: paths.map { URL(fileURLWithPath: $0) }, asCopy: true)
      picker.delegate = self
      picker.isModalInPresentation = true
      self.completion = result
      controller.present(picker, animated: true)
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    completion?(false)
    completion = nil
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    completion?(true)
    completion = nil
  }
}
