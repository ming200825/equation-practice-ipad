import Foundation
import Combine
import CryptoKit
import CommonCrypto

struct Question: Codable, Identifiable {
    let id: Int
    let category: String
    let html: String
    let plain: String
    let answer: LockedAnswer
}

struct LockedAnswer: Codable {
    let salt: String
    let combined: String
    let iterations: Int

    func unlock(password: String) throws -> String {
        guard let saltData = Data(base64Encoded: salt),
              let sealedData = Data(base64Encoded: combined) else {
            throw UnlockError.invalidData
        }
        let passwordBytes = Array(password.utf8)
        var key = [UInt8](repeating: 0, count: 32)
        let status = passwordBytes.withUnsafeBytes { passwordBuffer in
            saltData.withUnsafeBytes { saltBuffer in
                key.withUnsafeMutableBytes { keyBuffer in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBuffer.baseAddress?.assumingMemoryBound(to: Int8.self),
                        passwordBytes.count,
                        saltBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        saltData.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(iterations),
                        keyBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self),
                        32
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw UnlockError.invalidData }
        let box = try AES.GCM.SealedBox(combined: sealedData)
        let clear = try AES.GCM.open(box, using: SymmetricKey(data: Data(key)))
        guard let html = String(data: clear, encoding: .utf8) else { throw UnlockError.invalidData }
        return html
    }
}

enum UnlockError: Error {
    case invalidData
}

@MainActor
final class QuestionStore: ObservableObject {
    @Published var questions: [Question] = []
    @Published var index: Int = 0
    @Published var completed: Set<Int>
    @Published var loadError: String?
    @Published private(set) var refreshing = false
    @Published private(set) var syncStatus = "更新题库"
    @Published private(set) var practiceIDs: [Int]?
    @Published private(set) var practiceTitle = "全部题目"
    private var libraryMetadata: [Int: LibraryMetadata] = [:]

    private let endpoint = URL(string: "https://www.vip-ai.cn/equation-practice/api/v1/questions")!
    private var snapshot: Data?
    private var cacheURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuestionCache/questions.json")
    }

    var current: Question? { questions.indices.contains(index) ? questions[index] : nil }
    var categories: [String] {
        questions.reduce(into: []) { if !$0.contains($1.category) { $0.append($1.category) } }
    }
    var practiceQuestions: [Question] {
        guard let ids = practiceIDs else { return questions }
        let indexed = Dictionary(uniqueKeysWithValues: questions.map { ($0.id, $0) })
        return ids.compactMap { indexed[$0] }
    }
    var practicePosition: Int { practiceQuestions.firstIndex { $0.id == current?.id } ?? 0 }
    var canGoPrevious: Bool { practicePosition > 0 }
    var canGoNext: Bool { practicePosition + 1 < practiceQuestions.count }

    func metadata(for question: Question) -> LibraryMetadata {
        libraryMetadata[question.id] ?? LibraryMetadata(id: question.id, topics: ["其他知识点"],
            models: [question.category.components(separatedBy: "：").last ?? question.category],
            source: "其他来源", sourceNumber: question.id)
    }
    var libraryTopics: [String] { uniqueMetadata(\.topics) }
    var libraryModels: [String] { uniqueMetadata(\.models) }
    var librarySources: [String] {
        questions.reduce(into: []) { result, q in
            let source = metadata(for: q).source
            if !result.contains(source) { result.append(source) }
        }
    }
    private func uniqueMetadata(_ key: KeyPath<LibraryMetadata, [String]>) -> [String] {
        questions.reduce(into: []) { result, q in
            for value in metadata(for: q)[keyPath: key] where !result.contains(value) { result.append(value) }
        }
    }
    func groupQuestions(_ axis: LibraryAxis, group: String) -> [Question] {
        questions.filter { q in
            let m = metadata(for: q)
            switch axis {
            case .topic: return m.topics.contains(group)
            case .model: return m.models.contains(group)
            case .source: return m.source == group
            }
        }
    }
    func filtered(_ filter: LibraryFilter) -> [Question] {
        let terms = filter.search.split(whereSeparator: \.isWhitespace).map(String.init)
        return questions.filter { q in
            let m = metadata(for: q)
            guard filter.topic == "全部" || m.topics.contains(filter.topic),
                  filter.model == "全部" || m.models.contains(filter.model),
                  filter.source == "全部" || m.source == filter.source,
                  filter.completion != "未完成" || !completed.contains(q.id),
                  filter.completion != "已完成" || completed.contains(q.id) else { return false }
            let text = "\(q.id) \(q.plain) \(m.topics.joined(separator: " ")) \(m.models.joined(separator: " ")) \(m.source)"
            return terms.allSatisfy { text.localizedStandardContains($0) }
        }
    }

