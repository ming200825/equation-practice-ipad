import SwiftUI
import PencilKit
import WebKit

@MainActor
final class DrawingController: NSObject, ObservableObject, PKCanvasViewDelegate {
    enum SheetKind: String { case question, answer }

    @Published var erasing = false
    @Published var color: UIColor = UIColor(red: 0.14, green: 0.25, blue: 0.26, alpha: 1)
    @Published var width: CGFloat = 3
    @Published var pencilOnly = false
    @Published var grid = true
    @Published var page = 0
    @Published var pageCount = 1
    @Published var saveError: String?
    @Published private(set) var revision = UUID()

    let kind: SheetKind
    var paperWidth: CGFloat { kind == .question ? 1000 : 760 }
    weak var canvas: PKCanvasView?
    private var questionID = 1
    private var pendingSave: DispatchWorkItem?
    private var pendingLegacy: PKDrawing?
    private var isLoading = false
    private var dirty = false

    init(kind: SheetKind = .question) {
        self.kind = kind
        super.init()
    }

    private var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }
    private var directory: URL {
        supportDirectory.appendingPathComponent("EquationWorksheets/\(kind.rawValue)", isDirectory: true)
    }
    private var drawingURL: URL { directory.appendingPathComponent("q\(questionID)-p\(page).drawing") }
    private var pageCountKey: String {
        kind == .question ? "pages-\(questionID)" : "answer-pages-\(questionID)"
    }

    func load(question id: Int) {
        flush()
        questionID = id
        page = 0
        pageCount = max(1, UserDefaults.standard.integer(forKey: pageCountKey))
        loadPage()
    }

    func selectPage(_ newPage: Int) {
        guard newPage >= 0 && newPage < pageCount && newPage != page else { return }
        flush(); page = newPage; loadPage()
    }

    func addPage() {
        flush(); pageCount += 1
        UserDefaults.standard.set(pageCount, forKey: pageCountKey)
        page = pageCount - 1; loadPage()
    }

    func loadPage() {
        restoreDrawing()
        revision = UUID()
    }

    func attach(_ newCanvas: PKCanvasView) {
        canvas = newCanvas
        restoreDrawing()
    }

    private func restoreDrawing() {
        guard let canvas else { return }
        isLoading = true
        pendingLegacy = nil
        if let data = try? Data(contentsOf: drawingURL), let saved = try? PKDrawing(data: data) {
            canvas.drawing = saved
        } else {
            canvas.drawing = PKDrawing()
            if kind == .question {
                let legacyURL = supportDirectory.appendingPathComponent("EquationDrawings/q\(questionID)-p\(page).drawing")
                if let data = try? Data(contentsOf: legacyURL), let saved = try? PKDrawing(data: data) {
                    pendingLegacy = saved
                }
            }
        }
        canvas.undoManager?.removeAllActions()
        isLoading = false; dirty = false
    }

    // Keep old files untouched; place their strokes below the new question once
    // WebKit has measured all text, tables and embedded images.
    func preparePaper(contentBottom: CGFloat) {
        guard let legacy = pendingLegacy, let canvas else { return }
        pendingLegacy = nil
        let oldWidth = max(1600, legacy.bounds.isNull ? 0 : legacy.bounds.maxX + 24)
        let scale = (paperWidth - 40) / oldWidth
        isLoading = true
        canvas.drawing = legacy
            .transformed(using: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(using: CGAffineTransform(translationX: 20, y: contentBottom + 24))
        isLoading = false
        dirty = true
        flush()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoading else { return }
        dirty = true
        pendingSave?.cancel()
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) { scheduleSave() }

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flush() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    func undo() { canvas?.undoManager?.undo(); scheduleSave() }
    func redo() { canvas?.undoManager?.redo(); scheduleSave() }
    func clear() {
        pendingLegacy = nil
        canvas?.drawing = PKDrawing()
        dirty = true
        flush()
    }

    func flush() {
        pendingSave?.cancel(); pendingSave = nil
        guard dirty, let canvas else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try canvas.drawing.dataRepresentation().write(to: drawingURL, options: .atomic)
            dirty = false; saveError = nil
        } catch {
            saveError = "笔迹保存失败，请先保留截图。"
        }
    }
}

