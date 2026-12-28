import AppKit
import UniformTypeIdentifiers

let FFMPEG = "/opt/homebrew/bin/ffmpeg"
let FFPROBE = "/opt/homebrew/bin/ffprobe"
let MARKER = "video-summary-sheet v1 (com.local.video-summary)"
let CELL_W = 320
let CELL_H = 180
let PAD = 6

struct ExportError: Error { let message: String }

func runProcess(_ exe: String, _ args: [String]) -> (Int32, Data, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    let out = Pipe(); let err = Pipe()
    p.standardOutput = out; p.standardError = err
    do { try p.run() } catch { return (-1, Data(), "无法启动 \(exe): \(error.localizedDescription)") }
    let o = out.fileHandleForReading.readDataToEndOfFile()
    let e = err.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, o, String(data: e, encoding: .utf8) ?? "")
}

struct VideoInfo {
    var duration: Double
    var width: Int
    var height: Int
    var codec: String
    var fps: Double
    var size: Int64
    var bitrate: Double
    var format: String
}

func probe(_ path: String) throws -> VideoInfo {
    let (st, data, err) = runProcess(FFPROBE, ["-v", "error", "-show_format", "-show_streams", "-of", "json", path])
    guard st == 0, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw ExportError(message: "无法读取视频信息：" + err.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    let streams = obj["streams"] as? [[String: Any]] ?? []
    let fmt = obj["format"] as? [String: Any] ?? [:]
    guard let v = streams.first(where: { ($0["codec_type"] as? String) == "video" && ((($0["disposition"] as? [String: Any])?["attached_pic"] as? Int) ?? 0) == 0 }) else {
        throw ExportError(message: "文件中没有视频画面")
    }
    func dbl(_ x: Any?) -> Double? {
        if let s = x as? String { return Double(s) }
        if let d = x as? Double { return d }
        if let i = x as? Int { return Double(i) }
        return nil
    }
    let duration = dbl(fmt["duration"]) ?? dbl(v["duration"]) ?? 0
    if duration <= 0 { throw ExportError(message: "无法获取视频时长") }
    var w = v["width"] as? Int ?? 0
    var h = v["height"] as? Int ?? 0
    // rotation
    var rot = 0
    if let sdl = v["side_data_list"] as? [[String: Any]] {
        for sd in sdl { if let r = sd["rotation"] as? Int { rot = r } else if let r = sd["rotation"] as? Double { rot = Int(r) } }
    }
    if let tags = v["tags"] as? [String: Any], let r = tags["rotate"] as? String, let ri = Int(r) { rot = ri }
    if abs(rot) % 180 == 90 { swap(&w, &h) }
    var fps = 0.0
    if let s = v["avg_frame_rate"] as? String {
        let parts = s.split(separator: "/").compactMap { Double($0) }
        if parts.count == 2 && parts[1] != 0 { fps = parts[0] / parts[1] }
    }
    let attrs = try? FileManager.default.attributesOfItem(atPath: path)
    let size = (attrs?[.size] as? NSNumber)?.int64Value ?? Int64(dbl(fmt["size"]) ?? 0)
    var bitrate = dbl(fmt["bit_rate"]) ?? 0
    if bitrate <= 0 { bitrate = Double(size) * 8 / duration }
    let fmtName = (fmt["format_long_name"] as? String) ?? (fmt["format_name"] as? String) ?? ""
    _ = fmtName
    return VideoInfo(duration: duration, width: w, height: h, codec: (v["codec_name"] as? String) ?? "", fps: fps, size: size, bitrate: bitrate, format: (fmt["format_name"] as? String) ?? "")
}

func formatSize(_ b: Int64) -> String {
    let units = ["B", "KB", "MB", "GB", "TB"]
    var v = Double(b); var i = 0
    while v >= 1024 && i < units.count - 1 { v /= 1024; i += 1 }
    if i == 0 { return "\(b) B" }
    return String(format: "%.2f %@ (%@ 字节)", v, units[i], NumberFormatter.localizedString(from: NSNumber(value: b), number: .decimal))
}

func formatDuration(_ d: Double) -> String {
    let total = Int(d.rounded())
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return String(format: "%02d:%02d:%02d (%.1f 秒)", h, m, s, d)
}

func formatTime(_ d: Double) -> String {
    let total = Int(d)
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
}

func loadCGImage(_ path: String) -> CGImage? {
    // Read the file into memory first. An image created from a URL is decoded lazily,
    // and the temporary frame file f.png is deleted and rewritten for the next frame,
    // so a lazy image could later decode missing or partial data (black strips at the bottom of cells).
    guard let data = FileManager.default.contents(atPath: path) else { return nil }
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

// Check whether an existing file is a summary previously produced by this tool
func isOwnSummary(_ path: String) -> Bool {
    guard let data = FileManager.default.contents(atPath: path) else { return false }
    // only PNG files can be our summaries
    let sig: [UInt8] = [0x89, 0x50, 0x4E, 0x47]
    guard data.count > 8, Array(data.prefix(4)) == sig else { return false }
    return data.range(of: Data(MARKER.utf8)) != nil
}

func chineseFont(_ size: CGFloat, bold: Bool = false) -> NSFont {
    for n in (bold ? ["PingFangSC-Semibold", "PingFangSC-Medium", "STHeitiSC-Medium"] : ["PingFangSC-Regular", "PingFang SC", "STHeitiSC-Light"]) {
        if let f = NSFont(name: n, size: size) { return f }
    }
    return NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
}

func drawText(_ s: String, at p: CGPoint, font: NSFont, color: NSColor) {
    (s as NSString).draw(at: p, withAttributes: [.font: font, .foregroundColor: color])
}

func textWidth(_ s: String, font: NSFont) -> CGFloat {
    (s as NSString).size(withAttributes: [.font: font]).width
}

// Truncate the middle of a long string so it fits maxWidth
func fitMiddle(_ s: String, font: NSFont, maxWidth: CGFloat) -> String {
    if textWidth(s, font: font) <= maxWidth { return s }
    let chars = Array(s)
    var keep = chars.count - 1
    while keep > 2 {
        let head = keep / 2 + keep % 2
        let tail = keep / 2
        let cand = String(chars[0..<head]) + "…" + String(chars[(chars.count - tail)...])
        if textWidth(cand, font: font) <= maxWidth { return cand }
        keep -= 1
    }
    return s
}

/// Generate the summary sheet. Returns the output path.
func exportSummary(videoPath: String) throws -> String {
    let fm = FileManager.default
    let videoURL = URL(fileURLWithPath: videoPath).standardizedFileURL
    guard fm.fileExists(atPath: videoURL.path) else { throw ExportError(message: "文件不存在") }
    let base = videoURL.deletingPathExtension().lastPathComponent
    let outURL = videoURL.deletingLastPathComponent().appendingPathComponent(base + ".png")
    if outURL.standardizedFileURL.path == videoURL.path { throw ExportError(message: "输出文件会与视频同名，已跳过") }
    var replacing = false
    if fm.fileExists(atPath: outURL.path) {
        if isOwnSummary(outURL.path) { replacing = true }
        else { throw ExportError(message: "已存在同名文件 \(outURL.lastPathComponent)，且不是本工具生成的摘要图，为避免覆盖已跳过") }
    }
    let info = try probe(videoURL.path)

    let tmp = fm.temporaryDirectory.appendingPathComponent("video-summary-" + UUID().uuidString)
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    var frames: [(CGImage, Double)] = []
    var lastGood: CGImage? = nil
    var times: [Double] = []
    for i in 0..<16 { times.append(info.duration * (Double(i) + 0.5) / 16.0) }
    var extracted: [CGImage?] = []
    for t in times {
        let fp = tmp.appendingPathComponent("f.png").path
        try? fm.removeItem(atPath: fp)
        let (st, _, _) = runProcess(FFMPEG, ["-hide_banner", "-nostdin", "-v", "error", "-ss", String(format: "%.3f", t), "-i", videoURL.path,
                                            "-map", "0:v:0", "-frames:v", "1",
                                            "-vf", "scale=\(CELL_W):\(CELL_H):force_original_aspect_ratio=decrease:force_divisible_by=2,pad=\(CELL_W):\(CELL_H):(ow-iw)/2:(oh-ih)/2:color=black,setsar=1",
                                            "-y", fp])
        if st == 0, let img = loadCGImage(fp) { extracted.append(img) } else { extracted.append(nil) }
    }
    // fill failures with nearest successful frame
    if extracted.allSatisfy({ $0 == nil }) {
        // fallback: decode from start
        let fp = tmp.appendingPathComponent("f0.png").path
        let (st, _, err) = runProcess(FFMPEG, ["-hide_banner", "-nostdin", "-v", "error", "-i", videoURL.path, "-map", "0:v:0", "-frames:v", "1",
                                              "-vf", "scale=\(CELL_W):\(CELL_H):force_original_aspect_ratio=decrease:force_divisible_by=2,pad=\(CELL_W):\(CELL_H):(ow-iw)/2:(oh-ih)/2:color=black,setsar=1", "-y", fp])
        guard st == 0, let img = loadCGImage(fp) else { throw ExportError(message: "截帧失败：" + err.trimmingCharacters(in: .whitespacesAndNewlines)) }
        extracted = Array(repeating: img, count: 16)
    }
    for i in 0..<16 {
        if let img = extracted[i] { lastGood = img; frames.append((img, times[i])) }
        else {
            var alt: CGImage? = nil
            for j in i..<16 { if let g = extracted[j] { alt = g; break } }
            frames.append(((lastGood ?? alt)!, times[i]))
        }
    }

    // Build the 4x4 grid with ffmpeg's tile filter
    for i in 0..<16 {
        let p = tmp.appendingPathComponent(String(format: "frame_%02d.png", i)).path
        guard let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: p) as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw ExportError(message: "无法写入临时文件")
        }
        CGImageDestinationAddImage(dest, frames[i].0, nil)
        guard CGImageDestinationFinalize(dest) else { throw ExportError(message: "无法写入临时帧") }
    }
    let gridPath = tmp.appendingPathComponent("grid.png").path
    let (tst, _, terr) = runProcess(FFMPEG, ["-hide_banner", "-nostdin", "-v", "error", "-framerate", "1", "-start_number", "0", "-i", tmp.appendingPathComponent("frame_%02d.png").path,
                                            "-vf", "tile=4x4:padding=\(PAD):margin=\(PAD):color=0x1c1c1c", "-frames:v", "1", "-y", gridPath])
    guard tst == 0, let grid = loadCGImage(gridPath) else { throw ExportError(message: "拼接 4×4 网格失败：" + terr.trimmingCharacters(in: .whitespacesAndNewlines)) }

    // Layout (top-left origin)
    let W = grid.width
    let gridH = grid.height
    let headerH = 150
    let H = headerH + gridH

    guard let canvas = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw ExportError(message: "无法创建画布")
    }
    canvas.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.11, alpha: 1))
    canvas.fill(CGRect(x: 0, y: 0, width: W, height: H))
    canvas.draw(grid, in: CGRect(x: 0, y: 0, width: W, height: gridH))
    canvas.setFillColor(CGColor(srgbRed: 0.17, green: 0.17, blue: 0.17, alpha: 1))
    canvas.fill(CGRect(x: 0, y: H - headerH + PAD, width: W, height: headerH - PAD))

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
    // text positions measured from the top
    func topPoint(_ x: CGFloat, _ top: CGFloat, _ font: NSFont) -> CGPoint {
        CGPoint(x: x, y: CGFloat(H) - top - font.ascender)
    }
    let titleFont = chineseFont(30, bold: true)
    let labelFont = chineseFont(21, bold: true)
    let valueFont = chineseFont(21)
    let left: CGFloat = 18
    let maxW = CGFloat(W) - left * 2

    let name = videoURL.lastPathComponent
    let title = "视频名称：" + name
    drawText(fitMiddle(title, font: titleFont, maxWidth: maxW), at: topPoint(left, 12, titleFont), font: titleFont, color: .white)

    func line(_ top: CGFloat, _ items: [(String, String)]) {
        var x = left
        for (k, v) in items {
            drawText(k, at: topPoint(x, top, labelFont), font: labelFont, color: NSColor(calibratedRed: 0.55, green: 0.8, blue: 1.0, alpha: 1))
            x += textWidth(k, font: labelFont)
            drawText(v, at: topPoint(x, top, valueFont), font: valueFont, color: NSColor(calibratedWhite: 0.95, alpha: 1))
            x += textWidth(v, font: valueFont) + 40
        }
    }
    line(60, [("文件大小：", formatSize(info.size)), ("视频时长：", formatDuration(info.duration))])
    var codecStr = info.codec.uppercased()
    if info.fps > 0 { codecStr += String(format: "，%.2f fps", info.fps) }
    line(96, [("分辨率：", "\(info.width) × \(info.height)"), ("编码：", codecStr), ("码率：", String(format: "%.0f kbps", info.bitrate / 1000))])
    NSGraphicsContext.restoreGraphicsState()

    guard let rep0 = canvas.makeImage() else { throw ExportError(message: "无法生成图片") }
    let rep = NSBitmapImageRep(cgImage: rep0)
    guard let pngData = rep.representation(using: .png, properties: [:]),
          let srcImg = CGImageSourceCreateWithData(pngData as CFData, nil) else { throw ExportError(message: "无法编码 PNG") }
    let tmpOut = videoURL.deletingLastPathComponent().appendingPathComponent(".video-summary-" + UUID().uuidString + ".png")
    guard let dest = CGImageDestinationCreateWithURL(tmpOut as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw ExportError(message: "无法写入输出目录（可能没有写入权限）")
    }
    let meta: [CFString: Any] = [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGComment: MARKER]]
    CGImageDestinationAddImageFromSource(dest, srcImg, 0, meta as CFDictionary)
    guard CGImageDestinationFinalize(dest) else {
        try? fm.removeItem(at: tmpOut)
        throw ExportError(message: "写入图片失败（可能没有写入权限）")
    }
    do {
        if replacing {
            _ = try fm.replaceItemAt(outURL, withItemAt: tmpOut)
        } else {
            if fm.fileExists(atPath: outURL.path) && !isOwnSummary(outURL.path) {
                try? fm.removeItem(at: tmpOut)
                throw ExportError(message: "已存在同名文件 \(outURL.lastPathComponent)，为避免覆盖已跳过")
            }
            try fm.moveItem(at: tmpOut, to: outURL)
        }
    } catch let e as ExportError { throw e }
    catch {
        try? fm.removeItem(at: tmpOut)
        throw ExportError(message: "保存失败：" + error.localizedDescription)
    }
    return outURL.path
}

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
