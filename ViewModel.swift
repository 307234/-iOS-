import Foundation
import SwiftUI

final class ViewModel: ObservableObject {
    @Published var apps: [InstalledApp] = []
    @Published var hits: [Hit] = []
    @Published var rules: [Rule] = RuleStore.load()
    @Published var excluded: Set<String> = []
    @Published var scanning = false
    @Published var busy = false
    @Published var status = "点“扫描”开始"
    @Published var hasAccess = false
    @Published var logs: [String] = []
    /// 搜索关键字：匹配 App 显示名或 Bundle ID
    @Published var searchText: String = ""

    var totalHitBytes: Int64 { hits.reduce(0) { $0 + $1.size } }
    var targets: [Hit] { hits.filter { !excluded.contains($0.appId) } }
    var targetBytes: Int64 { targets.reduce(0) { $0 + $1.size } }

    /// 列表里实际展示的 App（搜索过滤后）
    var filteredApps: [InstalledApp] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return apps }
        return apps.filter {
            $0.name.lowercased().contains(q) || $0.id.lowercased().contains(q)
        }
    }

    /// 搜索命中的 App 里，有多少个是勾选（会清理）的
    var filteredSelectedCount: Int {
        filteredApps.filter { !excluded.contains($0.id) }.count
    }

    var selectedAppCount: Int { apps.count - excluded.count }

    init() {
        hasAccess = Scanner.hasAccess()
    }

    func log(_ line: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        logs.append("[" + f.string(from: Date()) + "] " + line)
        if logs.count > 400 { logs.removeFirst(logs.count - 400) }
    }

    func scan() {
        guard !scanning else { return }
        scanning = true
        status = "扫描中…"
        let rulesSnapshot = rules

        DispatchQueue.global(qos: .userInitiated).async {
            let accessible = Scanner.hasAccess()
            var list = accessible ? Scanner.listApps() : []
            var allHits: [Hit] = []
            for i in list.indices {
                let h = Scanner.scan(app: list[i], rules: rulesSnapshot)
                list[i].hitCount = h.count
                list[i].hitBytes = h.reduce(0) { $0 + $1.size }
                allHits.append(contentsOf: h)
            }
            DispatchQueue.main.async {
                self.hasAccess = accessible
                self.apps = list
                self.hits = allHits
                self.scanning = false
                if accessible {
                    self.status = "扫到 \(list.count) 个 App，命中 \(allHits.count) 项"
                    self.log("扫描完成：\(list.count) 个 App，命中 \(allHits.count) 项，共 \(byteText(allHits.reduce(0) { $0 + $1.size }))")
                } else {
                    self.status = "读不到 App 数据目录"
                    self.log("读取 /var/mobile/Containers/Data/Application 失败：权限不足")
                }
            }
        }
    }

    func clean(backup: Bool) {
        guard !busy && !scanning else { return }
        let list = targets
        guard !list.isEmpty else {
            status = "没有勾选可清理的内容"
            return
        }
        busy = true
        status = "清理中…"
        log("开始清理 \(list.count) 项，备份：" + (backup ? "开" : "关"))

        DispatchQueue.global(qos: .userInitiated).async {
            let r = Cleaner.clean(list, backup: backup) { line in
                DispatchQueue.main.async { self.logs.append(line); self.trim() }
            }
            DispatchQueue.main.async {
                self.busy = false
                self.status = "释放 \(byteText(r.freed))" + (r.failed > 0 ? "，\(r.failed) 项失败" : "")
                self.log(self.status)
                if let b = r.backupDir { self.log("备份在 " + b) }
                self.scan()
            }
        }
    }

    /// 只备份，不删除。适合“先存一份再决定删不删”
    func backupOnly() {
        guard !busy && !scanning else { return }
        let list = targets
        guard !list.isEmpty else {
            status = "没有勾选可备份的内容"
            return
        }
        busy = true
        status = "备份中…"
        log("开始备份 \(list.count) 项（不删除）")

        DispatchQueue.global(qos: .userInitiated).async {
            let r = Cleaner.backupOnly(list) { line in
                DispatchQueue.main.async { self.logs.append(line); self.trim() }
            }
            DispatchQueue.main.async {
                self.busy = false
                self.status = "已备份 \(r.count) 项 · \(byteText(r.bytes))"
                    + (r.skipped > 0 ? "，跳过 \(r.skipped) 项（超过 32MB 或不存在）" : "")
                self.log(self.status)
                if let b = r.dir { self.log("备份位置 " + b) }
            }
        }
    }

    private func trim() {
        if logs.count > 400 { logs.removeFirst(logs.count - 400) }
    }

    func saveRules() {
        RuleStore.save(rules)
        log("规则已保存，共 \(rules.count) 条")
    }

    func resetRules() {
        rules = RuleStore.defaults
        RuleStore.save(rules)
    }

    func toggle(_ appId: String) {
        if excluded.contains(appId) { excluded.remove(appId) } else { excluded.insert(appId) }
    }

    /// 全选（包括搜索过滤后的，都算进选中范围）
    func selectAll() {
        excluded.removeAll()
    }

    /// 全部取消勾选
    func selectNone() {
        excluded = Set(apps.map { $0.id })
    }

    /// 只勾选搜索结果里的这些 App，其余全部取消
    func selectOnlyFiltered() {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            selectAll()
            return
        }
        let keep = Set(filteredApps.map { $0.id })
        excluded = Set(apps.map { $0.id }).subtracting(keep)
    }
}
