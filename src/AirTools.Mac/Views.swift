import SwiftUI

private final class MainViewState: ObservableObject {
    @Published var editing: QuickCommand?
    @Published var preview: ClipboardEntry?
    @Published var confirmingClear = false
}

struct MainView: View {
    @ObservedObject var app: AirToolsApp
    @FocusState private var searchFocused: Bool
    @StateObject private var state = MainViewState()

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 172)
            Divider()
            VStack(alignment: .leading, spacing: 15) {
                header
                if app.page != .settings { search }
                switch app.page {
                case .history: history
                case .commands: commands
                case .settings: settings
                }
                if !app.status.isEmpty {
                    Text(app.status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .onReceive(app.$page) { page in searchFocused = page != .settings }
        .sheet(item: $state.editing) { command in
            CommandEditor(command: command, save: app.saveCommand)
        }
        .sheet(item: $state.preview) { entry in
            if case .image(let data, _) = entry.content, let picture = NSImage(data: data) {
                VStack(alignment: .trailing, spacing: 12) {
                    Image(nsImage: picture).resizable().scaledToFit()
                        .frame(maxWidth: 630, maxHeight: 430)
                    Button("关闭") { state.preview = nil }.keyboardShortcut(.cancelAction)
                }
                .padding(18)
            }
        }
        .confirmationDialog("清除未置顶的剪切板记录？", isPresented: $state.confirmingClear, titleVisibility: .visible) {
            Button("清除未置顶记录", role: .destructive, action: app.clearHistory)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                if let icon = NSApp.applicationIconImage {
                    Image(nsImage: icon).resizable().scaledToFit().frame(width: 31, height: 31)
                }
                Text("AirTools").font(.system(size: 20, weight: .semibold))
            }
            .padding(.bottom, 17)
            ForEach(Page.allCases) { page in
                sidebarButton(page.rawValue, icon: page.icon, active: app.page == page) { app.switchPage(page) }
            }
            Divider().padding(.vertical, 6)
            sidebarButton("晾衣架", icon: "square.stack", active: app.rackVisible, action: app.toggleRack)
            sidebarButton("资源监控", icon: "waveform.path", active: app.monitorVisible, action: app.toggleMonitor)
            Spacer()
            Label(app.paused ? "记录已暂停" : "正在记录剪切板", systemImage: app.paused ? "pause.circle.fill" : "circle.fill")
                .font(.caption).foregroundStyle(app.paused ? Color.orange : .secondary)
        }
        .padding(.horizontal, 13)
        .padding(.top, 38)
        .padding(.bottom, 18)
        .frame(maxHeight: .infinity)
        .background(.regularMaterial)
    }

    private func sidebarButton(_ title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: active ? .semibold : .regular))
                .padding(.horizontal, 8).padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(active ? Color.accentColor : .primary)
                .background(active ? Color.accentColor.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        HStack {
            Text(app.page.rawValue).font(.system(size: 28, weight: .semibold))
            Spacer()
            if app.page == .history {
                Button { app.paused.toggle() } label: {
                    Label(app.paused ? "恢复记录" : "暂停记录", systemImage: app.paused ? "play" : "pause")
                }
                Menu {
                    Button("清除未置顶记录…", role: .destructive) { state.confirmingClear = true }
                } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("剪切板历史操作") }
                .menuStyle(.borderlessButton).fixedSize()
            } else if app.page == .commands {
                Button { state.editing = QuickCommand() } label: { Label("新建命令", systemImage: "plus") }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(app.page == .history ? "搜索剪切板" : "按名称或别名搜索", text: $app.query)
                .textFieldStyle(.plain).focused($searchFocused)
                .onSubmit {
                    if app.page == .history, let first = app.visibleHistory.first { app.copy(first, paste: false) }
                    if app.page == .commands, let first = app.visibleCommands.first { app.runCommand(first) }
                }
            if !app.query.isEmpty {
                Button { app.query = "" } label: { Image(systemName: "xmark.circle.fill").accessibilityLabel("清除搜索") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
    }

    @ViewBuilder private var history: some View {
        if app.visibleHistory.isEmpty {
            empty(icon: "clipboard", title: app.query.isEmpty ? "还没有剪切板记录" : "没有匹配的记录",
                  note: app.query.isEmpty ? "在任意应用复制文字、图片或文件后，记录会出现在这里。" : "试试其他关键词。")
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(app.visibleHistory) { entry in
                        HStack(spacing: 10) {
                            entryIcon(entry)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.content.title).lineLimit(2)
                                Text(entry.date, style: .relative).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 6)
                            if case .image = entry.content {
                                Button("预览") { state.preview = entry }
                            }
                            Button("复制") { app.copy(entry, paste: false) }
                            Button("粘贴") { app.copy(entry, paste: true) }
                            Button { app.togglePin(entry) } label: {
                                Image(systemName: entry.pinned ? "pin.fill" : "pin")
                            }
                            .help(entry.pinned ? "取消置顶" : "置顶")
                        }
                        .buttonStyle(.borderless)
                        .padding(10)
                        .contextMenu {
                            Button(entry.pinned ? "取消置顶" : "置顶") { app.togglePin(entry) }
                            Button("删除", role: .destructive) { app.delete(entry) }
                        }
                        Divider().padding(.leading, 43)
                    }
                }
            }
        }
    }

    @ViewBuilder private func entryIcon(_ entry: ClipboardEntry) -> some View {
        if case .image(let data, _) = entry.content, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFit().frame(width: 24, height: 24)
        } else {
            Image(systemName: entry.content.symbol).foregroundStyle(Color.accentColor).frame(width: 24, height: 24)
        }
    }

    private var commands: some View {
        VStack(alignment: .leading, spacing: 12) {
            if app.visibleCommands.isEmpty {
                empty(icon: "terminal", title: app.query.isEmpty ? "还没有快速命令" : "没有匹配的命令",
                      note: app.query.isEmpty ? "保存常用的 zsh 命令，下次可以按名称或别名运行。" : "试试其他关键词。")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(app.visibleCommands) { command in
                            HStack(spacing: 10) {
                                Image(systemName: "terminal").foregroundStyle(Color.accentColor).frame(width: 24)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(command.name).fontWeight(.medium)
                                    if !command.aliases.isEmpty {
                                        Text(command.aliases).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Button("编辑") { state.editing = command }
                                Button("运行") { app.runCommand(command) }.disabled(app.commandRunning)
                            }
                            .padding(10)
                            .contextMenu { Button("删除", role: .destructive) { app.deleteCommand(command.id) } }
                            Divider().padding(.leading, 43)
                        }
                    }
                }
            }
            if let output = app.commandOutput {
                GroupBox {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("命令输出").font(.headline)
                            Spacer()
                            if app.commandRunning { Button("结束命令", action: app.stopCommand) }
                            else { Button("关闭") { app.commandOutput = nil } }
                        }
                        ScrollView {
                            Text(output).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 105)
                    }
                }
            }
        }
    }

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox("剪切板") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("暂停记录", isOn: $app.paused)
                        Text("保留最近 100 条未置顶记录。图片仅保存在内存中。")
                            .font(.caption).foregroundStyle(.secondary)
                        Label("自动粘贴：\(app.pasteAccess.label)", systemImage: app.pasteAccess.canPaste ? "checkmark.circle" : "lock")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Button("打开辅助功能设置…", action: app.requestPasteAccess)
                            Button("打开数据目录", action: app.openDataDirectory)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(5)
                }
                GroupBox("全局快捷键") {
                    VStack(alignment: .leading, spacing: 8) {
                        shortcut("剪切板历史", "⌥⌘V")
                        shortcut("快速命令", "⌥⌘K")
                        shortcut("显示 / 隐藏晾衣架", "⌥⌘R")
                        shortcut("粘贴晾衣架第 1–5 条", "⌥⌘1–5")
                        if !app.hotkeyErrors.isEmpty {
                            Text("注册失败：\(app.hotkeyErrors.joined(separator: "、"))").foregroundStyle(.orange)
                        }
                    }
                    .padding(5)
                }
            }
        }
    }

    private func shortcut(_ title: String, _ keys: String) -> some View {
        HStack { Text(title); Spacer(); Text(keys).monospaced().foregroundStyle(.secondary) }
    }

    private func empty(icon: String, title: String, note: String) -> some View {
        VStack(spacing: 11) {
            Image(systemName: icon).font(.system(size: 27)).foregroundStyle(Color.accentColor)
            Text(title).font(.headline)
            Text(note).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private final class CommandDraft: ObservableObject {
    @Published var command: QuickCommand

    init(_ command: QuickCommand) { self.command = command }
}

struct CommandEditor: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var draft: CommandDraft
    let save: (QuickCommand) -> Void

    init(command: QuickCommand, save: @escaping (QuickCommand) -> Void) {
        _draft = StateObject(wrappedValue: CommandDraft(command))
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("快速命令").font(.title2.bold())
            TextField("名称", text: $draft.command.name)
            TextField("别名（可选）", text: $draft.command.aliases)
            Text("zsh 命令").font(.headline)
            TextEditor(text: $draft.command.script).font(.system(.body, design: .monospaced))
                .frame(height: 110).border(.quaternary)
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    var command = draft.command
                    command.name = command.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    save(command)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(draft.command.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          draft.command.script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20).frame(width: 450)
    }
}

struct MonitorView: View {
    @ObservedObject var app: AirToolsApp

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("资源监控", systemImage: "waveform.path").font(.headline)
                Spacer()
                Button(action: app.toggleMonitor) {
                    Image(systemName: "xmark").accessibilityLabel("隐藏资源监控")
                }.buttonStyle(.plain)
            }
            HStack(spacing: 13) {
                metric("CPU", app.sample.cpu.map { String(format: "%.0f%%", $0) } ?? "—")
                metric("内存", app.sample.memory)
                metric("磁盘", app.sample.disk)
                metric("网络", app.sample.network)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.system(size: 11, weight: .medium, design: .monospaced)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
