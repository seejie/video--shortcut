
// MARK: - GUI

let VIDEO_EXTS: Set<String> = ["mp4", "mov", "m4v", "mkv", "avi", "wmv", "flv", "webm", "mpg", "mpeg", "ts", "mts", "m2ts", "3gp", "3g2", "vob", "rmvb", "rm", "f4v", "mxf", "ogv", "asf", "divx", "m2v", "qt"]

func isVideoFile(_ url: URL) -> Bool {
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { return false }
    if VIDEO_EXTS.contains(url.pathExtension.lowercased()) { return true }
    if let t = UTType(filenameExtension: url.pathExtension), t.conforms(to: .movie) || t.conforms(to: .video) { return true }
    return false
}

func collectVideos(_ urls: [URL]) -> [URL] {
    var result: [URL] = []
    for u in urls {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), isDir.boolValue {
            if let en = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                for case let f as URL in en { if isVideoFile(f) { result.append(f) } }
            }
        } else if isVideoFile(u) { result.append(u) }
    }
    return result
}

class Item {
    let url: URL
    var status: String = "待导出"
    var output: String? = nil
    init(_ u: URL) { url = u }
}

class DropTableView: NSTableView {
    var onDrop: (([URL]) -> Void)?
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { return .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        onDrop?(urls)
        return true
    }
}

class DropContainerView: NSView {
    var onDrop: (([URL]) -> Void)?
    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        onDrop?(urls)
        return true
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    var window: NSWindow!
    var table: DropTableView!
    var items: [Item] = []
    var exportButton: NSButton!
    var removeButton: NSButton!
    var clearButton: NSButton!
    var statusLabel: NSTextField!
    var hintLabel: NSTextField!
    var exporting = false
    var pendingOpen: [URL] = []

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMenu()
        let container = DropContainerView(frame: NSRect(x: 0, y: 0, width: 900, height: 560))
        container.onDrop = { [weak self] urls in self?.addURLs(urls) }

        hintLabel = NSTextField(labelWithString: "把视频（可多选，也可以拖入文件夹）拖到下方列表，然后点击「导出」。每个视频会在其所在文件夹生成同名的 4×4 摘要图（.png）。")
        hintLabel.font = NSFont.systemFont(ofSize: 13)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.translatesAutoresizingMaskIntoConstraints = false

        table = DropTableView()
        table.onDrop = { [weak self] urls in self?.addURLs(urls) }
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask(.copy, forLocal: false)
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = true
        table.rowHeight = 24
        let cols: [(String, String, CGFloat)] = [("name", "视频名称", 220), ("path", "所在文件夹", 330), ("status", "状态", 300)]
        for (id, title, w) in cols {
            let c = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            c.title = title; c.width = w; c.minWidth = 80
            table.addTableColumn(c)
        }
        table.dataSource = self
        table.delegate = self

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        exportButton = NSButton(title: "导出", target: self, action: #selector(exportAll))
        exportButton.bezelStyle = .rounded
        exportButton.keyEquivalent = "\r"
        removeButton = NSButton(title: "移除选中", target: self, action: #selector(removeSelected))
        removeButton.bezelStyle = .rounded
        clearButton = NSButton(title: "清空列表", target: self, action: #selector(clearAll))
        clearButton.bezelStyle = .rounded
        let revealButton = NSButton(title: "在访达中显示", target: self, action: #selector(revealSelected))
        revealButton.bezelStyle = .rounded
        statusLabel = NSTextField(labelWithString: "列表为空")
        statusLabel.textColor = .secondaryLabelColor

        let buttons = NSStackView(views: [removeButton, clearButton, revealButton, statusLabel, NSView(), exportButton])
        buttons.orientation = .horizontal
        buttons.spacing = 10
        buttons.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(hintLabel)
        container.addSubview(scroll)
        container.addSubview(buttons)
        NSLayoutConstraint.activate([
            hintLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            hintLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            hintLabel.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: hintLabel.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            scroll.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -12),
            buttons.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            buttons.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            buttons.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14),
        ])

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 560),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "video-shortcut"
        window.contentView = container
        window.minSize = NSSize(width: 640, height: 360)
        window.center()
        window.delegate = self
        window.registerForDraggedTypes([.fileURL])
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if !pendingOpen.isEmpty { addURLs(pendingOpen); pendingOpen = [] }
        updateStatus()
    }

