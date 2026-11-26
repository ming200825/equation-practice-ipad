import SwiftUI
import UIKit

@MainActor
struct PracticeView: View {
    @StateObject private var store = QuestionStore()
    @StateObject private var drawing = DrawingController()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showAnswer = false
    @State private var answerHTML: String?
    @State private var password = ""
    @State private var passwordError = ""
    @State private var unlocking = false
    @State private var unlockAttempt = UUID()
    @State private var confirmClear = false
    @State private var copied = false

    private let green = Color(red: 0.09, green: 0.42, blue: 0.36)
    private let background = Color(red: 0.96, green: 0.96, blue: 0.94)

    var body: some View {
        GeometryReader { geometry in
            if let question = store.current {
                VStack(spacing: 7) {
                    navigation(question)
                    HStack(alignment: .top, spacing: 10) {
                        VStack(spacing: 8) {
                            questionCard(question)
                                .frame(height: max(125, min(220, geometry.size.height * 0.29)))
                            drawingCard(question)
                            footer
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if showAnswer {
                            answerPanel
                                .frame(width: max(230, min(310, geometry.size.width * 0.31)))
                                .frame(maxHeight: .infinity)
                        }
                    }
                }
                .padding(10)
            } else {
                ContentUnavailableView("题库暂不可用", systemImage: "exclamationmark.triangle", description: Text(store.loadError ?? "正在载入题目"))
            }
        }
        .background(background)
        .tint(green)
        .onAppear { drawing.load(question: store.current?.id ?? 1) }
        .onChange(of: store.index) { _, _ in
            drawing.load(question: store.current?.id ?? 1)
            resetAnswer(); showAnswer = false; copied = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { drawing.flush() }
        }
        .confirmationDialog("清空当前答题纸？其他页和其他题会保留。", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清空当前页", role: .destructive) { drawing.clear() }
        }
    }

    private func navigation(_ question: Question) -> some View {
        HStack(spacing: 14) {
            Label("方程练习室", systemImage: "function")
                .font(.system(size: 15, weight: .semibold))
            Picker("类型", selection: Binding(get: { question.category }, set: { category in
                if let index = store.questions.firstIndex(where: { $0.category == category }) { store.go(to: index) }
            })) {
                ForEach(store.categories, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
            Menu {
                ForEach(store.categories, id: \.self) { category in
                    Menu(category) {
                        ForEach(store.questions.filter { $0.category == category }) { q in
                            Button("第 \(q.id) 题") { store.go(to: q.id - 1) }
                        }
                    }
                }
            } label: {
                Label("第 \(question.id) 题", systemImage: "chevron.down")
            }
            Spacer(minLength: 4)
            Text("\(store.completed.count) / \(store.questions.count) 已完成")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(height: 38)
        .font(.system(size: 13))
    }

    private func questionCard(_ question: Question) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(question.category).font(.caption).foregroundStyle(green)
                Spacer()
                Button {
                    UIPasteboard.general.string = question.category + " · 第 \(question.id) 题\n\n" + question.plain
                    copied = true
                } label: {
                    Label(copied ? "已复制" : "复制题目", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .font(.caption)
            }
            .frame(height: 28)
            HTMLView(html: question.html)
        }
        .padding(10)
        .background(.white, in: RoundedRectangle(cornerRadius: 10))
    }

    private func drawingCard(_ question: Question) -> some View {
        VStack(spacing: 5) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 13) {
                    Text("解题过程").font(.caption.bold())
                    Button { drawing.erasing = false } label: {
                        Image(systemName: "pencil.tip").foregroundStyle(drawing.erasing ? .secondary : green)
                    }.accessibilityLabel("画笔")
                    Button { drawing.erasing = true } label: {
                        Image(systemName: "eraser.fill").foregroundStyle(drawing.erasing ? green : .secondary)
                    }.accessibilityLabel("橡皮擦")
                    ForEach(0..<3, id: \.self) { i in
                        let color: UIColor = [UIColor.darkGray, .systemBlue, .systemRed][i]
                        Button { drawing.color = color; drawing.erasing = false } label: {
                            Circle().fill(Color(uiColor: color)).frame(width: 17, height: 17)
                                .padding(3).overlay(Circle().stroke(drawing.color.isEqual(color) ? green : .clear))
                        }.accessibilityLabel(["墨色", "蓝色", "红色"][i])
                    }
                    Menu {
                        Button("细") { drawing.width = 1.8 }
                        Button("中") { drawing.width = 3 }
                        Button("粗") { drawing.width = 5 }
                    } label: { Image(systemName: "lineweight") }.accessibilityLabel("笔画粗细")
                    Button { drawing.undo() } label: { Image(systemName: "arrow.uturn.backward") }.accessibilityLabel("撤销")
                    Button { drawing.redo() } label: { Image(systemName: "arrow.uturn.forward") }.accessibilityLabel("重做")
                    Button { confirmClear = true } label: { Image(systemName: "trash") }.accessibilityLabel("清空当前页")
                    Button { drawing.pencilOnly.toggle() } label: {
                        Label(drawing.pencilOnly ? "仅 Pencil" : "电容笔 / 手指", systemImage: drawing.pencilOnly ? "pencil.tip.crop.circle" : "hand.draw")
                    }
                    Button { drawing.grid.toggle() } label: { Image(systemName: drawing.grid ? "square.grid.3x3.fill" : "square.grid.3x3") }.accessibilityLabel("方格纸")
                    Button { store.setCompleted(!store.completed.contains(question.id)) } label: {
                        Label("本题完成", systemImage: store.completed.contains(question.id) ? "checkmark.square.fill" : "square")
                    }
                }
                .font(.system(size: 13))
                .frame(height: 38)
                .buttonStyle(.borderless)
            }
            ZStack {
                Color.white
                if drawing.grid { PaperGrid() }
                NativeDrawing(controller: drawing)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.gray.opacity(0.2)))
            HStack(spacing: 12) {
                Button { drawing.selectPage(drawing.page - 1) } label: { Image(systemName: "chevron.left") }.disabled(drawing.page == 0)
                Text("答题纸 \(drawing.page + 1) / \(drawing.pageCount)")
                Button { drawing.selectPage(drawing.page + 1) } label: { Image(systemName: "chevron.right") }.disabled(drawing.page + 1 == drawing.pageCount)
                Spacer()
                if let error = drawing.saveError { Text(error).foregroundStyle(.red) }
                Button { drawing.addPage() } label: { Label("答题纸", systemImage: "plus") }
            }
            .font(.caption)
            .frame(height: 28)
        }
        .padding(.horizontal, 10).padding(.bottom, 5)
        .background(.white, in: RoundedRectangle(cornerRadius: 10))
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Button("← 上一题") { store.go(to: store.index - 1) }.disabled(store.index == 0)
            Text("\(store.index + 1) / \(store.questions.count)").font(.caption).foregroundStyle(.secondary)
            Button("下一题 →") { store.go(to: store.index + 1) }.disabled(store.index + 1 == store.questions.count)
            Spacer()
            Button(showAnswer ? "收起答案" : "查看本题答案") {
                resetAnswer(); showAnswer.toggle()
            }.buttonStyle(.borderedProminent)
        }
        .font(.system(size: 13))
        .frame(height: 42)
    }

    private var answerPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("本题答案与解析").font(.headline)
                Spacer()
                Button { resetAnswer(); showAnswer = false } label: { Image(systemName: "xmark") }.accessibilityLabel("收起答案")
            }
            .frame(height: 30)
            if let html = answerHTML {
                HTMLView(html: html, fontSize: 15)
                Button("重新锁定") { resetAnswer() }.font(.caption)
            } else {
                Text("输入密码，解锁这一题的答案。").font(.caption).foregroundStyle(.secondary)
                SecureField("查看密码", text: $password)
                    .keyboardType(.numberPad).textContentType(.none)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(unlock)
                if !passwordError.isEmpty { Text(passwordError).font(.caption).foregroundStyle(.red) }
                Button(unlocking ? "正在解锁…" : "解锁本题答案", action: unlock)
                    .buttonStyle(.borderedProminent).disabled(unlocking || password.isEmpty)
                Text("切换题目后会重新锁定。\n左侧可以继续书写。")
                    .font(.caption).foregroundStyle(.secondary).padding(.top, 12)
                Spacer()
            }
        }
        .padding(14)
        .background(.white, in: RoundedRectangle(cornerRadius: 10))
    }

    private func resetAnswer() {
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
            } catch {
                guard unlockAttempt == attempt else { return }
                passwordError = "密码不正确，请重新输入。"; password = ""; unlocking = false
            }
        }
    }
}
