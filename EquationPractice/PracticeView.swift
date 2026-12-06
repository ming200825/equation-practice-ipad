import SwiftUI
import UIKit

private struct SidebarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(maxWidth: .infinity, minHeight: 36)
            .contentShape(Rectangle())
            .background(configuration.isPressed ? Color.gray.opacity(0.12) : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .opacity(isEnabled ? 1 : 0.35)
    }
}

@MainActor
struct PracticeView: View {
    @StateObject private var store = QuestionStore()
    @StateObject private var drawing = DrawingController()
    @Environment(\.scenePhase) private var scenePhase
    @State private var fullscreen = true
    @State private var showAnswer = false
    @State private var showPassword = false
    @State private var answerHTML: String?
    @State private var password = ""
    @State private var passwordError = ""
    @State private var unlocking = false
    @State private var unlockAttempt = UUID()
    @State private var showClearConfirmation = false
    @State private var copied = false
    @State private var showLibrary = false
    @State private var drawingLoaded = false

    private let green = Color(red: 0.09, green: 0.42, blue: 0.36)
    private let background = Color(red: 0.96, green: 0.96, blue: 0.94)

    var body: some View {
        GeometryReader { geometry in
            if let question = store.current {
                VStack(spacing: fullscreen ? 0 : 7) {
                    if !fullscreen { navigation(question) }
                    HStack(spacing: 0) {
                        drawingToolbar(drawing)
                        VStack(spacing: 0) {
                            NativeWorksheet(controller: drawing, html: store.currentContent?.html ?? "<p>正在载入题目…</p>", answerHTML: answerHTML)
                                .id(drawing.revision)
                                .clipped()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .overlay(alignment: .bottom) {
                                paperControls(question)
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, max(20, geometry.safeAreaInsets.bottom + 8))
                            }
                            .overlay(alignment: .top) {
                                if let error = drawing.saveError {
                                    Text(error).font(.caption).foregroundStyle(.red)
                                        .padding(8).background(.white)
                                }
                            }
                            .overlay(alignment: .topTrailing) {
                                if let error = store.contentError {
                                    Button { Task { await store.loadCurrent() } } label: {
                                        Label(error + " 点击重试", systemImage: "arrow.clockwise")
                                    }.font(.caption).padding(10).background(.regularMaterial, in: Capsule())
                                        .accessibilityIdentifier("retryQuestion")
                                } else if store.loadingCurrent {
                                    ProgressView("载入题目").padding(10).background(.regularMaterial, in: Capsule())
                                }
                            }
                        }
                    }
                    .background(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(fullscreen ? 0 : 10)
            } else {
                ContentUnavailableView("题库暂不可用", systemImage: "exclamationmark.triangle", description: Text(store.loadError ?? "正在载入题目"))
            }
        }
        .background(background)
        .ignoresSafeArea(.container, edges: fullscreen ? .bottom : [])
        .ignoresSafeArea(.keyboard)
        .tint(green)
        .fullScreenCover(isPresented: $showLibrary) { QuestionLibrary(store: store) }
        .statusBarHidden(fullscreen)
        .persistentSystemOverlays(fullscreen ? .hidden : .automatic)
        .onAppear {
            guard !drawingLoaded else { return }
            drawingLoaded = true
            drawing.load(question: store.current?.id ?? 1)
        }
        .onChange(of: store.current?.id) { _, _ in
            resetAnswer(); showAnswer = false; showPassword = false; copied = false; showClearConfirmation = false
            drawing.load(question: store.current?.id ?? 1)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { drawing.flush() }
        }
        .onDisappear { drawing.flush() }
        .task { await store.refresh() }
        .task(id: store.current?.id) { await store.loadCurrent() }
        .onChange(of: store.currentContent?.html) { _, _ in
            resetAnswer(); showAnswer = false; showPassword = false
        }
    }

    private func navigation(_ question: CatalogEntry) -> some View {
        HStack {
            Label("方程练习室", systemImage: "function").font(.headline)
            Text(question.category).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text("\(store.completed.count) / \(store.questions.count) 已完成").font(.caption)
        }.frame(height: 34)
    }

    private func drawingToolbar(_ controller: DrawingController) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 3) {
                Button { drawing.flush(); showLibrary = true } label: {
                    toolIcon("books.vertical", caption: "题库")
                }.accessibilityLabel("分类题库").accessibilityIdentifier("openLibrary")
                Button { controller.erasing = false } label: {
                    Image(systemName: "pencil.tip").foregroundStyle(controller.erasing ? .secondary : green)
                }.accessibilityLabel("画笔")
                Button { controller.erasing = true } label: {
                    Image(systemName: "eraser.fill").foregroundStyle(controller.erasing ? green : .secondary)
                }.accessibilityLabel("橡皮擦")
                colorControls(controller)
                widthControls(controller)
                Button { controller.undo() } label: { toolIcon("arrow.uturn.backward", caption: "撤销") }.accessibilityLabel("撤销")
                Button { controller.redo() } label: { toolIcon("arrow.uturn.forward", caption: "重做") }.accessibilityLabel("重做")
                Button { controller.resetView() } label: { toolIcon("arrow.counterclockwise.circle", caption: "复位") }
                    .accessibilityLabel("重置视图").accessibilityIdentifier("resetView")
                Button(role: .destructive) { showClearConfirmation = true } label: {
                    toolIcon("trash", caption: "清空").foregroundStyle(.red)
                }.accessibilityLabel("清空本页笔迹").accessibilityIdentifier("clearPage")
                    .popover(isPresented: $showClearConfirmation, attachmentAnchor: .rect(.bounds), arrowEdge: .leading) {
                        clearConfirmation(controller)
                            .presentationCompactAdaptation(.popover)
                    }
                Button { controller.grid.toggle() } label: {
                    toolIcon("square.grid.3x3", caption: "方格")
                        .foregroundStyle(controller.grid ? green : .secondary)
                }.accessibilityLabel(controller.grid ? "隐藏方格" : "显示方格")
                    .accessibilityIdentifier("toggleGrid")
                Button { controller.pencilOnly.toggle() } label: {
                    toolIcon(controller.pencilOnly ? "pencil.and.outline" : "hand.draw", caption: controller.pencilOnly ? "Pencil" : "触控")
                }.accessibilityLabel(controller.pencilOnly ? "改用电容笔或手指" : "改用仅 Apple Pencil")
                    .accessibilityIdentifier("inputMode")
                if controller.kind == .question {
                    Button {
                        if let question = store.current {
                            UIPasteboard.general.string = question.category + " · 第 \(question.id) 题\n\n" + question.plain
                            copied = true
                        }
                    } label: { toolIcon(copied ? "checkmark" : "doc.on.doc", caption: copied ? "已复制" : "复制") }
                        .accessibilityLabel(copied ? "已复制" : "复制题目")
                    Button { Task { await store.refresh() } } label: {
                        toolIcon("arrow.triangle.2.circlepath", caption: store.syncStatus)
                    }.accessibilityLabel("更新题库").accessibilityIdentifier("questionSync")
                        .accessibilityValue(store.syncStatus).disabled(store.refreshing)
                    Button { fullscreen.toggle() } label: {
                        toolIcon(fullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", caption: "全屏")
                    }.accessibilityLabel(fullscreen ? "退出全屏" : "全屏做题")
                }
                Button {
                    if let id = store.current?.id { store.setCompleted(!store.completed.contains(id)) }
                } label: {
                    toolIcon(store.completed.contains(store.current?.id ?? 0) ? "checkmark.square.fill" : "square", caption: "完成")
                }.accessibilityLabel("本题完成")
                HStack(spacing: 0) {
                    Button { controller.selectPage(controller.page - 1) } label: { Image(systemName: "chevron.left") }
                        .disabled(controller.page == 0).accessibilityLabel("上一张纸")
                    Button { controller.selectPage(controller.page + 1) } label: { Image(systemName: "chevron.right") }
                        .disabled(controller.page + 1 == controller.pageCount).accessibilityLabel("下一张纸")
                }
                Text("纸 \(controller.page + 1)/\(controller.pageCount)").font(.system(size: 10)).monospacedDigit()
                Button { controller.addPage() } label: { toolIcon("plus.square", caption: "加纸") }
                    .accessibilityLabel("增加批注纸")
            }
            .padding(.vertical, 6).padding(.horizontal, 4)
            .font(.system(size: 18)).frame(width: 76)
            .buttonStyle(SidebarButtonStyle())
        }
        .frame(width: 76)
        .background(.white)
    }

    private func toolIcon(_ name: String, caption: String) -> some View {
        VStack(spacing: 1) {
            Image(systemName: name)
            Text(caption).font(.system(size: 9))
        }
    }

    private func colorControls(_ controller: DrawingController) -> some View {
        HStack(spacing: 1) {
            ForEach(0..<3, id: \.self) { i in
                let color: UIColor = [UIColor.darkGray, .systemBlue, .systemRed][i]
                Button { controller.color = color; controller.erasing = false } label: {
                    Circle().fill(Color(uiColor: color)).frame(width: 16, height: 16)
                        .padding(3).overlay(Circle().stroke(controller.color.isEqual(color) ? green : .clear))
                        .frame(width: 22, height: 28).contentShape(Rectangle())
                }.accessibilityLabel(["墨色", "蓝色", "红色"][i])
            }
        }.buttonStyle(.plain)
    }

    private func widthControls(_ controller: DrawingController) -> some View {
        HStack(spacing: 1) {
            ForEach(0..<3, id: \.self) { i in
                let width: CGFloat = [1.8, 3, 5][i]
                Button { controller.width = width } label: {
                    Circle().fill(green).frame(width: CGFloat(3 + i * 3), height: CGFloat(3 + i * 3))
                        .frame(width: 22, height: 28)
                        .background(controller.width == width ? green.opacity(0.12) : .clear,
                                    in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                }.accessibilityLabel(["细笔", "中笔", "粗笔"][i])
            }
        }
        .buttonStyle(.plain)
    }

    private func paperControls(_ question: CatalogEntry) -> some View {
        // Only the individual controls have backgrounds. The gaps in this
        // overlay pass touches through to the full-height paper underneath.
        HStack(spacing: 10) {
            Button { store.moveInPractice(by: -1) } label: {
                Label("上一题", systemImage: "chevron.left").font(.system(size: 16, weight: .semibold))
                    .frame(minWidth: 86, minHeight: 30)
            }.buttonStyle(.bordered).controlSize(.large)
                .disabled(!store.canGoPrevious).accessibilityLabel("上一题")
            Button { drawing.flush(); showLibrary = true } label: {
                VStack(spacing: 2) {
                    if store.practiceIDs != nil {
                        Text("本组 \(store.practicePosition + 1) / \(store.practiceQuestions.count)").monospacedDigit()
                        Text("第 \(question.id) 题 · \(store.practiceTitle)").font(.system(size: 9)).lineLimit(1).frame(maxWidth: 180)
                    } else {
                        Text("第 \(question.id) 题 / \(store.questions.count)").monospacedDigit()
                    }
                }.padding(.horizontal, 10).padding(.vertical, 9)
                    .background(.regularMaterial, in: Capsule())
            }.accessibilityIdentifier("questionPicker")
                .accessibilityValue("第 \(question.id) 题，本组 \(store.practicePosition + 1) / \(store.practiceQuestions.count)")
            Button { store.moveInPractice(by: 1) } label: {
                HStack { Text("下一题"); Image(systemName: "chevron.right") }
                    .font(.system(size: 16, weight: .semibold)).frame(minWidth: 86, minHeight: 30)
            }.buttonStyle(.bordered).controlSize(.large)
                .disabled(!store.canGoNext).accessibilityLabel("下一题")
            Spacer(minLength: 0)
            Text("双指移动 / 缩放").font(.system(size: 10)).foregroundStyle(.secondary)
                .allowsHitTesting(false)
            Button(showAnswer ? "收起答案" : "查看答案") {
                resetAnswer()
                if showAnswer { showAnswer = false } else { showPassword = true }
            }
            .accessibilityIdentifier("toggleAnswer")
            .disabled(store.currentContent == nil)
            .buttonStyle(.borderedProminent)
            .popover(isPresented: $showPassword, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                answerPasswordPrompt
                    .presentationCompactAdaptation(.popover)
                    .onDisappear {
                        if answerHTML == nil { resetAnswer() }
                    }
            }
        }
        .font(.system(size: 13))
        .buttonBorderShape(.capsule)
    }

    private var answerPasswordPrompt: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("查看本题答案").font(.headline)
            Text("输入密码后，答案会显示在同一张纸的右侧。")
                .font(.caption).foregroundStyle(.secondary)
            SecureField("查看密码", text: $password)
                .accessibilityIdentifier("answerPassword")
                .keyboardType(.numberPad).textContentType(.none)
                .textFieldStyle(.roundedBorder).onSubmit(unlock)
            if !passwordError.isEmpty { Text(passwordError).font(.caption).foregroundStyle(.red) }
            Button(unlocking ? "正在解锁…" : "解锁本题答案", action: unlock)
                .accessibilityIdentifier("unlockAnswer")
                .buttonStyle(.borderedProminent).disabled(unlocking || password.isEmpty)
            Text("右侧底稿始终可以书写，显示和隐藏答案不会移动笔迹。")
                .font(.caption).foregroundStyle(.secondary)
            Button("取消") { resetAnswer(); showPassword = false }
                .accessibilityIdentifier("cancelPassword")
                .frame(maxWidth: .infinity)
        }.padding(22).frame(width: 340)
            .tint(green)
    }

    private func clearConfirmation(_ controller: DrawingController) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("清空本页笔迹？").font(.headline)
            Text("清除本页全部笔迹（含右侧底稿），题目、解析和其他页保留。")
                .font(.subheadline).foregroundStyle(.secondary)
            HStack {
                Button("取消") { showClearConfirmation = false }
                    .buttonStyle(.bordered).accessibilityIdentifier("cancelClear")
                Spacer()
                Button("清空笔迹", role: .destructive) {
                    controller.clear(); showClearConfirmation = false
                }.buttonStyle(.borderedProminent).tint(.red)
                    .accessibilityIdentifier("confirmClear")
            }
        }.padding(22).frame(width: 320).tint(green)
    }

    private func resetAnswer() {
        drawing.flush()
        unlockAttempt = UUID(); answerHTML = nil; password = ""; passwordError = ""; unlocking = false
    }

    private func unlock() {
        guard let question = store.currentContent, !unlocking else { return }
        let attempt = UUID(), entered = password, locked = question.answer
        unlockAttempt = attempt; unlocking = true; passwordError = ""
        Task {
            do {
                let html = try await Task.detached(priority: .userInitiated) {
                    try locked.unlock(password: entered)
                }.value
                guard unlockAttempt == attempt else { return }
                answerHTML = html; showAnswer = true; showPassword = false; password = ""; unlocking = false
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            } catch {
                guard unlockAttempt == attempt else { return }
                passwordError = "密码不正确，请重新输入。"; password = ""; unlocking = false
            }
        }
    }
}
