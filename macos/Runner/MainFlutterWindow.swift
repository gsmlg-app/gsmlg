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
    WorkspaceBookmarkBridge.shared.bind(flutterViewController.engine.binaryMessenger)
    ClipboardBridge.shared.bind(flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

/// App-scoped bookmarks are captured from the original panel URL. Every
/// successful start has one matching stop when the final binding goes away.
final class WorkspaceBookmarkBridge {
  static let shared = WorkspaceBookmarkBridge()
  private var active: [String: (url: URL, data: Data)] = [:]

  func bind(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "gsmlg/workspace-bookmarks", binaryMessenger: messenger)
    channel.setMethodCallHandler { [self] call, result in
      switch call.method {
      case "pick":
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.begin { response in
          guard response == .OK, let url = panel.url else { result(nil); return }
          do {
            let selection = try self.capture(url)
            result(["path": selection.path, "bookmark": FlutterStandardTypedData(bytes: selection.data)])
          } catch {
            result(FlutterError(code: "bookmark_failed", message: error.localizedDescription, details: nil))
          }
        }
      case "activate":
        guard let args = call.arguments as? [String: Any], let path = args["path"] as? String,
              let input = args["bookmark"] as? FlutterStandardTypedData else {
          result(FlutterError(code: "invalid_bookmark", message: nil, details: nil)); return
        }
        do {
          result(try activate(path, data: input.data).map { FlutterStandardTypedData(bytes: $0) })
        } catch {
          result(FlutterError(code: "reauthorization_required", message: error.localizedDescription, details: nil))
        }
      case "releaseExcept":
        guard let paths = call.arguments as? [String] else {
          result(FlutterError(code: "invalid_paths", message: nil, details: nil)); return
        }
        release(except: Set(paths))
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func capture(_ url: URL) throws -> (path: String, data: Data) {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let data = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    return (url.resolvingSymlinksInPath().standardizedFileURL.path, data)
  }

  func activate(_ path: String, data: Data) throws -> Data? {
    if active[path]?.data == data { return nil }
    var stale = false
    let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                      relativeTo: nil, bookmarkDataIsStale: &stale)
    guard url.startAccessingSecurityScopedResource() else {
      throw CocoaError(.fileReadNoPermission)
    }
    var retainScope = false
    defer { if !retainScope { url.stopAccessingSecurityScopedResource() } }
    guard url.resolvingSymlinksInPath().standardizedFileURL.path == path,
          try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
      throw CocoaError(.fileReadNoPermission)
    }
    let refreshed = stale ? try url.bookmarkData(options: .withSecurityScope,
        includingResourceValuesForKeys: nil, relativeTo: nil) : nil
    active[path]?.url.stopAccessingSecurityScopedResource()
    active[path] = (url, refreshed ?? data)
    retainScope = true
    return refreshed
  }

  func release(except paths: Set<String>) {
    for path in active.keys.filter({ !paths.contains($0) }) {
      active.removeValue(forKey: path)?.url.stopAccessingSecurityScopedResource()
    }
  }
}
