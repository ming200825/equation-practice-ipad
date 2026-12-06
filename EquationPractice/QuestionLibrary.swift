import SwiftUI

struct LibraryMetadata: Codable, Equatable {
    let id: Int
    let topics: [String]
    let models: [String]
    let source: String
    let sourceNumber: Int
}

enum LibraryAxis: String, CaseIterable, Identifiable {
    case topic = "按知识点", model = "按类型", source = "按原卷"
    var id: String { rawValue }
}

struct LibraryFilter: Equatable {
    var topic = "全部"
    var model = "全部"
    var source = "全部"
    var completion = "全部"
    var search = ""
}

@MainActor
struct QuestionLibrary: View {
    @ObservedObject var store: QuestionStore
    @Environment(\.dismiss) private var dismiss
    @State private var axis = LibraryAxis.topic
    @State private var filter = LibraryFilter()
    private let green = Color(red: 0.09, green: 0.42, blue: 0.36)
    private var matches: [CatalogEntry] { store.filtered(filter) }
    private var selectedGroup: String {
        switch axis {
        case .topic: return filter.topic
        case .model: return filter.model
        case .source: return filter.source
        }
    }
    private var groups: [String] {
        switch axis {
        case .topic: return store.libraryTopics
        case .model: return store.libraryModels
        case .source: return store.librarySources
        }
    }
    private var title: String {
        let parts = [filter.topic, filter.model, filter.source].filter { $0 != "全部" }
        let name = parts.isEmpty ? "全部题目" : parts.joined(separator: " · ")
        return filter.search.isEmpty ? name : name + " · 搜索：" + filter.search
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    header
                    if geometry.size.width >= 850 {
                        HStack(spacing: 0) {
                            ScrollView { categoryCards }.frame(width: 320)
                            Divider()
                            results
                        }
                    } else {
                        ScrollView {
                            categoryCards
                            filterControls.padding(.horizontal, 20)
                            resultHeader.padding(.horizontal, 20)
                            questionRows
                        }
                        .scrollDismissesKeyboard(.interactively)
                    }
                    practiceButtons
                }
            }
            .background(Color(red: 0.96, green: 0.97, blue: 0.96))
            .navigationTitle("数学题库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("继续做题") { dismiss() }.accessibilityIdentifier("closeLibrary")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await store.refresh() } } label: {
                        Label(store.syncStatus, systemImage: "arrow.triangle.2.circlepath")
                    }.disabled(store.refreshing).accessibilityIdentifier("librarySync")
                }
            }
            .tint(green)
        }
        .accessibilityIdentifier("questionLibrary")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("选一类，专心练").font(.title2.bold())
                Spacer()
                Text("\(store.questions.count) 题 · 已完成 \(store.completed.intersection(Set(store.questions.map(\.id))).count) 题")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Picker("选题方式", selection: $axis) {
                ForEach(LibraryAxis.allCases) { item in Text(item.rawValue).tag(item) }
            }.pickerStyle(.segmented).accessibilityIdentifier("libraryAxis")
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索题目、知识点或类型", text: $filter.search)
                    .accessibilityIdentifier("librarySearch")
                if !filter.search.isEmpty {
                    Button { filter.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("清除搜索")
                }
            }.padding(11).background(.white, in: RoundedRectangle(cornerRadius: 12))
        }.padding(20)
    }

    private var categoryCards: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
            categoryCard("全部", ids: store.questions.map(\.id))
            ForEach(groups.filter { filter.search.isEmpty || $0.localizedStandardContains(filter.search) }, id: \.self) { group in
                categoryCard(group, ids: store.groupQuestions(axis, group: group).map(\.id))
            }
        }.padding(20)
    }

    private func categoryCard(_ name: String, ids: [Int]) -> some View {
        Button {
            switch axis {
            case .topic: filter.topic = name
            case .model: filter.model = name
            case .source: filter.source = name
            }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(name == "全部" ? "全部题目" : name).font(.headline).multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    if selectedGroup == name { Image(systemName: "checkmark.circle.fill") }
                }
                Text("\(ids.count) 题 · 已完成 \(ids.filter { store.completed.contains($0) }.count) 题")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(16).frame(maxWidth: .infinity, minHeight: 86, alignment: .leading)
                .background(selectedGroup == name ? green.opacity(0.09) : .white, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(selectedGroup == name ? green : .clear, lineWidth: 1.5))
        }.buttonStyle(.plain).accessibilityIdentifier("libraryGroup-\(name)")
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 12) {
            filterControls.padding(.horizontal, 20).padding(.top, 20)
            resultHeader.padding(.horizontal, 20)
            ScrollView { questionRows }.scrollDismissesKeyboard(.interactively)
        }
    }

    private var filterControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack { filterMenus }
            VStack(alignment: .leading) { filterMenus }
        }
        .font(.subheadline)
        .buttonStyle(.bordered)
    }

    @ViewBuilder private var filterMenus: some View {
        Menu {
            Picker("知识点", selection: $filter.topic) {
                Text("全部知识点").tag("全部")
                ForEach(store.libraryTopics, id: \.self) { Text($0).tag($0) }
            }
        } label: { Label(filter.topic == "全部" ? "知识点" : filter.topic, systemImage: "function") }
            .accessibilityIdentifier("libraryTopicFilter")
        Menu {
            Picker("题目类型", selection: $filter.model) {
                Text("全部类型").tag("全部")
                ForEach(store.libraryModels, id: \.self) { Text($0).tag($0) }
            }
        } label: { Label(filter.model == "全部" ? "类型" : filter.model, systemImage: "square.grid.2x2") }
            .accessibilityIdentifier("libraryModelFilter")
        Menu {
            Picker("完成状态", selection: $filter.completion) {
                ForEach(["全部", "未完成", "已完成"], id: \.self) { Text($0).tag($0) }
            }
        } label: { Label(filter.completion == "全部" ? "完成状态" : filter.completion, systemImage: "checkmark.circle") }
            .accessibilityIdentifier("libraryCompletionFilter")
        Button("重置筛选") { filter = LibraryFilter() }.accessibilityIdentifier("resetLibraryFilters")
    }

    private var resultHeader: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.headline)
            Text("找到 \(matches.count) 题").font(.subheadline).foregroundStyle(.secondary)
                .accessibilityIdentifier("libraryResultCount")
        }.padding(.vertical, 8)
    }

    private var questionRows: some View {
        LazyVStack(spacing: 10) {
            if matches.isEmpty {
                ContentUnavailableView("没有符合条件的题目", systemImage: "line.3.horizontal.decrease.circle",
                                       description: Text("试试减少筛选条件，或更新题库。"))
            }
            ForEach(matches) { question in
                let meta = store.metadata(for: question)
                Button { begin(at: question.id) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("第 \(question.id) 题").font(.headline)
                            Spacer()
                            if store.completed.contains(question.id) { Label("已完成", systemImage: "checkmark.circle.fill").font(.caption) }
                        }
                        Text(question.plain.replacingOccurrences(of: "\n", with: " "))
                            .font(.subheadline).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.leading)
                        Text(meta.topics.joined(separator: " · ") + "  /  " + meta.models.joined(separator: " · "))
                            .font(.caption).foregroundStyle(green)
                        Text("\(meta.source) · 原卷第 \(meta.sourceNumber) 题")
                            .font(.caption2).foregroundStyle(.secondary)
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white, in: RoundedRectangle(cornerRadius: 13))
                }.buttonStyle(.plain).accessibilityIdentifier("libraryQuestion-\(question.id)")
            }
        }.padding(.horizontal, 20).padding(.bottom, 20)
    }

    private var practiceButtons: some View {
        HStack {
            Text("\(matches.count) 题").font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Button("随机练习") { begin(random: true) }.buttonStyle(.bordered)
                .accessibilityIdentifier("startRandomPractice")
            Button("开始练习") { begin() }.buttonStyle(.borderedProminent)
                .accessibilityIdentifier("startLibraryPractice")
        }.controlSize(.large).padding(16).background(.white)
            .disabled(matches.isEmpty)
    }

    private func begin(at id: Int? = nil, random: Bool = false) {
        store.startPractice(ids: matches.map(\.id), title: title, selectedID: id, random: random)
        dismiss()
    }
}
