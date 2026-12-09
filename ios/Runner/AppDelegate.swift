import CoreMotion
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let bootstrapPedometer = CMPedometer()
  private let pedometerLock = NSLock()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "com.hutech.suc_khoe/pedometer_bootstrap",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      if call.method == "queryInitialSteps" {
        self.queryInitialSteps(result: result)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func queryInitialSteps(result: @escaping FlutterResult) {
    guard CMPedometer.isStepCountingAvailable() else {
      result(nil)
      return
    }
    let authStatus = CMPedometer.authorizationStatus()
    if authStatus == .denied || authStatus == .restricted {
      result(nil)
      return
    }

    let now = Date()
    let startOfToday = Calendar.current.startOfDay(for: now)
    let dateOfLastReboot = Date(
      timeIntervalSince1970: now.timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime
    )

    let group = DispatchGroup()
    var todaySteps: Int?
    var sinceBootSteps: Int?

    group.enter()
    bootstrapPedometer.queryPedometerData(from: startOfToday, to: now) { [weak self] data, error in
      if error == nil, let count = data?.numberOfSteps.intValue {
        self?.pedometerLock.lock()
        todaySteps = count
        self?.pedometerLock.unlock()
      }
      group.leave()
    }

    group.enter()
    bootstrapPedometer.queryPedometerData(from: dateOfLastReboot, to: now) { [weak self] data, error in
      if error == nil, let count = data?.numberOfSteps.intValue {
        self?.pedometerLock.lock()
        sinceBootSteps = count
        self?.pedometerLock.unlock()
      }
      group.leave()
    }

    group.notify(queue: .main) { [weak self] in
      self?.pedometerLock.lock()
      let boot = sinceBootSteps
      let today = todaySteps
      self?.pedometerLock.unlock()

      guard let boot = boot else {
        result(nil)
        return
      }
      var payload: [String: Int] = ["sinceBoot": boot]
      if let today = today {
        payload["today"] = today
      }
      result(payload)
    }
  }
}
