import Foundation
import Combine
import CryptoKit
import CommonCrypto

struct Question: Decodable, Identifiable {
    let id: Int
    let category: String
    let html: String
    let plain: String
    let answer: LockedAnswer
}

struct LockedAnswer: Decodable {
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

    var current: Question? { questions.indices.contains(index) ? questions[index] : nil }
    var categories: [String] {
        questions.reduce(into: []) { if !$0.contains($1.category) { $0.append($1.category) } }
    }

    init() {
        completed = Set(UserDefaults.standard.array(forKey: "completed") as? [Int] ?? [])
        do {
            guard let url = Bundle.main.url(forResource: "questions", withExtension: "json") else {
                throw UnlockError.invalidData
            }
            questions = try JSONDecoder().decode([Question].self, from: Data(contentsOf: url))
            guard !questions.isEmpty else { throw UnlockError.invalidData }
            index = min(max(0, UserDefaults.standard.integer(forKey: "questionIndex")), questions.count - 1)
        } catch {
            loadError = "题库读取失败，请重新安装完整的应用。"
        }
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
