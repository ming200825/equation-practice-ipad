import SwiftUI
import UIKit

@MainActor
struct PracticeView: View {
    @StateObject private var store = QuestionStore()
    @StateObject private var drawing = DrawingController()
    @StateObject private var answerDrawing = DrawingController(kind: .answer)
    @Environment(\.scenePhase) private var scenePhase
    @State private var fullscreen = true
    @State private var showAnswer = false
    @State private var answerHTML: String?
    @State private var password = ""
    @State private var passwordError = ""
    @State private var unlocking = false
    @State private var unlockAttempt = UUID()
    @State private var clearTarget: DrawingController?
    @State private var copied = false

    private let green = Color(red: 0.09, green: 0.42, blue: 0.36)
    private let background = Color(red: 0.96, green: 0.96, blue: 0.94)

    var body: some View {
        GeometryReader { geometry in
            if let question = store.current {
                VStack(spacing: fullscreen ? 0 : 7) {
                    if !fullscreen { navigation(question) }
                    HStack(alignment: .top, spacing: fullscreen ? 1 : 10) {
                        VStack(spacing: 0) {
                            drawingToolbar(drawing)
                            NativeWorksheet(controller: drawing, html: question.html)
                                .clipped()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            pageControls(drawing)
                        }
                        .background(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if showAnswer {
                            answerPanel
                                .frame(width: max(300, min(460, geometry.size.width * 0.42)))
                                .frame(maxHeight: .infinity)
                        }
                    }
                    footer(question)
                }
                .padding(fullscreen ? 0 : 10)
            } else {
                ContentUnavailableView("题库暂不可用", systemImage: "exclamationmark.triangle", description: Text(store.loadError ?? "正在载入题目"))
            }
        }
        .background(background)
        .tint(green)
        .statusBarHidden(fullscreen)
        .persistentSystemOverlays(fullscreen ? .hidden : .automatic)
        .onAppear {
            drawing.load(question: store.current?.id ?? 1)
            answerDrawing.load(question: store.current?.id ?? 1)
        }
        .onChange(of: store.index) { _, _ in
            resetAnswer(); showAnswer = false; copied = false; clearTarget = nil
            drawing.load(question: store.current?.id ?? 1)
            answerDrawing.load(question: store.current?.id ?? 1)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { drawing.flush(); answerDrawing.flush() }
        }
        .onDisappear { drawing.flush(); answerDrawing.flush() }
        .overlay {
            if let target = clearTarget {
                ZStack {
                    Color.black.opacity(0.24).ignoresSafeArea()
                    VStack(spacing: 18) {
                        Text("清空这张\(target.kind == .question ? "题目" : "答案")批注纸？").font(.headline)
                        Text("只清除本页笔迹，题目、解析和其他页都会保留。")
                            .font(.subheadline).foregroundStyle(.secondary)
                        HStack(spacing: 24) {
                            Button("取消") { clearTarget = nil }.buttonStyle(.bordered)
                            Button("清空笔迹", role: .destructive) { target.clear(); clearTarget = nil }
                                .buttonStyle(.borderedProminent).tint(.red)
                        }
                    }
                    .padding(24).frame(maxWidth: 390)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
                    .padding(20)
                }
            }
        }
    }

    private func navigation(_ question: Question) -> some View {
        HStack {
            Label("方程练习室", systemImage: "function").font(.headline)
            Text(question.category).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text("\(store.completed.count) / \(store.questions.count) 已完成").font(.caption)
        }.frame(height: 34)
    }

    private func drawingToolbar(_ controller: DrawingController) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                Button { controller.erasing = false } label: {
                    Image(systemName: "pencil.tip").foregroundStyle(controller.erasing ? .secondary : green)
                }.accessibilityLabel("画笔")
                Button { controller.erasing = true } label: {
                    Image(systemName: "eraser.fill").foregroundStyle(controller.erasing ? green : .secondary)
                }.accessibilityLabel("橡皮擦")
                ForEach(0..<3, id: \.self) { i in
                    let color: UIColor = [UIColor.darkGray, .systemBlue, .systemRed][i]
                    Button { controller.color = color; controller.erasing = false } label: {
                        Circle().fill(Color(uiColor: color)).frame(width: 17, height: 17)
                            .padding(3).overlay(Circle().stroke(controller.color.isEqual(color) ? green : .clear))
                    }.accessibilityLabel(["墨色", "蓝色", "红色"][i])
                }
                Menu {
                    Button("细") { controller.width = 1.8 }
                    Button("中") { controller.width = 3 }
                    Button("粗") { controller.width = 5 }
                } label: { Image(systemName: "lineweight") }.accessibilityLabel("笔画粗细")
                Button { controller.undo() } label: { Image(systemName: "arrow.uturn.backward") }.accessibilityLabel("撤销")
                Button { controller.redo() } label: { Image(systemName: "arrow.uturn.forward") }.accessibilityLabel("重做")
                Menu {
                    Button { controller.grid.toggle() } label: {
                        Label(controller.grid ? "隐藏方格" : "显示方格", systemImage: "square.grid.3x3")
                    }
                    Button { controller.pencilOnly.toggle() } label: {
                        Label(controller.pencilOnly ? "改用电容笔 / 手指" : "改用仅 Apple Pencil", systemImage: "hand.draw")
                    }
                    Button(role: .destructive) { clearTarget = controller } label: {
                        Label("清空本页笔迹", systemImage: "trash")
                    }
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("纸张选项")
                if controller.kind == .question {
                    Button {
                        if let question = store.current {
                            UIPasteboard.general.string = question.category + " · 第 \(question.id) 题\n\n" + question.plain
                            copied = true
                        }
                    } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc") }
                        .accessibilityLabel(copied ? "已复制" : "复制题目")
                    Button { fullscreen.toggle() } label: {
                        Image(systemName: fullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    }.accessibilityLabel(fullscreen ? "退出全屏" : "全屏做题")
                }
            }
            .padding(.horizontal, 12)
            .font(.system(size: 16)).frame(height: 44)
            .buttonStyle(.borderless)
        }
        .background(.white)
    }

