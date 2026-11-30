import Foundation

/// 扫描：把所有 App 的 Data 容器列出来，按规则算命中项
enum Scanner {

    static let dataRoot = "/var/mobile/Containers/Data/Application"
    static let bundleRoot = "/var/containers/Bundle/Application"
    static let metaName = ".com.apple.mobile_container_manager.metadata.plist"

    /// 有没有读到容器的权限（巨魔装了平台权限才有）
    static func hasAccess() -> Bool {
        FileManager.default.isReadableFile(atPath: dataRoot)
            && ((try? FileManager.default.contentsOfDirectory(atPath: dataRoot)) != nil)
    }

    private static func bundleTable() -> [String: (name: String, path: String)] {
        var table: [String: (String, String)] = [:]
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(atPath: bundleRoot) else { return table }

        for d in dirs {
            let uuidPath = bundleRoot + "/" + d
            var bundleId: String? = nil
            if let meta = NSDictionary(contentsOfFile: uuidPath + "/" + metaName) as? [String: Any],
               let bid = meta["MCMMetadataIdentifier"] as? String {
                bundleId = bid
            }
            guard let items = try? fm.contentsOfDirectory(atPath: uuidPath),
                  let appDir = items.first(where: { $0.hasSuffix(".app") }) else { continue }
            let appPath = uuidPath + "/" + appDir
            var display = (appDir as NSString).deletingPathExtension

            if let info = NSDictionary(contentsOfFile: appPath + "/Info.plist") as? [String: Any] {
                if bundleId == nil, let bid = info["CFBundleIdentifier"] as? String { bundleId = bid }
                if let n = info["CFBundleDisplayName"] as? String, !n.isEmpty { display = n }
                else if let n = info["CFBundleName"] as? String, !n.isEmpty { display = n }
            }
            if let bid = bundleId { table[bid] = (display, appPath) }
        }
        return table
    }

    static func listApps() -> [InstalledApp] {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(atPath: dataRoot) else { return [] }
        let table = bundleTable()
        var result: [InstalledApp] = []

        for d in dirs {
            let path = dataRoot + "/" + d
            var bundleId = d
            if let meta = NSDictionary(contentsOfFile: path + "/" + metaName) as? [String: Any],
               let bid = meta["MCMMetadataIdentifier"] as? String {
                bundleId = bid
            }
            if bundleId.hasPrefix("com.apple.") { continue }   // 系统 App 的数据一律不动
            let known = table[bundleId]
            var app = InstalledApp(id: bundleId,
                                   name: known?.name ?? bundleId,
                                   dataPath: path,
                                   bundlePath: known?.path)
            app.totalBytes = size(of: path)
            result.append(app)
        }
        return result.sorted { $0.totalBytes > $1.totalBytes }
    }

    static func size(of path: String) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let a = try? fm.attributesOfItem(atPath: path)
            return (a?[.size] as? NSNumber)?.int64Value ?? 0
        }
        var total: Int64 = 0
        if let e = fm.enumerator(atPath: path) {
            for case let rel as String in e {
                let full = path + "/" + rel
                if let a = try? fm.attributesOfItem(atPath: full),
                   let t = a[.type] as? FileAttributeType, t == .typeRegular,
                   let s = a[.size] as? NSNumber {
                    total += s.int64Value
                }
            }
        }
        return total
    }

    static func scan(app: InstalledApp, rules: [Rule]) -> [Hit] {
        let fm = FileManager.default
        let active = rules.filter { $0.enabled && !$0.pattern.isEmpty }
        var hits: [Hit] = []

        // 1) 整目录规则
        for r in active where r.kind == .directory {
            let target = app.dataPath + "/" + r.pattern
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: target, isDirectory: &isDir), isDir.boolValue else { continue }
            hits.append(Hit(url: URL(fileURLWithPath: target),
                            isDirectory: true,
                            size: size(of: target),
                            appId: app.id,
                            appName: app.name,
                            ruleName: r.name))
        }

        // 2) 文件名规则
        let fileRules = active.filter { $0.kind == .fileName }
        if !fileRules.isEmpty, let e = fm.enumerator(atPath: app.dataPath) {
            for case let rel as String in e {
                let fileName = (rel as NSString).lastPathComponent.lowercased()
                guard let rule = fileRules.first(where: { Glob.match($0.pattern.lowercased(), fileName) }) else { continue }
                let full = app.dataPath + "/" + rel
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: full, isDirectory: &isDir), !isDir.boolValue else { continue }
                hits.append(Hit(url: URL(fileURLWithPath: full),
                                isDirectory: false,
                                size: size(of: full),
                                appId: app.id,
                                appName: app.name,
                                ruleName: rule.name))
            }
        }
        return hits
    }
}
