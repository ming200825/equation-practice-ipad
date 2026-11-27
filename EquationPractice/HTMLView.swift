import SwiftUI
import WebKit

/// Only question/solution typesetting uses WebKit. Handwriting uses PencilKit.
struct HTMLView: UIViewRepresentable {
    let html: String
    var fontSize: Int = 17

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        web.allowsLinkPreview = false
        return web
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func updateUIView(_ web: WKWebView, context: Context) {
        let content = Self.document(html: html, fontSize: fontSize)
        guard content != context.coordinator.lastDocument else { return }
        context.coordinator.lastDocument = content
        web.loadHTMLString(content, baseURL: nil)
    }

    final class Coordinator {
        var lastDocument = ""
    }

    static func document(html: String, fontSize: Int = 17, worksheet: Bool = false, foreground: Bool = false) -> String {
        """
        <!doctype html><html lang="zh-CN"><head><meta name="viewport" content="width=device-width,initial-scale=1"><style>
        *{box-sizing:border-box;-webkit-user-select:none;user-select:none;-webkit-touch-callout:none}
        html{background:transparent}body{margin:0;padding:2px 4px 8px;display:flow-root;font-family:-apple-system,"PingFang SC",sans-serif;color:#243f43;font-size:\(fontSize)px;line-height:1.75;overflow-wrap:anywhere;\(foreground ? "text-shadow:-1px -1px 1px white,1px -1px 1px white,-1px 1px 1px white,1px 1px 1px white" : "")}
        \(foreground ? "img{visibility:hidden}" : "")
        p{margin:0 0 6px}.doc-image{max-width:100%;width:auto;height:auto;max-height:\(worksheet ? 300 : 125)px;vertical-align:middle;margin:4px 7px 4px 0}.question-diagram{float:right;max-width:32%;margin-left:10px}
        table{border-collapse:collapse;font-size:.85em;max-width:100%}td{border:1px solid #a6b5af;padding:4px 8px;text-align:center;min-width:28px}td p{margin:0}.table-scroll{overflow:\(worksheet ? "visible" : "auto");margin:6px 0}
        .frac{display:inline-flex;flex-direction:column;vertical-align:middle;text-align:center;line-height:1.3;margin:0 .15em;font-family:"Times New Roman",serif;font-size:.94em;white-space:nowrap}.frac>span:first-child{border-bottom:1px solid;padding:0 .15em}.frac>span:last-child{padding:0 .15em}
        .matrix{display:inline-flex;flex-direction:column;vertical-align:middle}.matrix-row{display:flex;justify-content:space-around;gap:9px}.math-bracket{font-size:1.7em;vertical-align:middle}.answer-blank{color:#176b5b;letter-spacing:2px;padding:0 4px}
        </style></head><body>\(html)</body></html>
        """
    }
}
