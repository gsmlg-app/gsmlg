import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  // Closing the view must keep the engine, model and host-owned jobs alive.
  // AppKit sends explicit Quit through FlutterAppDelegate's termination handler.
  override func performClose(_ sender: Any?) {
    orderOut(sender)
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    EditorDocumentBridge.shared.bind(flutterViewController.engine.binaryMessenger)
    ClipboardBridge.shared.bind(flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}
