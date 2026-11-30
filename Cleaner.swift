import Foundation

/// 清理 / 备份：删前可选备份，删完统计释放空间
enum Cleaner {

    /// 备份根目录：优先放 /var/mobile/Media（"文件"App 的"我的 iPhone 上"里能直接看到）
    /// 万一不可写，退回 App 自己的 Documents
    static var backupRoot: String {
        let media = "/var/mobile/Media/CleanQ-Backup"
        if (try? FileManager.default.createDirectory(atPath: media,
                                                     withIntermediateDirectories: true)) != nil {
            return media
        }
        let doc = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first
            ?? "/var/mobile/Documents"
        return doc + "/CleanQ-Backup"
    }
    /// 单个文件超过这个大小就不备份（防止备份本身把空间吃满）
    static let backupLimit: Int64 = 32 * 1024 * 1024

    struct Result {
        var freed: Int64 = 0
        var failed: Int = 0
        var backupDir: String? = nil
    }

    struct BackupResult {
        var count: Int = 0
        var bytes: Int64 = 0
        var skipped: Int = 0
        var dir: String? = nil
    }

    /// 新建一个带时间戳的备份目录
    static func makeBackupDir() -> String? {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: backupRoot, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        let dir = backupRoot + "/" + f.string(from: Date())
        do {
            try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
            return dir
        } catch {
            return nil
        }
    }

    /// 把一个 hit 复制到备份目录，返回是否真的复制了
    @discardableResult
    static func backupItem(_ hit: Hit, into dir: String) -> Bool {
        let fm = FileManager.default
        let path = hit.url.path
        guard hit.size <= backupLimit, hit.size > 0, fm.fileExists(atPath: path) else { return false }
        let rel = path.replacingOccurrences(
            of: "/var/mobile/Containers/Data/Application/", with: "")
        let dest = dir + "/" + rel
        try? fm.createDirectory(atPath: (dest as NSString).deletingLastPathComponent,
                               withIntermediateDirectories: true)
        if fm.fileExists(atPath: dest) { return true }
        do {
            try fm.copyItem(atPath: path, toPath: dest)
            return true
        } catch {
            return false
        }
    }

    static func clean(_ hits: [Hit],
                      backup: Bool,
                      onLine: @escaping (String) -> Void) -> Result {
        let fm = FileManager.default
        var result = Result()

        if backup {
            result.backupDir = makeBackupDir()
        }

        for hit in hits {
            let path = hit.url.path

            if let bdir = result.backupDir {
                if backupItem(hit, into: bdir) {
                    onLine("已备份 " + path)
                }
            }

            do {
                try fm.removeItem(atPath: path)
                result.freed += hit.size
                onLine("已删 " + path)
            } catch {
                result.failed += 1
                onLine("失败 " + path + " → " + error.localizedDescription)
            }
        }
        return result
    }

    /// 只备份，不删除任何东西
    static func backupOnly(_ hits: [Hit],
                           onLine: @escaping (String) -> Void) -> BackupResult {
        var result = BackupResult()
        guard let dir = makeBackupDir() else {
            onLine("备份目录创建失败，检查 Documents 是否可写")
            return result
        }
        result.dir = dir

        for hit in hits {
            if backupItem(hit, into: dir) {
                result.count += 1
                result.bytes += hit.size
                onLine("已备份 " + hit.url.path)
            } else {
                result.skipped += 1
                onLine("跳过 " + hit.url.path
                       + (hit.size > backupLimit ? "（超过 32MB）" : "（文件不存在）"))
            }
        }
        return result
    }
}