    private func pageControls(_ controller: DrawingController) -> some View {
        HStack(spacing: 10) {
            Button { controller.selectPage(controller.page - 1) } label: { Image(systemName: "chevron.left") }
                .disabled(controller.page == 0).accessibilityLabel("上一张纸")
            Text("\(controller.kind == .question ? "题目" : "答案")纸 \(controller.page + 1)/\(controller.pageCount)")
            Button { controller.selectPage(controller.page + 1) } label: { Image(systemName: "chevron.right") }
                .disabled(controller.page + 1 == controller.pageCount).accessibilityLabel("下一张纸")
            Spacer(minLength: 0)
            if let error = controller.saveError { Text(error).foregroundStyle(.red) }
            Button { controller.addPage() } label: { Image(systemName: "plus.square") }.accessibilityLabel("增加批注纸")
        }
        .font(.system(size: 11)).padding(.horizontal, 12).frame(height: 28)
    }

    private func footer(_ question: Question) -> some View {
        HStack(spacing: 16) {
            Button { store.go(to: store.index - 1) } label: { Image(systemName: "chevron.left") }
                .disabled(store.index == 0).accessibilityLabel("上一题")
            Menu {
                ForEach(store.categories, id: \.self) { category in
                    Menu(category) {
                        ForEach(store.questions.filter { $0.category == category }) { q in
                            Button("第 \(q.id) 题") { store.go(to: q.id - 1) }
                        }
                    }
                }
            } label: {
                Text("第 \(question.id) 题 / \(store.questions.count)").monospacedDigit()
            }.accessibilityIdentifier("questionPicker")
            Button { store.go(to: store.index + 1) } label: { Image(systemName: "chevron.right") }
                .disabled(store.index + 1 == store.questions.count).accessibilityLabel("下一题")
            Button { store.setCompleted(!store.completed.contains(question.id)) } label: {
                Image(systemName: store.completed.contains(question.id) ? "checkmark.square.fill" : "square")
            }.accessibilityLabel("本题完成")
            Spacer(minLength: 0)
            Text("双指移动 / 缩放").font(.system(size: 10)).foregroundStyle(.secondary)
            Button(showAnswer ? "收起答案" : "查看答案") {
                resetAnswer(); showAnswer.toggle()
            }
            .accessibilityIdentifier("toggleAnswer")
            .buttonStyle(.borderedProminent)
        }
        .font(.system(size: 13)).padding(.horizontal, 12).frame(height: 42)
        .background(.white)
    }

    private var answerPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let html = answerHTML {
                drawingToolbar(answerDrawing)
                NativeWorksheet(controller: answerDrawing, html: html)
                    .clipped()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                pageControls(answerDrawing)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Text("答案与解析批注纸").font(.headline)
                    Text("输入密码，解锁这一题的答案。解锁后可在解析文字和图片上直接批注。")
                        .font(.caption).foregroundStyle(.secondary)
                    SecureField("查看密码", text: $password)
                        .accessibilityIdentifier("answerPassword")
                        .keyboardType(.numberPad).textContentType(.none)
                        .textFieldStyle(.roundedBorder).onSubmit(unlock)
                    if !passwordError.isEmpty { Text(passwordError).font(.caption).foregroundStyle(.red) }
                    Button(unlocking ? "正在解锁…" : "解锁本题答案", action: unlock)
                        .accessibilityIdentifier("unlockAnswer")
                        .buttonStyle(.borderedProminent).disabled(unlocking || password.isEmpty)
                    Text("切换题目后会重新锁定。\n题目纸和答案纸分别保存笔迹。")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }.padding(16)
            }
        }
        .background(.white)
    }

    private func resetAnswer() {
        answerDrawing.flush()
        unlockAttempt = UUID(); answerHTML = nil; password = ""; passwordError = ""; unlocking = false
    }

    private func unlock() {
        guard let question = store.current, !unlocking else { return }
        let attempt = UUID(), entered = password, locked = question.answer
        unlockAttempt = attempt; unlocking = true; passwordError = ""
        Task {
            do {
                let html = try await Task.detached(priority: .userInitiated) {
                    try locked.unlock(password: entered)
                }.value
                guard unlockAttempt == attempt else { return }
                answerHTML = html; password = ""; unlocking = false
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            } catch {
                guard unlockAttempt == attempt else { return }
                passwordError = "密码不正确，请重新输入。"; password = ""; unlocking = false
            }
        }
    }
}
