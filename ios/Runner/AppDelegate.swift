import Flutter
import UIKit
import GoogleMaps

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let googleMapsApiKey = Bundle.main.object(
      forInfoDictionaryKey: "GoogleMapsApiKey"
    ) as? String

    if let googleMapsApiKey = googleMapsApiKey,
       !googleMapsApiKey.isEmpty,
       !googleMapsApiKey.contains("$(") {
      GMSServices.provideAPIKey(googleMapsApiKey)
    } else {
      print("Google Maps iOS API key is missing. Check ios/Flutter/Secrets.xcconfig")
    }

    // 앱이 앞에 있을 때도 일정 알림을 보이게 한다(flutter_local_notifications).
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}