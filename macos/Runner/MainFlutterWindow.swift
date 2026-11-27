import Cocoa
import FlutterMacOS
import UserNotifications

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // Holmstead's own notifications on the Mac (your turn, hurry up, invites),
    // shown while the app runs in the background.
    let notify = FlutterMethodChannel(name: "hexlands/notify", binaryMessenger: flutterViewController.engine.binaryMessenger)
    notify.setMethodCallHandler { call, result in
      let center = UNUserNotificationCenter.current()
      switch call.method {
      case "allow":
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
          DispatchQueue.main.async { result(granted) }
        }
      case "show":
        let args = call.arguments as? [String: Any] ?? [:]
        let content = UNMutableNotificationContent()
        content.title = args["title"] as? String ?? "Holmstead"
        content.body = args["body"] as? String ?? ""
        content.sound = .default
        let id = args["id"] as? String ?? UUID().uuidString
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { _ in }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
  }
}
