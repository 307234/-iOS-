import Foundation

// MARK: - 规则

struct Rule: Identifiable, Codable, Hashable {
    enum Kind: String, Codable {
        case fileName      // 按文件名匹配（支持 * ? 通配）
        case directory     // 按相对路径清空整个目录
    }
    var id: String = UUID().uuidString
    var name: String
    var kind: Kind
    var pattern: String
    var enabled: Bool = true
}

enum RuleStore {
    private static let key = "cleanq.rules.v2"

    static var defaults: [Rule] {
        [
            Rule(name: "腾讯 tss 记录", kind: .fileName, pattern: "tss_*.dat"),
            Rule(name: "腾讯 tdm.db", kind: .fileName, pattern: "tdm.db"),
            Rule(name: "tersafe 更新包", kind: .fileName, pattern: "tersafe.update"),
            Rule(name: "sp_default.plist", kind: .fileName, pattern: "sp_default.plist"),
            Rule(name: "日志文件 *.log", kind: .fileName, pattern: "*.log"),
            Rule(name: "缓存 Library/Caches", kind: .directory, pattern: "Library/Caches"),
            Rule(name: "临时目录 tmp", kind: .directory, pattern: "tmp")
        ]
    }

    static func load() -> [Rule] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let rules = try? JSONDecoder().decode([Rule].self, from: data),
              !rules.isEmpty else { return defaults }
        return rules
    }

    static func save(_ rules: [Rule]) {
        // . 开头目录规则单独校验，避免用户填出 "../" 这种
        let safe = rules.filter { !$0.pattern.contains("..") }
        if let data = try? JSONEncoder().encode(safe) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// MARK: - 数据模型

struct InstalledApp: Identifiable, Hashable {
    let id: String            // bundle id
    var name: String
    var dataPath: String
    var bundlePath: String?
    var totalBytes: Int64 = 0
    var hitCount: Int = 0
    var hitBytes: Int64 = 0
}

struct Hit: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let isDirectory: Bool
    let size: Int64
    let appId: String
    let appName: String
    let ruleName: String
}

// MARK: - 通配符

enum Glob {
    static func match(_ pattern: String, _ text: String) -> Bool {
        let p = Array(pattern)
        let t = Array(text)
        if p.isEmpty { return t.isEmpty }
        var dp = Array(repeating: Array(repeating: false, count: t.count + 1), count: p.count + 1)
        dp[0][0] = true
        var i = 1
        while i <= p.count {
            if p[i - 1] == "*" { dp[i][0] = dp[i - 1][0] }
            i += 1
        }
        i = 1
        while i <= p.count {
            var j = 1
            while j <= t.count {
                let pc = p[i - 1]
                if pc == "*" {
                    dp[i][j] = dp[i - 1][j] || dp[i][j - 1]
                } else if pc == "?" || pc == t[j - 1] {
                    dp[i][j] = dp[i - 1][j - 1]
                }
                j += 1
            }
            i += 1
        }
        return dp[p.count][t.count]
    }
}

// MARK: - 字节格式化

func byteText(_ bytes: Int64) -> String {
    let f = ByteCountFormatter()
    f.countStyle = .file
    f.allowedUnits = [.useKB, .useMB, .useGB]
    return f.string(fromByteCount: bytes)
}
