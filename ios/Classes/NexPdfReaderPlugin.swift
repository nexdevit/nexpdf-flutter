// iOS side of the nexpdf Flutter plugin: presents the NexPdfUI reader (channels nexpdf/reader(+/events)).
import Flutter
import UIKit
import NexPdfUI

public final class NexPdfReaderPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private var sink: FlutterEventSink?
    private weak var presented: NexPdfReaderViewController?
    /// The openForResult call waiting for the reader to be dismissed.
    private var pending: FlutterResult?

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = NexPdfReaderPlugin()
        registrar.addMethodCallDelegate(instance, channel: FlutterMethodChannel(name: "nexpdf/reader", binaryMessenger: registrar.messenger()))
        FlutterEventChannel(name: "nexpdf/reader/events", binaryMessenger: registrar.messenger()).setStreamHandler(instance)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "open", "openForResult":
            let forResult = call.method == "openForResult"
            if forResult && pending != nil {
                result(FlutterError(code: "NEXPDF", message: "a reader is already open for a result", details: nil))
                return
            }
            let args = call.arguments as? [String: Any] ?? [:]
            let doc = (args["document"] as? FlutterStandardTypedData)?.data
            let name = args["fileName"] as? String ?? "document.pdf"
            let config = args["config"] as? String ?? "{}"
            guard let host = Self.topViewController() else {
                result(FlutterError(code: "NEXPDF", message: "no view controller to present the reader from", details: nil))
                return
            }
            // Saving the document on dismissal costs a serialization: only when the caller wants it back.
            let onFinish: ((NexPdfReaderResult?) -> Void)? = forResult ? { [weak self] finished in
                guard let reply = self?.pending else { return }
                self?.pending = nil
                var map: [String: Any] = ["modified": finished?.modified == true && finished?.fileURL != nil]
                if let finished { map["fileName"] = finished.fileName }
                if let url = finished?.fileURL, finished?.modified == true { map["path"] = url.path }
                else if let url = finished?.fileURL { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
                reply(map)
            } : nil
            let reader = NexPdfReaderViewController(document: doc, fileName: name, configurationJSON: config, onEvent: { [weak self] event in
                guard let sink = self?.sink else { return }
                let data = JSONSerialization.isValidJSONObject(event.data)
                    ? (try? JSONSerialization.data(withJSONObject: event.data)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                    : "{}"
                sink(["type": event.type, "data": data])
            }, onFinish: onFinish)
            reader.modalPresentationStyle = .fullScreen
            presented = reader
            if forResult { pending = result }
            host.present(reader, animated: true)
            if !forResult { result(nil) }
        case "close":
            presented?.dismiss(animated: true)
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        sink = events
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        sink = nil
        return nil
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}
