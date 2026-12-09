#if os(macOS)
import Cocoa
import FlutterMacOS

public class NimvelloDesktopPlugin: NSObject, FlutterPlugin, FlutterAppLifecycleDelegate {
  private static let channelName = "nimvello_desktop/macos"

  private let channel: FlutterMethodChannel
  private var reopenHandlerInstalled = false

  init(channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger
    )
    let instance = NimvelloDesktopPlugin(channel: channel)
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.addApplicationDelegate(instance)

    // Engines started after launch miss handleDidFinishLaunching(_:).
    if NSRunningApplication.current.isFinishedLaunching {
      instance.installReopenHandler()
    }
  }

  public func handleDidFinishLaunching(_ notification: Notification) {
    installReopenHandler()
  }

  public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    removeReopenHandler()
  }

  private func installReopenHandler() {
    guard !reopenHandlerInstalled else { return }
    reopenHandlerInstalled = true
    NSAppleEventManager.shared().setEventHandler(
      self,
      andSelector: #selector(handleReopenEvent(_:with:)),
      forEventClass: AEEventClass(kCoreEventClass),
      andEventID: AEEventID(kAEReopenApplication)
    )
  }

  private func removeReopenHandler() {
    guard reopenHandlerInstalled else { return }
    reopenHandlerInstalled = false
    NSAppleEventManager.shared().removeEventHandler(
      forEventClass: AEEventClass(kCoreEventClass),
      andEventID: AEEventID(kAEReopenApplication)
    )
  }

  @objc
  private func handleReopenEvent(
    _ event: NSAppleEventDescriptor,
    with replyEvent: NSAppleEventDescriptor
  ) {
    let hasVisibleWindows = NSApp.windows.contains { $0.isVisible }
    channel.invokeMethod("onReopen", arguments: ["hasVisibleWindows": hasVisibleWindows])
    _ = NSApp.delegate?.applicationShouldHandleReopen?(
      NSApp,
      hasVisibleWindows: hasVisibleWindows
    )
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "activateRunningInstance":
      result(activateRunningInstance())
    case "setDockIconVisible":
      guard let args = call.arguments as? [String: Any],
            let visible = args["visible"] as? Bool else {
        result(FlutterError(code: "invalid_args", message: "Expected bool 'visible'.", details: nil))
        return
      }
      let policy: NSApplication.ActivationPolicy = visible ? .regular : .accessory
      let updated = NSApp.setActivationPolicy(policy)
      result(updated)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func activateRunningInstance() -> Bool {
    guard let bundleIdentifier = Bundle.main.bundleIdentifier, !bundleIdentifier.isEmpty else {
      return false
    }
    let currentPid = ProcessInfo.processInfo.processIdentifier
    let runningApps = NSRunningApplication.runningApplications(
      withBundleIdentifier: bundleIdentifier
    )
    var activated = false
    for app in runningApps where app.processIdentifier != currentPid && !app.isTerminated {
      if #available(macOS 14.0, *) {
        activated = app.activate(from: NSRunningApplication.current, options: []) || activated
      } else {
        activated = app.activate(options: [.activateIgnoringOtherApps]) || activated
      }
    }
    return activated
  }
}
#endif
