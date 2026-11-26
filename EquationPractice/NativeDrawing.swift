import SwiftUI
import PencilKit

@MainActor
final class DrawingController: NSObject, ObservableObject, PKCanvasViewDelegate {
    @Published var erasing = false
    @Published var color: UIColor = UIColor(red: 0.14, green: 0.25, blue: 0.26, alpha: 1)
    @Published var width: CGFloat = 3
    @Published var pencilOnly = false
    @Published var grid = true
    @Published var page = 0
    @Published var pageCount = 1
    @Published var saveError: String?

    weak var canvas: PKCanvasView?
    private var questionID = 1
    private var pendingSave: DispatchWorkItem?
    private var isLoading = false
    private var dirty = false

    private var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("EquationDrawings", isDirectory: true)
    }
    private var drawingURL: URL { directory.appendingPathComponent("q\(questionID)-p\(page).drawing") }

    func load(question id: Int) {
        flush()
        questionID = id
        page = 0
        pageCount = max(1, UserDefaults.standard.integer(forKey: "pages-\(id)"))
        loadPage()
    }

    func selectPage(_ newPage: Int) {
        guard newPage >= 0 && newPage < pageCount else { return }
        flush(); page = newPage; loadPage()
    }

    func addPage() {
        flush(); pageCount += 1
        UserDefaults.standard.set(pageCount, forKey: "pages-\(questionID)")
        page = pageCount - 1; loadPage()
    }

    func loadPage() {
        guard let canvas else { return }
        isLoading = true
        if let data = try? Data(contentsOf: drawingURL), let drawing = try? PKDrawing(data: data) {
            canvas.drawing = drawing
        } else {
            canvas.drawing = PKDrawing()
        }
        canvas.undoManager?.removeAllActions()
        canvas.setContentOffset(.zero, animated: false)
        isLoading = false; dirty = false
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoading else { return }
        dirty = true
        pendingSave?.cancel()
        // No disk writes while the pencil is moving. End-of-stroke saves are
        // debounced, and scene changes flush any remaining drawing immediately.
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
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
    func clear() { canvas?.drawing = PKDrawing(); dirty = true; flush() }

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

struct NativeDrawing: UIViewRepresentable {
    @ObservedObject var controller: DrawingController

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.delegate = controller
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.alwaysBounceVertical = false
        canvas.alwaysBounceHorizontal = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.minimumZoomScale = 1
        canvas.maximumZoomScale = 3
        canvas.contentSize = CGSize(width: 1600, height: 1600)
        controller.canvas = canvas
        controller.loadPage()
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        canvas.drawingPolicy = controller.pencilOnly ? .pencilOnly : .anyInput
        if controller.erasing {
            canvas.tool = PKEraserTool(.bitmap, width: 22)
        } else {
            canvas.tool = PKInkingTool(.pen, color: controller.color, width: controller.width)
        }
    }
}

struct PaperGrid: View {
    var body: some View {
        Canvas { context, size in
            var lines = Path()
            for x in stride(from: CGFloat(0), through: size.width, by: 24) {
                lines.move(to: CGPoint(x: x, y: 0)); lines.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: CGFloat(0), through: size.height, by: 24) {
                lines.move(to: CGPoint(x: 0, y: y)); lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(lines, with: .color(Color(red: 0.91, green: 0.94, blue: 0.9)), lineWidth: 0.6)
        }
        .allowsHitTesting(false)
    }
}