    func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 video-shortcut", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 video-shortcut", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        let winItem = NSMenuItem(); main.addItem(winItem)
        let win = NSMenu(title: "窗口")
        win.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winItem.submenu = win
        NSApp.mainMenu = main
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if window == nil { pendingOpen.append(contentsOf: urls) } else { addURLs(urls); window.makeKeyAndOrderFront(nil) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func addURLs(_ urls: [URL]) {
        let vids = collectVideos(urls)
        var added = 0
        for v in vids {
            let std = v.standardizedFileURL
            if !items.contains(where: { $0.url.standardizedFileURL.path == std.path }) { items.append(Item(std)); added += 1 }
        }
        table.reloadData()
        if vids.isEmpty && !urls.isEmpty {
            statusLabel.stringValue = "没有找到可识别的视频文件"
        } else {
            updateStatus(prefix: "已加入 \(added) 个视频")
        }
    }

    func updateStatus(prefix: String? = nil) {
        let base = items.isEmpty ? "列表为空，请拖入视频" : "共 \(items.count) 个视频"
        statusLabel.stringValue = prefix != nil ? "\(prefix!)，\(base)" : base
    }

    @objc func removeSelected() {
        guard !exporting else { return }
        let sel = table.selectedRowIndexes
        items = items.enumerated().filter { !sel.contains($0.offset) }.map { $0.element }
        table.reloadData(); updateStatus()
    }

    @objc func clearAll() {
        guard !exporting else { return }
        items.removeAll(); table.reloadData(); updateStatus()
    }

    @objc func revealSelected() {
        var urls: [URL] = []
        for i in table.selectedRowIndexes where i < items.count {
            if let o = items[i].output { urls.append(URL(fileURLWithPath: o)) } else { urls.append(items[i].url) }
        }
        if urls.isEmpty { urls = items.compactMap { $0.output }.map { URL(fileURLWithPath: $0) } }
        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    @objc func exportAll() {
        guard !exporting else { return }
        guard !items.isEmpty else { statusLabel.stringValue = "列表为空，请先拖入视频"; return }
        exporting = true
        exportButton.isEnabled = false; removeButton.isEnabled = false; clearButton.isEnabled = false
        let snapshot = items
        for it in snapshot { it.status = "等待中" }
        table.reloadData()
        DispatchQueue.global(qos: .userInitiated).async {
            var ok = 0, fail = 0
            for (idx, it) in snapshot.enumerated() {
                DispatchQueue.main.sync { it.status = "正在导出…"; self.statusLabel.stringValue = "正在导出 \(idx + 1)/\(snapshot.count)：\(it.url.lastPathComponent)"; self.table.reloadData() }
                var msg: String
                var out: String? = nil
                do { out = try exportSummary(videoPath: it.url.path); msg = "完成 → " + URL(fileURLWithPath: out!).lastPathComponent; ok += 1 }
                catch let e as ExportError { msg = "失败：" + e.message; fail += 1 }
                catch { msg = "失败：" + error.localizedDescription; fail += 1 }
                DispatchQueue.main.sync { it.status = msg; it.output = out; self.table.reloadData() }
            }
            DispatchQueue.main.async {
                self.exporting = false
                self.exportButton.isEnabled = true; self.removeButton.isEnabled = true; self.clearButton.isEnabled = true
                self.statusLabel.stringValue = "导出结束：成功 \(ok) 个，失败 \(fail) 个"
            }
        }
    }

    // table
    func numberOfRows(in tableView: NSTableView) -> Int { items.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let it = items[row]
        let id = tableColumn?.identifier.rawValue ?? ""
        var text = ""
        switch id {
        case "name": text = it.url.lastPathComponent
        case "path": text = it.url.deletingLastPathComponent().path
        default: text = it.status
        }
        let tf = NSTextField(labelWithString: text)
        tf.lineBreakMode = .byTruncatingMiddle
        tf.toolTip = text
        if id == "status" {
            if it.status.hasPrefix("失败") { tf.textColor = .systemRed }
            else if it.status.hasPrefix("完成") { tf.textColor = .systemGreen }
        }
        return tf
    }
    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        tableView.setDropRow(-1, dropOperation: .on)
        return .copy
    }
    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        addURLs(urls)
        return true
    }
}

let args = CommandLine.arguments
if args.count >= 3 && args[1] == "--export" {
    var failed = false
    for p in args[2...] {
        do { let o = try exportSummary(videoPath: p); print("OK\t\(p)\t\(o)") }
        catch let e as ExportError { print("FAIL\t\(p)\t\(e.message)"); failed = true }
        catch { print("FAIL\t\(p)\t\(error)"); failed = true }
    }
    exit(failed ? 1 : 0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