    init() {
        completed = Set(UserDefaults.standard.array(forKey: "completed") as? [Int] ?? [])
        if let url = Bundle.main.url(forResource: "library-metadata", withExtension: "json"),
           let data = try? Data(contentsOf: url), let items = try? JSONDecoder().decode([LibraryMetadata].self, from: data) {
            libraryMetadata = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        do {
            guard let url = Bundle.main.url(forResource: "questions", withExtension: "json") else {
                throw UnlockError.invalidData
            }
            let bundled = try Data(contentsOf: url)
            if let cached = try? Data(contentsOf: cacheURL), let decoded = try? Self.decode(cached) {
                snapshot = cached; questions = decoded
            } else {
                snapshot = bundled; questions = try Self.decode(bundled)
            }
            index = min(max(0, UserDefaults.standard.integer(forKey: "questionIndex")), questions.count - 1)
            if let saved = UserDefaults.standard.array(forKey: "practiceQuestionIDs") as? [Int] {
                let available = Set(questions.map(\.id))
                let ids = saved.filter { available.contains($0) }
                if !ids.isEmpty, Set(ids).count == ids.count, ids.contains(current?.id ?? 0) {
                    practiceIDs = ids
                    practiceTitle = UserDefaults.standard.string(forKey: "practiceTitle") ?? "本组练习"
                }
            }
        } catch {
            loadError = "题库读取失败，请重新安装完整的应用。"
        }
    }

    private static func decode(_ data: Data) throws -> [Question] {
        guard data.count <= 16 * 1024 * 1024 else { throw UnlockError.invalidData }
        let decoded = try JSONDecoder().decode([Question].self, from: data)
        guard !decoded.isEmpty, Set(decoded.map(\.id)).count == decoded.count,
              decoded.allSatisfy({ $0.id > 0 && !$0.html.isEmpty && !$0.plain.isEmpty &&
                  !$0.category.isEmpty && (10000...2000000).contains($0.answer.iterations) &&
                  (Data(base64Encoded: $0.answer.salt)?.count ?? 0) >= 16 &&
                  (Data(base64Encoded: $0.answer.combined)?.count ?? 0) >= 29 }) else {
            throw UnlockError.invalidData
        }
        return decoded.sorted { $0.id < $1.id }
    }

    func refresh() async {
        guard !refreshing else { return }
        refreshing = true; syncStatus = "更新中"
        defer { refreshing = false }
        do {
            var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse, response.statusCode == 200,
                  response.url?.scheme == "https" else { throw UnlockError.invalidData }
            let updated = try Self.decode(data)
            if snapshot != data {
                let selectedID = current?.id
                try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: cacheURL, options: .atomic)
                questions = updated
                index = selectedID.flatMap { id in updated.firstIndex { $0.id == id } } ?? 0
                snapshot = data
                if let ids = practiceIDs {
                    let available = Set(updated.map(\.id))
                    let kept = ids.filter { available.contains($0) }
                    if kept.isEmpty || !kept.contains(current?.id ?? 0) {
                        clearPractice()
                    } else {
                        practiceIDs = kept
                        UserDefaults.standard.set(kept, forKey: "practiceQuestionIDs")
                    }
                }
                UserDefaults.standard.set(index, forKey: "questionIndex")
            }
            loadError = nil; syncStatus = "已更新"
        } catch {
            syncStatus = "离线题库"
            if questions.isEmpty { loadError = "题库暂时无法载入，请联网后重新打开。" }
        }
    }

    func go(toQuestionID id: Int) {
        if let selected = questions.firstIndex(where: { $0.id == id }) {
            if let ids = practiceIDs, !ids.contains(id) { clearPractice() }
            go(to: selected)
        }
    }

    func startPractice(ids: [Int], title: String, selectedID: Int? = nil, random: Bool = false) {
        let available = Set(questions.map(\.id))
        var seen = Set<Int>()
        var selected = ids.filter { available.contains($0) && seen.insert($0).inserted }
        guard !selected.isEmpty else { return }
        if random { selected.shuffle() }
        practiceIDs = selected; practiceTitle = title
        UserDefaults.standard.set(selected, forKey: "practiceQuestionIDs")
        UserDefaults.standard.set(title, forKey: "practiceTitle")
        go(toQuestionID: selectedID.flatMap { selected.contains($0) ? $0 : nil } ?? selected[0])
    }

    func clearPractice() {
        practiceIDs = nil; practiceTitle = "全部题目"
        UserDefaults.standard.removeObject(forKey: "practiceQuestionIDs")
        UserDefaults.standard.removeObject(forKey: "practiceTitle")
    }

    func moveInPractice(by offset: Int) {
        let items = practiceQuestions, position = practicePosition + offset
        guard items.indices.contains(position) else { return }
        go(toQuestionID: items[position].id)
    }

    func go(to newIndex: Int) {
        guard questions.indices.contains(newIndex) else { return }
        index = newIndex
        UserDefaults.standard.set(index, forKey: "questionIndex")
    }

    func setCompleted(_ done: Bool) {
        guard let id = current?.id else { return }
        if done { completed.insert(id) } else { completed.remove(id) }
        UserDefaults.standard.set(Array(completed), forKey: "completed")
    }
}
