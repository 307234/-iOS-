import SwiftUI

private enum PendingAlert: String, Identifiable {
    case clean, backup
    var id: String { rawValue }
}

struct ContentView: View {
    @StateObject private var vm = ViewModel()
    @State private var showRules = false
    @State private var pendingAlert: PendingAlert?
    @State private var backupOn = true

    private var searching: Bool {
        !vm.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack {
                        Text("状态")
                        Spacer()
                        Text(vm.status)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("待清理")
                        Spacer()
                        Text("\(vm.targets.count) 项 · \(byteText(vm.targetBytes))")
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("勾选 App")
                        Spacer()
                        Text("\(vm.selectedAppCount) / \(vm.apps.count)")
                            .foregroundColor(.secondary)
                    }
                    Toggle("删前备份（文件 App → 我的 iPhone → CleanQ-Backup）", isOn: $backupOn)
                }

                if !vm.hasAccess && !vm.scanning {
                    Section {
                        Text("读不到 App 数据目录。请用 TrollStore（巨魔）安装本 App，并确认 TrollStore 版本支持平台权限。")
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }

                Section(header:
                    HStack {
                        Text(searching
                             ? "搜索结果 \(vm.filteredApps.count)/\(vm.apps.count) · 勾选 \(vm.filteredSelectedCount)"
                             : "App 列表（绿勾 = 会清理，点一下切换）")
                        Spacer()
                        if searching {
                            Button("只选这些") { vm.selectOnlyFiltered() }
                                .font(.caption)
                        }
                    }
                ) {
                    if vm.apps.isEmpty {
                        Text(vm.scanning ? "扫描中…" : "还没有数据，先点下面的“扫描”")
                            .foregroundColor(.secondary)
                    } else if vm.filteredApps.isEmpty {
                        Text("没有匹配「\(vm.searchText)」的 App")
                            .foregroundColor(.secondary)
                    }
                    ForEach(vm.filteredApps) { app in
                        AppRow(app: app, off: vm.excluded.contains(app.id))
                            .contentShape(Rectangle())
                            .onTapGesture { vm.toggle(app.id) }
                    }
                }

                Section(header: Text("日志")) {
                    if vm.logs.isEmpty {
                        Text("暂无").foregroundColor(.secondary)
                    }
                    ForEach(Array(vm.logs.suffix(60).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("清理助手")
            .searchable(text: $vm.searchText,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "搜 App 名称或 Bundle ID")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            vm.scan()
                        } label: {
                            Label("重新扫描", systemImage: "arrow.clockwise")
                        }
                        Divider()
                        Button {
                            vm.selectAll()
                        } label: {
                            Label("全选所有 App", systemImage: "checkmark.circle")
                        }
                        Button {
                            vm.selectNone()
                        } label: {
                            Label("全部取消勾选", systemImage: "circle")
                        }
                        if searching {
                            Button {
                                vm.selectOnlyFiltered()
                            } label: {
                                Label("只勾选搜索结果", systemImage: "line.3.horizontal.decrease.circle")
                            }
                        }
                        Divider()
                        Button {
                            pendingAlert = .backup
                        } label: {
                            Label("仅备份选中项（不删除）", systemImage: "externaldrive.badge.checkmark")
                        }
                        .disabled(vm.busy || vm.scanning || vm.targets.isEmpty)
                        Divider()
                        Button {
                            showRules = true
                        } label: {
                            Label("清理规则", systemImage: "slider.horizontal.3")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button {
                        vm.scan()
                    } label: {
                        Label("扫描", systemImage: "magnifyingglass")
                    }
                    .disabled(vm.scanning || vm.busy)

                    Spacer()

                    Button {
                        pendingAlert = .clean
                    } label: {
                        Label("清理 \(byteText(vm.targetBytes))", systemImage: "trash")
                    }
                    .disabled(vm.busy || vm.scanning || vm.targets.isEmpty)
                }
            }
            .sheet(isPresented: $showRules) {
                RulesView(vm: vm)
            }
            .alert(item: $pendingAlert) { kind in
                switch kind {
                case .clean:
                    return Alert(
                        title: Text("确认清理"),
                        message: Text("将删除 \(vm.targets.count) 项，约 \(byteText(vm.targetBytes))。"
                                      + (backupOn ? "\n删前会备份小文件。" : "\n未开启备份，删了无法恢复。")),
                        primaryButton: .destructive(Text("删")) {
                            vm.clean(backup: backupOn)
                        },
                        secondaryButton: .cancel(Text("取消")))
                case .backup:
                    return Alert(
                        title: Text("仅备份，不删除"),
                        message: Text("会把选中的 \(vm.targets.count) 项（约 \(byteText(vm.targetBytes))）复制到「文件」App → 我的 iPhone → CleanQ-Backup，单个文件超过 32MB 的会跳过。原文件不动。"),
                        primaryButton: .default(Text("开始备份")) {
                            vm.backupOnly()
                        },
                        secondaryButton: .cancel(Text("取消")))
                }
            }
            .onAppear {
                if vm.apps.isEmpty { vm.scan() }
            }
        }
    }
}

struct AppRow: View {
    let app: InstalledApp
    let off: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: off ? "circle" : "checkmark.circle.fill")
                .foregroundColor(off ? .gray : .green)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.body).lineLimit(1)
                Text(app.id).font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(byteText(app.totalBytes)).font(.footnote)
                Text(app.hitCount > 0 ? "命中 \(app.hitCount) 项 · \(byteText(app.hitBytes))" : "无命中")
                    .font(.system(size: 10))
                    .foregroundColor(app.hitCount > 0 ? .orange : .secondary)
            }
        }
        .opacity(off ? 0.45 : 1)
    }
}

struct RulesView: View {
    @ObservedObject var vm: ViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var newPattern = ""

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("匹配规则（文件名支持 * 和 ?）")) {
                    ForEach($vm.rules) { $rule in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.name)
                                Text(rule.kind == .fileName ? "文件名 " + rule.pattern : "目录 " + rule.pattern)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: $rule.enabled).labelsHidden()
                        }
                    }
                    .onDelete { idx in
                        vm.rules.remove(atOffsets: idx)
                    }
                }

                Section(header: Text("新增文件名规则")) {
                    TextField("说明，比如 某游戏缓存", text: $newName)
                    TextField("文件名，比如 *.tmp", text: $newPattern)
                    Button("添加") {
                        guard !newPattern.isEmpty else { return }
                        vm.rules.append(Rule(name: newName.isEmpty ? newPattern : newName,
                                             kind: .fileName,
                                             pattern: newPattern))
                        newName = ""
                        newPattern = ""
                    }
                }

                Section {
                    Button("恢复默认规则") { vm.resetRules() }
                        .foregroundColor(.blue)
                }
            }
            .navigationTitle("规则")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("恢复默认") { vm.resetRules() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        vm.saveRules()
                        dismiss()
                    }
                }
            }
        }
    }
}
