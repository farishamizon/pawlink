import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    let localFirebaseChannel = FlutterMethodChannel(
      name: "pawlink/local_firebase",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    localFirebaseChannel.setMethodCallHandler { call, result in
      guard call.method == "disableMessagingAutoInit" else {
        result(FlutterMethodNotImplemented)
        return
      }
      // Firebase Messaging reads this key before checking its Info.plist default.
      // Keep the override in memory for this process.
      let defaults = UserDefaults.standard
      var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
      arguments["com.firebase.messaging.auto-init.enabled"] = false
      defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
      result(nil)
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
