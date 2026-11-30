import SwiftUI
import PencilKit
import WebKit
import QuartzCore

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
    @Published private(set) var viewReset = UUID()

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
        supportDirectory.appendingPathComponent("EquationWorksheets/inline", isDirectory: true)
    }
    private var drawingURL: URL { directory.appendingPathComponent("q\(questionID)-p\(page).drawing") }
    private var pageCountKey: String {
        kind == .question ? "pages-\(questionID)" : "answer-pages-\(questionID)"
    }

    func load(question id: Int) {
        flush()
        questionID = id
        page = 0
        pageCount = max(1, UserDefaults.standard.integer(forKey: pageCountKey),
                        UserDefaults.standard.integer(forKey: "answer-pages-\(id)"))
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
        dirty = false
        pendingLegacy = nil
        if let data = try? Data(contentsOf: drawingURL), let saved = try? PKDrawing(data: data) {
            canvas.drawing = saved
        } else {
            // Upgrade copies both old papers into fixed regions of one paper.
            // Source drawings remain untouched, including pages not yet opened.
            let oldQuestion = supportDirectory.appendingPathComponent("EquationWorksheets/question/q\(questionID)-p\(page).drawing")
            let oldAnswer = supportDirectory.appendingPathComponent("EquationWorksheets/answer/q\(questionID)-p\(page).drawing")
            var strokes: [PKStroke] = []
            if let data = try? Data(contentsOf: oldQuestion), let saved = try? PKDrawing(data: data) {
                strokes += saved.transformed(using: CGAffineTransform(scaleX: 0.65, y: 0.65)).strokes
            } else {
                let legacyURL = supportDirectory.appendingPathComponent("EquationDrawings/q\(questionID)-p\(page).drawing")
                if let data = try? Data(contentsOf: legacyURL), let saved = try? PKDrawing(data: data) {
                    pendingLegacy = saved
                }
            }
            if let data = try? Data(contentsOf: oldAnswer), let saved = try? PKDrawing(data: data) {
                strokes += saved.transformed(using: CGAffineTransform(scaleX: 0.42, y: 0.42))
                    .transformed(using: CGAffineTransform(translationX: 670, y: 0)).strokes
            }
            canvas.drawing = PKDrawing(strokes: strokes)
            dirty = !strokes.isEmpty
        }
        canvas.undoManager?.removeAllActions()
        isLoading = false
        if dirty { flush() }
    }

    // Keep old files untouched; place their strokes below the new question once
    // WebKit has measured all text, tables and embedded images.
    func preparePaper(contentBottom: CGFloat) {
        guard let legacy = pendingLegacy, let canvas else { return }
        pendingLegacy = nil
        let oldWidth = max(1600, legacy.bounds.isNull ? 0 : legacy.bounds.maxX + 24)
        let scale = (650 - 26) / oldWidth
        isLoading = true
        let migrated = legacy
            .transformed(using: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(using: CGAffineTransform(translationX: 13, y: contentBottom + 24))
        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes + migrated.strokes)
        isLoading = false
        dirty = true
        flush()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard canvasView === canvas, !isLoading else { return }
        dirty = true
        pendingSave?.cancel()
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        guard canvasView === canvas else { return }
        scheduleSave()
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flush() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    func undo() { canvas?.undoManager?.undo(); scheduleSave() }
    func redo() { canvas?.undoManager?.redo(); scheduleSave() }
    func resetView() { viewReset = UUID() }
    func clear() {
        pendingLegacy = nil
        canvas?.drawing = PKDrawing()
        dirty = true
        flush()
    }

    func flush() {
        pendingSave?.cancel(); pendingSave = nil
        // Do not commit a half-migrated page before the old question ink has
        // been positioned below the typeset question. Old files stay intact.
        guard dirty, pendingLegacy == nil, let canvas else { return }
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
/// question paper follows its public zoomScale/contentOffset underneath the ink;
/// the transparent answer layer follows the same coordinates above the ink.
struct NativeWorksheet: UIViewRepresentable {
    @ObservedObject var controller: DrawingController
    let html: String
    let answerHTML: String?

    func makeUIView(context: Context) -> WorksheetView {
        WorksheetView(controller: controller)
    }

    func updateUIView(_ view: WorksheetView, context: Context) {
        view.configure(html: html, answerHTML: answerHTML)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: WorksheetView, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height,
              width.isFinite, height.isFinite else { return nil }
        // The native input surface fills the whole available worksheet, even
        // when a new question's typeset content occupies only a small corner.
        return CGSize(width: max(0, width), height: max(0, height))
    }
}

@MainActor
final class WorksheetView: UIView, PKCanvasViewDelegate, WKNavigationDelegate {
    private let controller: DrawingController
    private let paper = UIView()
    private let answerLayer = UIView()
    private let answerImages = UIView()
    private let grid = WorksheetGrid()
    private let web: WKWebView
    private let answerWeb: WKWebView
    private let ink = PKCanvasView()
    private var document = ""
    private var answerDocument = ""
    private var answerNavigation: WKNavigation?
    private var resetRevision: UUID?
    private var answerVisible = false
    private var sheetRevision: UUID?
    private var loadingRevision: UUID?
    private var navigation: WKNavigation?
    private var contentHeight: CGFloat = 1
    private var paperSize = CGSize.zero
    private var needsInitialScale = true
    private var previousViewport = CGSize.zero
    private var layingOut = false
    private var usingTool = false

    init(controller: DrawingController) {
        self.controller = controller
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        web = WKWebView(frame: .zero, configuration: config)
        let answerConfig = WKWebViewConfiguration()
        answerConfig.defaultWebpagePreferences.allowsContentJavaScript = false
        answerWeb = WKWebView(frame: .zero, configuration: answerConfig)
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
        answerWeb.isOpaque = false
        answerWeb.navigationDelegate = self
        answerWeb.backgroundColor = .clear
        answerWeb.scrollView.backgroundColor = .clear
        answerWeb.isUserInteractionEnabled = false
        answerWeb.scrollView.isScrollEnabled = false
        answerWeb.scrollView.contentInsetAdjustmentBehavior = .never
        answerWeb.allowsLinkPreview = false
        answerImages.isUserInteractionEnabled = false
        paper.addSubview(answerImages)

        ink.backgroundColor = .clear
        ink.isOpaque = false
        ink.isUserInteractionEnabled = true
        ink.isMultipleTouchEnabled = true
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
        // Only the typeset solution is above PencilKit. This transparent layer
        // never intercepts the pen, and hiding it leaves the grid and ink intact.
        answerLayer.backgroundColor = .clear
        answerLayer.isUserInteractionEnabled = false
        addSubview(answerLayer)
        answerLayer.addSubview(answerWeb)
        controller.attach(ink)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(html: String, answerHTML: String?) {
        ink.drawingPolicy = controller.pencilOnly ? .pencilOnly : .anyInput
        ink.panGestureRecognizer.minimumNumberOfTouches = 2
        if controller.erasing {
            ink.tool = PKEraserTool(.bitmap, width: 22)
        } else {
            ink.tool = PKInkingTool(.pen, color: controller.color, width: controller.width)
        }
        grid.isHidden = !controller.grid
        answerVisible = answerHTML != nil
        let newAnswer = answerHTML.map { HTMLView.document(html: $0, fontSize: 30, worksheet: true, foreground: true) } ?? ""
        if answerDocument != newAnswer {
            answerDocument = newAnswer
            answerImages.subviews.forEach { $0.removeFromSuperview() }
            answerNavigation = answerWeb.loadHTMLString(newAnswer, baseURL: nil)
        }
        answerWeb.isHidden = !answerVisible
        answerImages.isHidden = !answerVisible
        if resetRevision != controller.viewReset {
            resetRevision = controller.viewReset
            needsInitialScale = true
        }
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
            if !web.isLoading { controller.preparePaper(contentBottom: (contentHeight + 20) * 0.65) }
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 && bounds.height > 0, !layingOut else { return }
        layingOut = true
        defer { layingOut = false; synchronizePaper() }

        let viewportChanged = bounds.size != previousViewport
        if ink.frame != bounds { ink.frame = bounds }

        let fit = bounds.width / controller.paperWidth
        let resetting = needsInitialScale || viewportChanged
        let scale = resetting ? fit : ink.zoomScale
        let offset = resetting ? CGPoint.zero : ink.contentOffset
        // Grow the actual paper as well as PencilKit's input extent. The base
        // width used by Reset remains fixed, so existing ink never moves.
        paperSize = expandedPaperSize(scale: scale, offset: offset)
        paper.bounds = CGRect(origin: .zero, size: paperSize)
        answerLayer.bounds = paper.bounds
        grid.frame = paper.bounds
        answerImages.frame = paper.bounds
        web.transform = .identity
        web.frame = CGRect(x: 0, y: 0, width: 960, height: max(1, contentHeight))
        web.transform = CGAffineTransform(scaleX: 0.65, y: 0.65)
        web.frame.origin = CGPoint(x: 13, y: 13)
        answerWeb.transform = .identity
        answerWeb.frame = CGRect(x: 0, y: 0, width: 720, height: paperSize.height / 0.42 - 40)
        answerWeb.transform = CGAffineTransform(scaleX: 0.42, y: 0.42)
        answerWeb.frame.origin = CGPoint(x: 678.4, y: 8.4)

        let minScale = fit * 0.5
        if ink.minimumZoomScale != minScale { ink.minimumZoomScale = minScale }
        let maximum = max(3, fit * 4)
        if ink.maximumZoomScale != maximum { ink.maximumZoomScale = maximum }
        if resetting {
            // Rotation resets the viewport only; saved paper coordinates and
            // ink remain untouched. Refit on every transition layout pass so
            // the final orientation always starts at the paper's top left.
            // PKCanvasView receives logical paper dimensions before fitting.
            ink.setZoomScale(1, animated: false)
            ink.contentSize = paperSize
            ink.setZoomScale(fit, animated: false)
            ink.contentSize = scaledPaperSize
            ink.contentOffset = .zero
            needsInitialScale = false
        } else {
            ink.contentSize = scaledPaperSize
        }
        previousViewport = bounds.size
    }

    private var scaledPaperSize: CGSize {
        CGSize(width: paperSize.width * ink.zoomScale, height: paperSize.height * ink.zoomScale)
    }

    private func expandedPaperSize(scale: CGFloat, offset: CGPoint) -> CGSize {
        let scale = max(scale, 0.01)
        let right = (max(0, offset.x) + bounds.width) / scale
        let bottom = (max(0, offset.y) + bounds.height) / scale
        let inkBounds = ink.drawing.bounds
        let inkRight = inkBounds.isNull ? 0 : inkBounds.maxX + 80
        let inkBottom = inkBounds.isNull ? 0 : inkBounds.maxY + 80
        // A few spare grid cells allow panning to reveal more writable paper.
        // Snap growth to grid cells to avoid resizing on every scroll pixel.
        return CGSize(width: max(controller.paperWidth, paperSize.width, inkRight, ceil((right + 96) / 24) * 24),
                      height: max(6000, paperSize.height, contentHeight * 0.65 + 800, inkBottom,
                                  ceil((bottom + 96) / 24) * 24))
    }

    private func extendPaperToViewport() {
        guard !layingOut, paperSize.width > 0 else { return }
        let expanded = expandedPaperSize(scale: ink.zoomScale, offset: ink.contentOffset)
        guard expanded != paperSize else { return }
        layingOut = true
        paperSize = expanded
        paper.bounds.size = expanded
        answerLayer.bounds.size = expanded
        grid.frame = paper.bounds
        answerImages.frame = paper.bounds
        ink.contentSize = scaledPaperSize
        layingOut = false
        setNeedsLayout()
    }

    private func synchronizePaper() {
        guard paperSize.width > 0 else { return }
        for layer in [paper, answerLayer] {
            layer.transform = CGAffineTransform(scaleX: ink.zoomScale, y: ink.zoomScale)
            layer.frame.origin = CGPoint(x: -ink.contentOffset.x, y: -ink.contentOffset.y)
        }
        updateAccessibility()
    }

    private func updateAccessibility() {
        let percent = Int((ink.zoomScale / max(bounds.width / controller.paperWidth, 0.01) * 100).rounded())
        let position = abs(ink.contentOffset.x) < 0.5 && abs(ink.contentOffset.y) < 0.5 ? "纸张位于顶部" : "纸张已移动"
        ink.accessibilityValue = "\(answerVisible ? "答案已显示" : "答案已隐藏")，缩放 \(percent)%，\(position)，笔迹 \(ink.drawing.strokes.count) 笔"
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        extendPaperToViewport()
        synchronizePaper()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        if !layingOut {
            extendPaperToViewport()
            // Keep the native drawable extent in sync throughout zoom, rather
            // than updating only the visible HTML background.
            ink.contentSize = scaledPaperSize
        }
        synchronizePaper()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        finishViewportGesture()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { finishViewportGesture() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { finishViewportGesture() }

    private func finishViewportGesture() {
        extendPaperToViewport()
        ink.contentSize = scaledPaperSize
        // Clear a cancelled drawing recognizer after a two-finger gesture, so
        // the next capacitive-pen stroke starts a fresh native drawing gesture.
        if !usingTool {
            ink.drawingGestureRecognizer.isEnabled = false
            ink.drawingGestureRecognizer.isEnabled = true
        }
        ink.setNeedsLayout()
        ink.setNeedsDisplay()
        setNeedsLayout()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        controller.canvasViewDrawingDidChange(canvasView)
        updateAccessibility()
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { usingTool = true }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        usingTool = false
        controller.canvasViewDidEndUsingTool(canvasView)
        setNeedsLayout()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === answerWeb {
            guard navigation === answerNavigation, answerVisible else { return }
            restoreAnswerImages()
            return
        }
        guard navigation === self.navigation else { return }
        let expectedDocument = document
        let expectedRevision = loadingRevision
        webView.evaluateJavaScript("Math.max(document.body.scrollHeight, document.body.offsetHeight)") { [weak self] value, error in
            guard let self, error == nil, self.document == expectedDocument,
                  self.controller.revision == expectedRevision,
                  let height = value as? NSNumber else { return }
            self.contentHeight = max(1, ceil(CGFloat(truncating: height)))
            self.controller.preparePaper(contentBottom: (self.contentHeight + 20) * 0.65)
            self.setNeedsLayout()
        }
    }

    private func restoreAnswerImages() {
        let expected = answerDocument
        // Images retain their HTML layout boxes, but paint under the native ink
        // so answer diagrams can still be annotated while text stays on top.
        let script = "Array.from(document.images).map(i=>{const r=i.getBoundingClientRect();return {src:i.currentSrc||i.src,x:r.x,y:r.y,width:r.width,height:r.height}})"
        answerWeb.evaluateJavaScript(script) { [weak self] value, error in
            guard let self, error == nil, self.answerVisible, self.answerDocument == expected,
                  let images = value as? [[String: Any]] else { return }
            self.answerImages.subviews.forEach { $0.removeFromSuperview() }
            for item in images {
                guard let src = item["src"] as? String, src.hasPrefix("data:image/"),
                      let comma = src.firstIndex(of: ","),
                      let data = Data(base64Encoded: String(src[src.index(after: comma)...])),
                      let image = UIImage(data: data),
                      let x = item["x"] as? NSNumber, let y = item["y"] as? NSNumber,
                      let width = item["width"] as? NSNumber, let height = item["height"] as? NSNumber else { continue }
                let imageView = UIImageView(image: image)
                imageView.isAccessibilityElement = true
                imageView.accessibilityLabel = "答案配图"
                imageView.accessibilityIdentifier = "answerDiagram"
                imageView.frame = CGRect(x: 678.4 + CGFloat(truncating: x) * 0.42,
                                         y: 8.4 + CGFloat(truncating: y) * 0.42,
                                         width: CGFloat(truncating: width) * 0.42,
                                         height: CGFloat(truncating: height) * 0.42)
                self.answerImages.addSubview(imageView)
            }
        }
    }
}

private final class WorksheetGridLayer: CATiledLayer {
    override class func fadeDuration() -> CFTimeInterval { 0 }
}

private final class WorksheetGrid: UIView {
    override class var layerClass: AnyClass { WorksheetGridLayer.self }
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        if let tiled = layer as? CATiledLayer {
            tiled.tileSize = CGSize(width: 512, height: 512)
            tiled.levelsOfDetail = 3
            tiled.levelsOfDetailBias = 3
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.setStrokeColor(UIColor(red: 0.91, green: 0.94, blue: 0.90, alpha: 1).cgColor)
        context.setLineWidth(0.6)
        for x in stride(from: floor(rect.minX / 24) * 24, through: rect.maxX, by: 24) {
            context.move(to: CGPoint(x: x, y: rect.minY)); context.addLine(to: CGPoint(x: x, y: rect.maxY))
        }
        for y in stride(from: floor(rect.minY / 24) * 24, through: rect.maxY, by: 24) {
            context.move(to: CGPoint(x: rect.minX, y: y)); context.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        context.strokePath()
    }
}