/// PencilKit owns the viewport and all touch/zoom handling. The noninteractive
/// question paper follows its public zoomScale/contentOffset underneath the ink.
struct NativeWorksheet: UIViewRepresentable {
    @ObservedObject var controller: DrawingController
    let html: String

    func makeUIView(context: Context) -> WorksheetView {
        WorksheetView(controller: controller)
    }

    func updateUIView(_ view: WorksheetView, context: Context) {
        view.configure(html: html)
    }
}

@MainActor
final class WorksheetView: UIView, PKCanvasViewDelegate, WKNavigationDelegate {
    private let controller: DrawingController
    private let paper = UIView()
    private let grid = WorksheetGrid()
    private let web: WKWebView
    private let ink = PKCanvasView()
    private var document = ""
    private var sheetRevision: UUID?
    private var loadingRevision: UUID?
    private var navigation: WKNavigation?
    private var contentHeight: CGFloat = 1
    private var paperSize = CGSize.zero
    private var needsInitialScale = true
    private var previousViewport = CGSize.zero
    private var wasAtFitWidth = true
    private var layingOut = false

    init(controller: DrawingController) {
        self.controller = controller
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        web = WKWebView(frame: .zero, configuration: config)
        super.init(frame: .zero)
        clipsToBounds = true
        backgroundColor = .white

        paper.backgroundColor = .white
        paper.isUserInteractionEnabled = false
        addSubview(paper)
        grid.isUserInteractionEnabled = false
        paper.addSubview(grid)

        web.navigationDelegate = self
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.isUserInteractionEnabled = false
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsLinkPreview = false
        paper.addSubview(web)

        ink.backgroundColor = .clear
        ink.isOpaque = false
        ink.contentInsetAdjustmentBehavior = .never
        ink.bounces = false
        ink.bouncesZoom = false
        ink.alwaysBounceVertical = false
        ink.alwaysBounceHorizontal = false
        ink.delegate = self
        ink.accessibilityIdentifier = controller.kind == .question ? "questionWorksheet" : "answerWorksheet"
        ink.accessibilityLabel = controller.kind == .question ? "题目批注纸" : "答案批注纸"
        ink.accessibilityHint = "单指或笔书写，双指移动和缩放"
        addSubview(ink)
        controller.attach(ink)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(html: String) {
        ink.drawingPolicy = controller.pencilOnly ? .pencilOnly : .anyInput
        ink.panGestureRecognizer.minimumNumberOfTouches = 2
        if controller.erasing {
            ink.tool = PKEraserTool(.bitmap, width: 22)
        } else {
            ink.tool = PKInkingTool(.pen, color: controller.color, width: controller.width)
        }
        grid.isHidden = !controller.grid
        let changedSheet = sheetRevision != controller.revision
        if changedSheet {
            sheetRevision = controller.revision
            needsInitialScale = true
        }
        let newDocument = HTMLView.document(html: html, fontSize: controller.kind == .question ? 28 : 30, worksheet: true)
        if document != newDocument {
            document = newDocument
            loadingRevision = controller.revision
            contentHeight = 1
            navigation = web.loadHTMLString(newDocument, baseURL: nil)
        } else if changedSheet {
            loadingRevision = controller.revision
            if !web.isLoading { controller.preparePaper(contentBottom: contentHeight + 20) }
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 && bounds.height > 0, !layingOut else { return }
        layingOut = true
        defer { layingOut = false; synchronizePaper() }

        let viewportChanged = bounds.size != previousViewport
        let fittedBeforeResize = wasAtFitWidth
        let oldScale = max(ink.zoomScale, 0.01)
        let oldCenter = CGPoint(x: (ink.contentOffset.x + previousViewport.width / 2) / oldScale,
                                y: (ink.contentOffset.y + previousViewport.height / 2) / oldScale)
        if ink.frame != bounds { ink.frame = bounds }

        let fit = bounds.width / controller.paperWidth
        let inkBottom = ink.drawing.bounds.isNull ? 0 : ink.drawing.bounds.maxY + 80
        let viewportHeight = bounds.height / fit
        paperSize = CGSize(width: controller.paperWidth,
                           height: max(1400, contentHeight + 800, inkBottom, viewportHeight))
        paper.bounds = CGRect(origin: .zero, size: paperSize)
        grid.frame = paper.bounds
        web.frame = CGRect(x: 20, y: 20, width: controller.paperWidth - 40, height: max(1, contentHeight))

        let minScale = min(fit, bounds.height / paperSize.height)
        if ink.minimumZoomScale != minScale { ink.minimumZoomScale = minScale }
        let maximum = max(3, fit * 4)
        if ink.maximumZoomScale != maximum { ink.maximumZoomScale = maximum }
        if needsInitialScale {
            // PKCanvasView receives logical paper dimensions before fitting.
            ink.setZoomScale(1, animated: false)
            ink.contentSize = paperSize
            ink.setZoomScale(fit, animated: false)
            ink.contentSize = scaledPaperSize
            ink.contentOffset = .zero
            needsInitialScale = false
        } else {
            let scale = viewportChanged && fittedBeforeResize ? fit : min(max(oldScale, minScale), maximum)
            ink.setZoomScale(scale, animated: false)
            ink.contentSize = scaledPaperSize
            if viewportChanged {
                let desired = CGPoint(x: oldCenter.x * scale - bounds.width / 2,
                                      y: oldCenter.y * scale - bounds.height / 2)
                ink.contentOffset = CGPoint(x: min(max(0, desired.x), max(0, ink.contentSize.width - bounds.width)),
                                            y: min(max(0, desired.y), max(0, ink.contentSize.height - bounds.height)))
            }
        }
        previousViewport = bounds.size
        wasAtFitWidth = abs(ink.zoomScale - fit) < 0.005
    }

    private var scaledPaperSize: CGSize {
        CGSize(width: paperSize.width * ink.zoomScale, height: paperSize.height * ink.zoomScale)
    }

    private func synchronizePaper() {
        guard paperSize.width > 0 else { return }
        paper.transform = CGAffineTransform(scaleX: ink.zoomScale, y: ink.zoomScale)
        paper.frame.origin = CGPoint(x: -ink.contentOffset.x, y: -ink.contentOffset.y)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { synchronizePaper() }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        if !layingOut { wasAtFitWidth = abs(ink.zoomScale - bounds.width / controller.paperWidth) < 0.005 }
        synchronizePaper()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        controller.canvasViewDrawingDidChange(canvasView)
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        controller.canvasViewDidEndUsingTool(canvasView)
        setNeedsLayout()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard navigation === self.navigation else { return }
        let expectedDocument = document
        let expectedRevision = loadingRevision
        webView.evaluateJavaScript("Math.max(document.body.scrollHeight, document.body.offsetHeight)") { [weak self] value, error in
            guard let self, error == nil, self.document == expectedDocument,
                  self.controller.revision == expectedRevision,
                  let height = value as? NSNumber else { return }
            self.contentHeight = max(1, ceil(CGFloat(truncating: height)))
            self.controller.preparePaper(contentBottom: self.contentHeight + 20)
            self.setNeedsLayout()
        }
    }
}

private final class WorksheetGrid: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.setStrokeColor(UIColor(red: 0.91, green: 0.94, blue: 0.90, alpha: 1).cgColor)
        context.setLineWidth(0.6)
        for x in stride(from: CGFloat(0), through: bounds.width, by: 24) {
            context.move(to: CGPoint(x: x, y: 0)); context.addLine(to: CGPoint(x: x, y: bounds.height))
        }
        for y in stride(from: CGFloat(0), through: bounds.height, by: 24) {
            context.move(to: CGPoint(x: 0, y: y)); context.addLine(to: CGPoint(x: bounds.width, y: y))
        }
        context.strokePath()
    }
}
