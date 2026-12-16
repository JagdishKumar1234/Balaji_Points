import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      let iconChannel = FlutterMethodChannel(
        name: "com.balaji.points/app_icon",
        binaryMessenger: controller.binaryMessenger
      )
      iconChannel.setMethodCallHandler { call, result in
        guard call.method == "setAppIcon" else {
          result(FlutterMethodNotImplemented)
          return
        }

        let arguments = call.arguments as? [String: Any]
        let iconKey = arguments?["iconKey"] as? String
        let supportedIcons: Set<String> = [
          "aadi_perukku", "ayudha_pooja", "bhogi", "christmas",
          "deepavali", "holi", "independence_day", "kaanum_pongal",
          "karthigai_deepam", "maha_shivaratri", "mattu_pongal",
          "navaratri", "new_year", "republic_day", "tamil_new_year",
          "thai_pongal", "thaipusam", "vaikasi_visakam", "vijayadashami",
          "vinayagar_chaturthi",
        ]
        guard iconKey.map(supportedIcons.contains) ?? true else {
          result(FlutterError(
            code: "invalid_icon",
            message: "The requested app icon is not bundled.",
            details: nil
          ))
          return
        }

        DispatchQueue.main.async {
          guard UIApplication.shared.alternateIconName != iconKey else {
            result(nil)
            return
          }
          UIApplication.shared.setAlternateIconName(iconKey) { error in
            DispatchQueue.main.async {
              if let error {
                result(FlutterError(
                  code: "icon_change_failed",
                  message: error.localizedDescription,
                  details: nil
                ))
              } else {
                result(nil)
              }
            }
          }
        }
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
