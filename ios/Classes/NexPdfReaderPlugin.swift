// iOS side of the nexpdf Flutter plugin: presents the NexPdfUI reader (channels nexpdf/reader(+/events)).
import Flutter
import UIKit
import NexPdfUI

public final class NexPdfReaderPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private var sink: FlutterEventSink?
    private weak var presented: NexPdfReaderViewController?

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = NexPdfReaderPlugin()
        registrar.addMethodCallDelegate(instance, channel: FlutterMethodChannel(name: "nexpdf/reader", binaryMessenger: registrar.messenger()))
        FlutterEventChannel(name: "nexpdf/reader/events", binaryMessenger: registrar.messenger()).setStreamHandler(instance)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "open":
            let args = call.arguments as? [String: Any] ?? [:]
            let doc = (args["document"] as? FlutterStandardTypedData)?.data
            let name = args["fileName"] as? String ?? "document.pdf"
            let config = args["config"] as? String ?? "{}"
            guard let host = Self.topViewController() else {
                result(FlutterError(code: "NEXPDF", message: "no view controller to present the reader from", details: nil))
                return
            }
            let reader = NexPdfReaderViewController(document: doc, fileName: name, configurationJSON: config) { [weak self] event in
                guard let sink = self?.sink else { return }
                let data = JSONSerialization.isValidJSONObject(event.data)
                    ? (try? JSONSerialization.data(withJSONObject: event.data)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                    : "{}"
                sink(["type": event.type, "data": data])
            }
            reader.modalPresentationStyle = .fullScreen
            presented = reader
            host.present(reader, animated: true)
            result(nil)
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
