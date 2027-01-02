import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let voice = Voice()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Or a warning to get off would not show with the app open.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // What Flutter cannot do on its own, as in MainActivity.kt.
    FlutterMethodChannel(
      name: "ec.mueveteuio.app/native",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { [voice] call, result in
      let given = call.arguments as? [String: Any]
      let text = given?["text"] as? String ?? ""
      switch call.method {
      case "say":
        result(voice.say(text))
      case "share":
        result(Share.open(text, picture: (given?["picture"] as? FlutterStandardTypedData)?.data))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
