import Cocoa
import Carbon.HIToolbox
import ApplicationServices

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var progressMenuItem: NSMenuItem!
    var cancelMenuItem: NSMenuItem!
    var sortMenuItems: [CopySortMode: NSMenuItem] = [:]
    var sizeMenuItems: [CopySizeMode: NSMenuItem] = [:]
    var fileCountItem: NSMenuItem!
    var durationsItem: NSMenuItem!
    var openInTextEditItem: NSMenuItem!
    var hotKeyRefFolders: EventHotKeyRef?
    var hotKeyRefExtensions: EventHotKeyRef?
    var hotKeyRefZip: EventHotKeyRef?
    var hotKeyRefInvert: EventHotKeyRef?
    var hotKeyRefCopyNames: EventHotKeyRef?
    let hotKeyIDFolders = EventHotKeyID(signature: OSType(0x44534C46), id: 1)    // ⌃⇧↑
    let hotKeyIDExtensions = EventHotKeyID(signature: OSType(0x44534C46), id: 2) // ⌃⇧↓
    let hotKeyIDZip = EventHotKeyID(signature: OSType(0x44534C46), id: 3)        // ⌃⇧→
    let hotKeyIDInvert = EventHotKeyID(signature: OSType(0x44534C46), id: 4)     // ⌃⇧←
    let hotKeyIDCopyNames = EventHotKeyID(signature: OSType(0x44534C46), id: 5)  // ⌃⇧C


    let defaults = UserDefaults.standard
    let extensionsKey = "deselectExtensions"

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupEditMenu()
        setupStatusItem()
        registerHotKeys()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let ref = hotKeyRefFolders {UnregisterEventHotKey(ref)}
        if let ref = hotKeyRefExtensions {UnregisterEventHotKey(ref)}
        if let ref = hotKeyRefZip {UnregisterEventHotKey(ref)}
        if let ref = hotKeyRefInvert {UnregisterEventHotKey(ref)}
        if let ref = hotKeyRefCopyNames {UnregisterEventHotKey(ref)}
    }


    /// Never visible (menu bar app), but makes ⌘X ⌘C ⌘V ⌘A work in text fields.
    func setupEditMenu() {
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))

        let editItem = NSMenuItem()
        editItem.submenu = editMenu
        let mainMenu = NSMenu()
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }

    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "folder.badge.minus", accessibilityDescription: "Deselect Folders")
        }

        let menu = NSMenu()

        progressMenuItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        progressMenuItem.isEnabled = false
        progressMenuItem.isHidden = true
        menu.addItem(progressMenuItem)

        cancelMenuItem = NSMenuItem(title: "Cancel Zipping", action: #selector(cancelZipping), keyEquivalent: "")
        cancelMenuItem.isHidden = true
        menu.addItem(cancelMenuItem)

        menu.addItem(NSMenuItem(title: "Deselect Folders  ⌃⇧↑", action: #selector(runDeselectFolders), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Select by Extension  ⌃⇧↓", action: #selector(runSelectExtensions), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Invert Selection  ⌃⇧←", action: #selector(runInvertSelection), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Edit Extensions & Output Replace…", action: #selector(editExtensions), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Zip Selected Folders (no hidden Mac files) ⌃⇧→", action: #selector(runZipFolder), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        let sortOptions: [(CopySortMode, String)] = [
            (.abc, "Sort: ABC"),
            (.descending, "Sort ↓ (largest / longest first)"),
            (.ascending, "Sort ↑ (smallest / shortest first)"),
            (.fileCount, "Sort by Folder File Count")
        ]
        for (mode, title) in sortOptions {
            let item = NSMenuItem(title: title, action: #selector(setSortMode(_:)), keyEquivalent: "")
            item.representedObject = mode.rawValue
            sortMenuItems[mode] = item
            menu.addItem(item)
        }
        updateSortChecks()
        openInTextEditItem = NSMenuItem(title: "Open Results in TextEdit", action: #selector(toggleOpenInTextEdit), keyEquivalent: "")
        openInTextEditItem.state = UserDefaults.standard.bool(forKey: "openInTextEdit") ? .on : .off
        menu.addItem(openInTextEditItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Write Selected Folders to Finder Comments", action: #selector(runWriteComments), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Clear Selected Folders Finder Comments", action: #selector(runClearComments), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())

        // Copy Filenames (single action, with checkable options)
        menu.addItem(NSMenuItem(title: "Copy Filenames:  Sizes, File Count, Media Durations  ⌃⇧C", action: #selector(runCopyNames), keyEquivalent: ""))

        let sizeOptions: [(CopySizeMode, String)] = [
            (.none, "No Sizes"),
            (.binary, "KiB, MiB, GiB"),
            (.decimal, "KB, MB, GB")
        ]
        for (mode, title) in sizeOptions {
            let item = NSMenuItem(title: title, action: #selector(setSizeMode(_:)), keyEquivalent: "")
            item.representedObject = mode.rawValue
            item.indentationLevel = 1
            sizeMenuItems[mode] = item
            menu.addItem(item)
        }
        menu.addItem(NSMenuItem.separator())

        fileCountItem = NSMenuItem(title: "Folder File Count", action: #selector(toggleFileCount), keyEquivalent: "")
        fileCountItem.indentationLevel = 1
        menu.addItem(fileCountItem)
        menu.addItem(NSMenuItem.separator())

        durationsItem = NSMenuItem(title: "Media Durations", action: #selector(toggleDurations), keyEquivalent: "")
        durationsItem.indentationLevel = 1
        menu.addItem(durationsItem)
        updateCopyChecks()

        let ffmpegNote = NSMenuItem(title: "(brew install ffmpeg for Media Durations)", action: nil, keyEquivalent: "")
        ffmpegNote.isEnabled = false
        ffmpegNote.indentationLevel = 1
        menu.addItem(ffmpegNote)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "System Info (copy/paste in Terminal)", action: #selector(copySystemProfilerScript), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())

        let referenceTitle = NSMenuItem(title: "Finder Shortcuts", action: nil, keyEquivalent: "")
        referenceTitle.isEnabled = false
        menu.addItem(referenceTitle)

        let shortcuts: [(String, String)] = [
            ("Expand/Collapse selected folders", "⌘→ / ⌘←"),
            ("Expand everything recursively", "⌥⌘→"),
            ("Toggle hidden files", "⌘⇧."),
            ("Copy folder as path", "right-click + ⌥"),
            ("Copy file(s) ⌘C", "Paste (move files) ⌥⌘V"),
            ("Delete immediately", "⌥⌘⌫"),
        ]

        for (label, keys) in shortcuts {
            let item = NSMenuItem(title: "\(label)   \(keys)", action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.indentationLevel = 1
            menu.addItem(item)
        }

        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q"))


        menu.items.forEach { if $0.action != nil { $0.target = self } }
        statusItem.menu = menu
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }


    func registerHotKeys() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))

        InstallEventHandler(GetApplicationEventTarget(), { (_, event, userData) -> OSStatus in
            var hkID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hkID)

            let appDelegate = Unmanaged<AppDelegate>.fromOpaque(userData!).takeUnretainedValue()
            switch hkID.id {
            case 1:
                appDelegate.runDeselectFolders()
            case 2:
                appDelegate.runSelectExtensions()
            case 3:
                appDelegate.runZipFolder()
            case 4:
                appDelegate.runInvertSelection()
            case 5:
                appDelegate.runCopyNames()
            default:
                break
            }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), nil)

        RegisterEventHotKey(UInt32(kVK_UpArrow), UInt32(controlKey | shiftKey), hotKeyIDFolders, GetApplicationEventTarget(), 0, &hotKeyRefFolders)
        RegisterEventHotKey(UInt32(kVK_DownArrow), UInt32(controlKey | shiftKey), hotKeyIDExtensions, GetApplicationEventTarget(), 0, &hotKeyRefExtensions)
        RegisterEventHotKey(UInt32(kVK_RightArrow), UInt32(controlKey | shiftKey), hotKeyIDZip, GetApplicationEventTarget(), 0, &hotKeyRefZip)
        RegisterEventHotKey(UInt32(kVK_LeftArrow), UInt32(controlKey | shiftKey), hotKeyIDInvert, GetApplicationEventTarget(), 0, &hotKeyRefInvert)
        RegisterEventHotKey(UInt32(kVK_ANSI_C), UInt32(controlKey | shiftKey), hotKeyIDCopyNames, GetApplicationEventTarget(), 0, &hotKeyRefCopyNames)
    }


    @objc func runDeselectFolders() {
        deselectFolders()
    }

    @objc func runSelectExtensions() {
        selectByExtension(getSavedExtensions())
    }

    @objc func runInvertSelection() {
        invertSelection()
    }

    @objc func runCopyNames() {
        copyFilenames(sizeMode: currentSizeMode(), includeDurations: currentIncludeDurations(), includeFileCount: currentIncludeFileCount())
    }

    @objc func runWriteComments() {
        writeFinderComments(includeDurations: currentIncludeDurations(), includeFileCount: currentIncludeFileCount())
    }

    @objc func runClearComments() {
        clearFinderComments()
    }

    @objc func runZipFolder() {
        zipSelectedFolders()
    }

    @objc func setSortMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String {
            UserDefaults.standard.set(raw, forKey: "copySortMode")
            updateSortChecks()
        }
    }

    func updateSortChecks() {
        let current = currentSortMode()
        for (mode, item) in sortMenuItems {
            item.state = (mode == current) ? .on : .off
        }
    }

    @objc func setSizeMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String {
            UserDefaults.standard.set(raw, forKey: "copySizeMode")
            updateCopyChecks()
        }
    }

    @objc func toggleFileCount() {
        UserDefaults.standard.set(!currentIncludeFileCount(), forKey: "copyFileCount")
        updateCopyChecks()
    }

    @objc func toggleDurations() {
        UserDefaults.standard.set(!currentIncludeDurations(), forKey: "copyDurations")
        updateCopyChecks()
    }

    func updateCopyChecks() {
        let size = currentSizeMode()
        for (mode, item) in sizeMenuItems {
            item.state = (mode == size) ? .on : .off
        }
        fileCountItem.state = currentIncludeFileCount() ? .on : .off
        durationsItem.state = currentIncludeDurations() ? .on : .off
    }

    @objc func toggleOpenInTextEdit() {
        let newValue = !UserDefaults.standard.bool(forKey: "openInTextEdit")
        UserDefaults.standard.set(newValue, forKey: "openInTextEdit")
        openInTextEditItem.state = newValue ? .on : .off
    }

    // MARK: - Zip progress UI

    private func monoAttributed(_ text: String) -> NSAttributedString {
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        return NSAttributedString(string: text, attributes: [.font: font])
    }

    private func pad(_ n: Int, width: Int) -> String {
        let s = String(n)
        return String(repeating: " ", count: max(0, width - s.count)) + s
    }

    private func setProgressText(bar: String, menu: String) {
        statusItem.button?.attributedTitle = monoAttributed(bar)
        progressMenuItem.attributedTitle = monoAttributed(menu)
    }

    func beginProgress() {
        statusItem.length = NSStatusItem.variableLength
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "archivebox.fill", accessibilityDescription: "Zipping")
            button.imagePosition = .imageLeft
        }
        setProgressText(bar: " Preparing…", menu: "Preparing…")
        progressMenuItem.isHidden = false
        cancelMenuItem.isHidden = false
    }

    func updateProgress(index: Int, total: Int, name: String, percent: Int) {
        let w = String(total).count
        let bar = " \(pad(index, width: w))/\(total) \(pad(percent, width: 3))%"
        let menu = "Zipping \(pad(index, width: w)) of \(total): \(name) — \(pad(percent, width: 3))%"
        setProgressText(bar: bar, menu: menu)
    }

    func endProgress() {
        statusItem.length = NSStatusItem.squareLength
        if let button = statusItem.button {
            button.attributedTitle = NSAttributedString(string: "")
            button.title = ""
            button.image = NSImage(systemSymbolName: "folder.badge.minus", accessibilityDescription: "Deselect Folders")
        }
        progressMenuItem.attributedTitle = nil
        progressMenuItem.isHidden = true
        cancelMenuItem.isHidden = true
    }

    @objc func cancelZipping() {
        zipLock.lock()
        zipCancelRequested = true
        currentZipProcess?.terminate()
        zipLock.unlock()
        progressMenuItem.attributedTitle = monoAttributed("Cancelling…")
    }

    @objc func copySystemProfilerScript() {
        let script = """
        tmpfile="/tmp/sysinfo.$(date +%Y%m%d_%H%M%S)_$$.txt"

        echo "========= Date =========" >> "$tmpfile"
        echo >> "$tmpfile"
        date >> "$tmpfile"
        echo >> "$tmpfile"

        echo "========= CPU =========" >> "$tmpfile"
        echo >> "$tmpfile"
        sysctl -n machdep.cpu.brand_string >> "$tmpfile"
        echo >> "$tmpfile"

        for section in SPSoftwareDataType SPStorageDataType SPDisplaysDataType SPAudioDataType SPBluetoothDataType SPUSBDataType SPThunderboltDataType SPPowerDataType SPNetworkDataType; do
          echo "========= $section =========" >> "$tmpfile"
          echo >> "$tmpfile"
          system_profiler "$section" >> "$tmpfile"
          echo >> "$tmpfile"
        done

        echo "========= Network Hardware Ports =========" >> "$tmpfile"
        echo >> "$tmpfile"
        networksetup -listallhardwareports >> "$tmpfile"
        echo >> "$tmpfile"

        echo "========= Wi-Fi Info =========" >> "$tmpfile"
        echo >> "$tmpfile"
        networksetup -getinfo Wi-Fi >> "$tmpfile"
        echo >> "$tmpfile"

        echo "========= Wi-Fi DNS Servers =========" >> "$tmpfile"
        echo >> "$tmpfile"
        networksetup -getdnsservers Wi-Fi >> "$tmpfile"
        echo >> "$tmpfile"

        echo "========= Memory (vm_stat) =========" >> "$tmpfile"
        echo >> "$tmpfile"
        vm_stat >> "$tmpfile"
        echo >> "$tmpfile"

        echo "========= Disk Layout (diskutil list) =========" >> "$tmpfile"
        echo >> "$tmpfile"
        diskutil list >> "$tmpfile"
        echo >> "$tmpfile"

        echo "========= Home Folder Sizes =========" >> "$tmpfile"
        echo >> "$tmpfile"
        du -sh ~/Desktop ~/Music ~/Documents ~/Downloads ~/Pictures ~/Movies 2>/dev/null | sort -rh >> "$tmpfile"
        echo >> "$tmpfile"

        echo "========= Brew Installed Apps (30MB+) =========" >> "$tmpfile"
        echo >> "$tmpfile"
        brew_cellar=$(brew --cellar)
        du -sk "$brew_cellar"/*/* 2>/dev/null | awk -v min=30720 '$1 >= min' | sort -rn | awk -F'/' '{
          split($0, a, "\\t")
          size_kb = a[1]
          path = $0
          sub(/^[0-9]+\\t/, "", path)
          n = split(path, parts, "/")
          name = parts[n-1] " " parts[n]
          if (size_kb >= 1048576) {
            printf "%-20s %.1fG\\n", name, size_kb/1048576
          } else {
            printf "%-20s %dM\\n", name, size_kb/1024
          }
        }' >> "$tmpfile"
        echo >> "$tmpfile"

        open -a TextEdit "$tmpfile"
        """
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(script, forType: .string)

        showInfoAlert(title: "Copied", message: "System info script copied — paste into Terminal and press Enter. Report opens automatically in TextEdit.")
    }


    @objc func editExtensions() {
        let alert = NSAlert()
        alert.messageText = "Extensions & Output Replace"
        alert.informativeText = "Replacements apply to Copy Filenames output, top to bottom. Case-sensitive. * matches any text, ^ is line start, $ is line end. Leave Replace empty to delete."

        let view = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 176))
        func addLabel(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat) {
            let label = NSTextField(labelWithString: text)
            label.frame = NSRect(x: x, y: y, width: width, height: 17)
            view.addSubview(label)
        }
        func addField(_ value: String, x: CGFloat, y: CGFloat, width: CGFloat) -> NSTextField {
            let field = NSTextField(frame: NSRect(x: x, y: y, width: width, height: 24))
            field.stringValue = value
            field.usesSingleLineMode = true
            field.cell?.isScrollable = true
            view.addSubview(field)
            return field
        }

        addLabel("Extensions to select (comma-separated, no dots)", x: 0, y: 156, width: 360)
        let input = addField(defaults.string(forKey: extensionsKey) ?? "jpg, pdf", x: 0, y: 128, width: 360)

        addLabel("Find", x: 0, y: 96, width: 175)
        addLabel("Replace with", x: 185, y: 96, width: 175)

        let saved = savedReplacements()
        var rows: [(find: NSTextField, replace: NSTextField)] = []
        for i in 0..<replacementRowCount {
            let y = CGFloat(64 - i * 30)
            let pair = i < saved.count ? saved[i] : (find: "", replace: "")
            let find = addField(pair.find, x: 0, y: y, width: 175)
            let replace = addField(pair.replace, x: 185, y: y, width: 175)
            rows.append((find, replace))
        }

        alert.accessoryView = view
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        // Tab moves through the fields in reading order
        let fields = [input] + rows.flatMap { [$0.find, $0.replace] }
        for (field, next) in zip(fields, fields.dropFirst()) {
            field.nextKeyView = next
        }
        fields.last?.nextKeyView = input

        NSApp.activate(ignoringOtherApps: true)
        alert.layout()
        alert.window.initialFirstResponder = input

        if alert.runModal() == .alertFirstButtonReturn {
            saveExtensions(input.stringValue)
            // Not trimmed: leading and trailing spaces can be part of the search
            saveReplacements(rows.map { (find: $0.find.stringValue, replace: $0.replace.stringValue) })
        }
    }


    func getSavedExtensions() -> [String] {
        let raw = defaults.string(forKey: extensionsKey) ?? "jpg, pdf"
        return raw
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
    }

    func saveExtensions(_ text: String) {
        defaults.set(text, forKey: extensionsKey)
    }
}


func deselectFolders() {
    guard AXIsProcessTrusted() else {
        showAccessibilityAlert()
        return
    }

    guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
        return
    }
    let appElement = AXUIElementCreateApplication(finder.processIdentifier)
    var windowValue: CFTypeRef?
    AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &windowValue)
    guard let window = windowValue else { return }

    var outlines: [AXUIElement] = []
    findAllOutlines(in: window as! AXUIElement, results: &outlines)
    guard outlines.count >= 2 else { return }

    let outline = outlines[1]
    var rowsValue: CFTypeRef?
    AXUIElementCopyAttributeValue(outline, kAXRowsAttribute as CFString, &rowsValue)
    guard let rows = rowsValue as? [AXUIElement] else { return }

    for row in rows {
        var selectedValue: CFTypeRef?
        AXUIElementCopyAttributeValue(row, kAXSelectedAttribute as CFString, &selectedValue)
        guard (selectedValue as? Bool) ?? false else { continue }

        if isFolder(row) {
            AXUIElementSetAttributeValue(row, kAXSelectedAttribute as CFString, false as CFTypeRef)
        }
    }
}


func selectByExtension(_ extensions: [String]) {
    guard AXIsProcessTrusted() else {
        showAccessibilityAlert()
        return
    }
    guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
        return
    }

    let appElement = AXUIElementCreateApplication(finder.processIdentifier)
    var windowValue: CFTypeRef?
    AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &windowValue)
    guard let window = windowValue else { return }

    var outlines: [AXUIElement] = []
    findAllOutlines(in: window as! AXUIElement, results: &outlines)
    guard outlines.count >= 2 else { return }

    let outline = outlines[1]
    var rowsValue: CFTypeRef?
    AXUIElementCopyAttributeValue(outline, kAXRowsAttribute as CFString, &rowsValue)
    guard let rows = rowsValue as? [AXUIElement] else { return }

    // Replace the selection with every listed file that has a matching extension
    let matches = rows.filter { row in
        guard let name = getRowName(row), let ext = fileExtension(of: name) else { return false }
        return extensions.contains(ext) && !isFolder(row)
    }

    guard !matches.isEmpty else {
        NSSound.beep()
        return
    }

    AXUIElementSetAttributeValue(outline, kAXSelectedRowsAttribute as CFString, matches as CFTypeRef)
}

func invertSelection() {
    guard AXIsProcessTrusted() else {
        showAccessibilityAlert()
        return
    }
    guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
        return
    }

    let appElement = AXUIElementCreateApplication(finder.processIdentifier)
    var windowValue: CFTypeRef?
    AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &windowValue)
    guard let window = windowValue else { return }

    var outlines: [AXUIElement] = []
    findAllOutlines(in: window as! AXUIElement, results: &outlines)
    guard outlines.count >= 2 else { return }

    let outline = outlines[1]
    var rowsValue: CFTypeRef?
    AXUIElementCopyAttributeValue(outline, kAXRowsAttribute as CFString, &rowsValue)
    guard let rows = rowsValue as? [AXUIElement] else { return }

    var unselected: [AXUIElement] = []
    for row in rows {
        var selectedValue: CFTypeRef?
        AXUIElementCopyAttributeValue(row, kAXSelectedAttribute as CFString, &selectedValue)
        if !((selectedValue as? Bool) ?? false) {
            unselected.append(row)
        }
    }

    AXUIElementSetAttributeValue(outline, kAXSelectedRowsAttribute as CFString, unselected as CFTypeRef)
}

// MARK: - Zipping

// Hidden macOS files/folders to leave out of archives
let zipExcludes: [String] = [
    "*.DS_Store",
    "*/.DS_Store",
    "*/__MACOSX/*",
    "__MACOSX/*",
    "*/._*",
    "._*",
    "*/.AppleDouble/*",
    "*/.Spotlight-V100/*",
    "*/.Trashes/*",
    "*/.fseventsd/*",
    "*/.TemporaryItems/*",
    "*/.localized",
    "*/.VolumeIcon.icns",
    "*/Icon\r"
]

var isZipping = false

// Shared state so the Cancel menu item can stop the running zip
let zipLock = NSLock()
var currentZipProcess: Process?
var zipCancelRequested = false

func zipSelectedFolders() {
    if isZipping {
        showErrorAlert(title: "Zip In Progress", message: "Please wait for the current zip operation to finish, or choose Cancel Zipping from the menu.")
        return
    }

    guard let folderPaths = getSelectedFolderPaths() else {
        showErrorAlert(
            title: "Zip Failed",
            message: "Could not read Finder's selection. Make sure Automation access is granted: System Settings → Privacy & Security → Automation → deselectfolders → Finder."
        )
        return
    }

    guard !folderPaths.isEmpty else {
        showErrorAlert(title: "No Folder Selected", message: "Select one or more folders in Finder, then try again.")
        return
    }

    isZipping = true
    zipLock.lock()
    zipCancelRequested = false
    zipLock.unlock()

    let appDelegate = NSApp.delegate as? AppDelegate
    appDelegate?.beginProgress()

    DispatchQueue.global(qos: .userInitiated).async {
        var succeeded: [String] = []
        var failures: [String] = []
        var cancelled = false
        let total = folderPaths.count

        for (i, path) in folderPaths.enumerated() {
            zipLock.lock()
            let stop = zipCancelRequested
            zipLock.unlock()
            if stop { cancelled = true; break }

            let folderURL = URL(fileURLWithPath: path).standardizedFileURL
            let name = folderURL.lastPathComponent

            DispatchQueue.main.async {
                appDelegate?.updateProgress(index: i + 1, total: total, name: name, percent: 0)
            }

            let result = zipFolder(at: folderURL) { percent in
                DispatchQueue.main.async {
                    appDelegate?.updateProgress(index: i + 1, total: total, name: name, percent: percent)
                }
            }

            if result.cancelled {
                cancelled = true
                break
            } else if result.success {
                succeeded.append(name)
            } else {
                failures.append("\(name): \(result.message)")
            }
        }

        DispatchQueue.main.async {
            isZipping = false
            appDelegate?.endProgress()

            if cancelled {
                showInfoAlert(title: "Cancelled", message: "Zipping was cancelled. Completed before cancelling: \(succeeded.count) of \(total).")
            } else if failures.isEmpty {
                let msg = succeeded.count == 1
                    ? "Created \(succeeded[0]).zip"
                    : "Created \(succeeded.count) zip files next to the original folders."
                showInfoAlert(title: "Zipped", message: msg)
            } else {
                var msg = failures.joined(separator: "\n")
                if !succeeded.isEmpty {
                    msg = "Succeeded: \(succeeded.count)\nFailed: \(failures.count)\n\n" + msg
                }
                showErrorAlert(title: "Zip Failed", message: msg)
            }
        }
    }
}

/// Counts the files zip is expected to add (skips the hidden Mac files we exclude).
func countFiles(in folderURL: URL) -> Int {
    guard let enumerator = FileManager.default.enumerator(
        at: folderURL,
        includingPropertiesForKeys: [.isDirectoryKey],
        options: []
    ) else { return 0 }

    let skipDirs: Set<String> = ["__MACOSX", ".AppleDouble", ".Spotlight-V100", ".Trashes", ".fseventsd", ".TemporaryItems"]
    var count = 0

    for case let url as URL in enumerator {
        let name = url.lastPathComponent
        if skipDirs.contains(name) {
            enumerator.skipDescendants()
            continue
        }
        if name == ".DS_Store" || name == ".localized" || name == ".VolumeIcon.icns" || name.hasPrefix("._") {
            continue
        }
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            continue
        }
        count += 1
    }
    return count
}

/// True if a line of zip output is a file (not a directory) being added.
func isFileEntry(_ line: String) -> Bool {
    let t = line.trimmingCharacters(in: .whitespaces)
    guard t.hasPrefix("adding: ") || t.hasPrefix("updating: ") else { return false }
    guard let r = t.range(of: " (", options: .backwards) else { return true }
    return !t[..<r.lowerBound].hasSuffix("/")
}

/// Zips one folder into "<parent>/<folderName>.zip". Call from a background thread.
/// onProgress receives 0...99 as files are added.
func zipFolder(at folderURL: URL, onProgress: @escaping (Int) -> Void)
    -> (success: Bool, cancelled: Bool, message: String) {

    let folderName = folderURL.lastPathComponent
    let zipName = "\(folderName).zip"
    let parentURL = folderURL.deletingLastPathComponent()
    let destZip = parentURL.appendingPathComponent(zipName)

    // Remove any old zip so zip creates a fresh archive instead of updating it
    if FileManager.default.fileExists(atPath: destZip.path) {
        do {
            try FileManager.default.removeItem(at: destZip)
        } catch {
            return (false, false, "Could not replace existing zip: \(error.localizedDescription)")
        }
    }

    let totalFiles = max(countFiles(in: folderURL), 1)

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    process.currentDirectoryURL = parentURL
    process.arguments = ["-r", zipName, folderName, "-x"] + zipExcludes

    // stdout and stderr share one pipe that we read continuously (no deadlock)
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe

    do {
        try process.run()
    } catch {
        return (false, false, error.localizedDescription)
    }

    zipLock.lock()
    currentZipProcess = process
    if zipCancelRequested { process.terminate() }
    zipLock.unlock()

    var buffer = Data()
    var filesDone = 0
    var lastPercent = 0
    var errorText = ""
    let handle = pipe.fileHandleForReading

    while true {
        let chunk = handle.availableData
        if chunk.isEmpty { break }   // EOF: zip exited
        buffer.append(chunk)

        while let nl = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            let line = String(data: lineData, encoding: .utf8) ?? ""

            if isFileEntry(line) {
                filesDone += 1
                let percent = min(99, filesDone * 100 / totalFiles)
                if percent != lastPercent {
                    lastPercent = percent
                    onProgress(percent)
                }
            } else if !line.trimmingCharacters(in: .whitespaces).hasPrefix("adding:")
                        && !line.isEmpty
                        && errorText.count < 4000 {
                errorText += line + "\n"
            }
        }
    }

    process.waitUntilExit()

    zipLock.lock()
    currentZipProcess = nil
    let wasCancelled = zipCancelRequested
    zipLock.unlock()

    if wasCancelled {
        try? FileManager.default.removeItem(at: destZip)
        return (false, true, "Cancelled")
    }

    if process.terminationStatus == 0 {
        return (true, false, "")
    } else {
        try? FileManager.default.removeItem(at: destZip)
        let msg = errorText.isEmpty ? "zip exited with code \(process.terminationStatus)" : errorText
        return (false, false, msg)
    }
}

// MARK: - Copy filenames (+ sizes, + media durations)

/// Paths of everything selected in Finder (files and folders).
func getSelectedItemPaths() -> [String]? {
    let script = """
    tell application "Finder"
        set thePaths to {}
        repeat with theItem in (get selection)
            set end of thePaths to (POSIX path of (theItem as alias))
        end repeat
        return thePaths
    end tell
    """
    guard let appleScript = NSAppleScript(source: script) else { return nil }
    var errorDict: NSDictionary?
    let result = appleScript.executeAndReturnError(&errorDict)
    if errorDict != nil { return nil }

    var paths: [String] = []
    if result.numberOfItems > 0 {
        for i in 1...result.numberOfItems {
            if let str = result.atIndex(i)?.stringValue {
                paths.append(str)
            }
        }
    }
    return paths
}

/// File size, or the recursive total for a folder.
func totalSize(of url: URL) -> UInt64 {
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }

    if !isDir.boolValue {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return UInt64(size)
    }

    guard let enumerator = FileManager.default.enumerator(
        at: url,
        includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
        options: []
    ) else { return 0 }

    var total: UInt64 = 0
    for case let fileURL as URL in enumerator {
        let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        if values?.isRegularFile == true, let size = values?.fileSize {
            total += UInt64(size)
        }
    }
    return total
}

/// Binary: 1.15GiB / 563.1MiB / 357.0KiB   Decimal: 1.23GB / 580.2MB / 365.5KB
func formatSize(_ bytes: UInt64, decimal: Bool = false) -> String {
    let b = Double(bytes)
    let k: Double = decimal ? 1_000 : 1_024
    let m = k * k
    let g = m * k

    if b >= g { return String(format: decimal ? "%.2fGB"  : "%.2fGiB", b / g) }
    if b >= m { return String(format: decimal ? "%.1fMB"  : "%.1fMiB", b / m) }
    if b >= k { return String(format: decimal ? "%.1fKB"  : "%.1fKiB", b / k) }
    return "\(bytes)B"
}

/// Recursive count of visible files inside a folder, or nil if the URL isn't a folder.
func folderFileCount(of url: URL) -> Int? {
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return nil }

    guard let enumerator = FileManager.default.enumerator(
        at: url,
        includingPropertiesForKeys: [.isRegularFileKey],
        options: [.skipsHiddenFiles]   // skips .DS_Store and ._* files
    ) else { return 0 }

    var count = 0
    for case let fileURL as URL in enumerator {
        if (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
            count += 1
        }
    }
    return count
}

// MARK: - Media durations

let mediaExtensions: Set<String> = [
    // audio
    "opus", "mp3", "m4a", "flac", "aac", "wav", "ogg", "oga", "wma", "aiff", "aif",
    // video
    "mp4", "m4v", "mov", "mkv", "avi", "webm", "wmv", "flv", "ts", "mpg", "mpeg"
]

/// GUI apps don't inherit your shell PATH, so check the usual Homebrew locations.
func findFFprobe() -> String? {
    let candidates = ["/opt/homebrew/bin/ffprobe", "/usr/local/bin/ffprobe", "/usr/bin/ffprobe"]
    return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
}

/// All media files at a URL: the file itself, or every media file inside a folder.
func mediaFiles(at url: URL) -> [URL] {
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return [] }

    if !isDir.boolValue {
        return mediaExtensions.contains(url.pathExtension.lowercased()) ? [url] : []
    }

    guard let enumerator = FileManager.default.enumerator(
        at: url,
        includingPropertiesForKeys: [.isRegularFileKey],
        options: [.skipsHiddenFiles]   // skips .DS_Store and ._* files
    ) else { return [] }

    var results: [URL] = []
    for case let fileURL as URL in enumerator {
        guard mediaExtensions.contains(fileURL.pathExtension.lowercased()) else { continue }
        if (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
            results.append(fileURL)
        }
    }
    return results
}

/// Duration in seconds via ffprobe, or 0 if it can't be read.
func mediaDuration(of url: URL, ffprobe: String) -> Double {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: ffprobe)
    process.arguments = ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", url.path]

    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice

    do { try process.run() } catch { return 0 }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()   // read before waiting
    process.waitUntilExit()

    let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return Double(text) ?? 0
}

/// 58h 35m  (under an hour: 3m 20s)
func formatDuration(_ seconds: Double) -> String {
    let total = Int(seconds.rounded())
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 { return String(format: "%dh %02dm", h, m) }
    return String(format: "%dm %02ds", m, s)
}

/// Total media duration and media file count for each URL. Call from a background thread.
func measureDurations(_ urls: [URL], ffprobe: String) -> ([Double], [Int]) {
    var perItem = [Double](repeating: 0, count: urls.count)
    var mediaCount = [Int](repeating: 0, count: urls.count)
    var allFiles: [URL] = []
    var owner: [Int] = []
    for (i, url) in urls.enumerated() {
        let files = mediaFiles(at: url)
        allFiles.append(contentsOf: files)
        owner.append(contentsOf: Array(repeating: i, count: files.count))
    }

    var durations = [Double](repeating: 0, count: allFiles.count)
    let lock = NSLock()
    DispatchQueue.concurrentPerform(iterations: allFiles.count) { i in
        let d = mediaDuration(of: allFiles[i], ffprobe: ffprobe)
        lock.lock()
        durations[i] = d
        lock.unlock()
    }

    for (i, d) in durations.enumerated() {
        perItem[owner[i]] += d
        mediaCount[owner[i]] += 1
    }
    return (perItem, mediaCount)
}

// MARK: - Finder comments
//
// Finder keeps a comment in the parent folder's .DS_Store and also copies it into an
// extended attribute on the file itself. It displays the .DS_Store copy, so we remove
// the extended attribute to keep the files' own metadata clean.

func appleScriptEscaped(_ text: String) -> String {
    text.replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
}

@discardableResult
func runAppleScript(_ source: String) -> Bool {
    var errorDict: NSDictionary?
    guard let script = NSAppleScript(source: source) else { return false }
    script.executeAndReturnError(&errorDict)
    return errorDict == nil
}

func removeCommentAttribute(_ path: String) {
    removexattr(path, "com.apple.metadata:kMDItemFinderComment", XATTR_NOFOLLOW)
}

/// Writes each comment through Finder. Returns the number that failed. Main thread only.
func setFinderComments(_ comments: [(path: String, text: String)]) -> Int {
    var failed = 0
    for (path, text) in comments {
        let ok = runAppleScript("""
        tell application "Finder"
            set comment of (POSIX file "\(appleScriptEscaped(path))" as alias) to "\(appleScriptEscaped(text))"
        end tell
        """)
        if ok { removeCommentAttribute(path) } else { failed += 1 }
    }
    // Second pass in case Finder adds the attribute late
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
        comments.forEach { removeCommentAttribute($0.path) }
    }
    return failed
}

/// Shows the Comments column in the front List View and sorts by it. Best effort.
func sortFinderByComments(_ sortMode: CopySortMode) {
    let column = "column id comment column of list view options of front Finder window"
    runAppleScript("""
    tell application "Finder"
        set visible of \(column) to true
        set sort column of list view options of front Finder window to \(column)
    end tell
    """)
    guard sortMode != .abc else { return }
    let direction = sortMode == .ascending ? "normal" : "reversed"
    runAppleScript("""
    tell application "Finder"
        set sort direction of \(column) to \(direction)
    end tell
    """)
}

/// Writes duration and/or file count into the Comments of the selected folders.
/// Folders only, so that nothing is ever written to the user's files.
func writeFinderComments(includeDurations: Bool, includeFileCount: Bool) {
    let sortMode = currentSortMode()
    let countFirst = sortMode == .fileCount
    let useCount = includeFileCount || countFirst

    guard includeDurations || useCount else {
        showErrorAlert(title: "Nothing to Write", message: "Check Folder File Count or Media Durations in the menu first.")
        return
    }

    var ffprobePath: String? = nil
    if includeDurations {
        guard let found = findFFprobe() else {
            showErrorAlert(title: "ffprobe Not Found", message: "Media durations need ffmpeg. Install it in Terminal with:\n\nbrew install ffmpeg")
            return
        }
        ffprobePath = found
    }

    guard let paths = getSelectedFolderPaths() else {
        showErrorAlert(
            title: "Comments Failed",
            message: "Could not read Finder's selection. Make sure Automation access is granted: System Settings → Privacy & Security → Automation → deselectfolders → Finder."
        )
        return
    }
    guard !paths.isEmpty else {
        showErrorAlert(title: "No Folder Selected", message: "Comments are only written to folders. Select one or more folders in Finder, then try again.")
        return
    }

    DispatchQueue.global(qos: .userInitiated).async {
        let urls = paths.map { URL(fileURLWithPath: $0) }
        var perItem = [Double](repeating: 0, count: urls.count)
        var mediaCount = [Int](repeating: 0, count: urls.count)
        if let ffprobe = ffprobePath {
            (perItem, mediaCount) = measureDurations(urls, ffprobe: ffprobe)
        }
        let fileCounts: [Int?] = useCount
            ? urls.map { folderFileCount(of: $0) }
            : Array(repeating: nil, count: urls.count)

        // Zero-pad to the widest value so the text sorts in numeric order
        let longest = Int((perItem.max() ?? 0).rounded())
        let hourWidth = String(longest / 3600).count
        let countWidth = String(fileCounts.compactMap { $0 }.max() ?? 0).count

        var comments: [(path: String, text: String)] = []
        for i in urls.indices {
            var duration = ""
            if mediaCount[i] > 0 {
                let t = Int(perItem[i].rounded())
                duration = longest >= 3600
                    ? String(format: "%0*dh %02dm", hourWidth, t / 3600, (t % 3600) / 60)
                    : String(format: "%02dm %02ds", t / 60, t % 60)
            }
            var count = ""
            if let c = fileCounts[i] {
                count = "(" + String(format: "%0*d", countWidth, c) + ")"
            }
            let parts = countFirst ? [count, duration] : [duration, count]
            let text = parts.filter { !$0.isEmpty }.joined(separator: " ")
            // Leave the comment alone on items with nothing to report
            if !text.isEmpty { comments.append((paths[i], text)) }
        }

        DispatchQueue.main.async {
            guard !comments.isEmpty else {
                NSSound.beep()
                return
            }
            let failed = setFinderComments(comments)
            if failed > 0 {
                showErrorAlert(title: "Comments Failed", message: "Could not write \(failed) of \(comments.count) comments.")
                return
            }
            sortFinderByComments(sortMode)
            NSSound(named: "Pop")?.play()
        }
    }
}

/// Empties the Comments of the selected folders. Selected files are left alone.
func clearFinderComments() {
    guard let paths = getSelectedFolderPaths() else {
        showErrorAlert(title: "Clear Failed", message: "Could not read Finder's selection. Check Automation access for Finder.")
        return
    }
    guard !paths.isEmpty else {
        showErrorAlert(title: "No Folder Selected", message: "Comments are only written to folders. Select one or more folders in Finder, then try again.")
        return
    }
    let failed = setFinderComments(paths.map { (path: $0, text: "") })
    if failed > 0 {
        showErrorAlert(title: "Clear Failed", message: "Could not clear \(failed) of \(paths.count) comments.")
    } else {
        NSSound(named: "Pop")?.play()
    }
}

/// One action for everything: names, optional sizes, media durations and folder file counts.
func copyFilenames(sizeMode: CopySizeMode, includeDurations: Bool, includeFileCount: Bool) {
    var ffprobePath: String? = nil
    if includeDurations {
        guard let found = findFFprobe() else {
            showErrorAlert(
                title: "ffprobe Not Found",
                message: "Media durations need ffmpeg. Install it in Terminal with:\n\nbrew install ffmpeg\n\nOr uncheck \"Media Durations\" in the menu."
            )
            return
        }
        ffprobePath = found
    }

    guard let paths = getSelectedItemPaths() else {
        showErrorAlert(
            title: "Copy Failed",
            message: "Could not read Finder's selection. Make sure Automation access is granted: System Settings → Privacy & Security → Automation → deselectfolders → Finder."
        )
        return
    }
    guard !paths.isEmpty else {
        NSSound.beep()
        return
    }

    let sortMode = currentSortMode()

    DispatchQueue.global(qos: .userInitiated).async {
        let urls = paths
            .map { URL(fileURLWithPath: $0) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        // Durations (only when enabled)
        var perItem = [Double](repeating: 0, count: urls.count)
        var mediaCount = [Int](repeating: 0, count: urls.count)

        if let ffprobe = ffprobePath {
            (perItem, mediaCount) = measureDurations(urls, ffprobe: ffprobe)
        }

        // Sizes: needed for display, or for sorting by size when durations are off
        let sortsByValue = sortMode == .descending || sortMode == .ascending
        let needSizes = sizeMode != .none || (!includeDurations && sortsByValue)
        var sizes = [UInt64](repeating: 0, count: urls.count)
        if needSizes {
            sizes = urls.map { totalSize(of: $0) }
        }

        // Folder file counts (nil for loose files)
        var fileCounts = [Int?](repeating: nil, count: urls.count)
        if includeFileCount || sortMode == .fileCount {
            fileCounts = urls.map { folderFileCount(of: $0) }
        }

        let decimal = (sizeMode == .decimal)

        var order = Array(urls.indices)   // already in name order
        if sortMode != .abc {
            order.sort { a, b in
                if sortMode == .fileCount {
                    // Most files first; loose files go after all folders
                    let countA = fileCounts[a] ?? -1
                    let countB = fileCounts[b] ?? -1
                    if countA != countB { return countA > countB }
                } else if includeDurations {
                    if perItem[a] != perItem[b] {
                        return sortMode == .descending ? perItem[a] > perItem[b] : perItem[a] < perItem[b]
                    }
                } else {
                    if sizes[a] != sizes[b] {
                        return sortMode == .descending ? sizes[a] > sizes[b] : sizes[a] < sizes[b]
                    }
                }
                return a < b
            }
        }

        var lines: [String] = []
        for i in order {
            let name = urls[i].lastPathComponent
            let sizeText = sizeMode == .none ? "" : formatSize(sizes[i], decimal: decimal)

            let parts: [String]
            if includeDurations {
                // duration name size
                let duration = mediaCount[i] == 0 ? "no media" : formatDuration(perItem[i])
                parts = [duration, name, sizeText]
            } else {
                // size name
                parts = [sizeText, name]
            }
            var line = parts.filter { !$0.isEmpty }.joined(separator: " ")
            if includeFileCount, let count = fileCounts[i] {
                line += " (\(count))"
            }
            lines.append(line)
        }

        // Total line (skipped when there is nothing to total)
        var totalParts: [String] = []
        if sizeMode != .none {
            let totalBytes = sizes.reduce(0, +)
            let binary = formatSize(totalBytes, decimal: false)
            let si = formatSize(totalBytes, decimal: true)
            totalParts.append(decimal ? "\(si) or \(binary)" : "\(binary) or \(si)")
        }
        if includeDurations {
            totalParts.append(formatDuration(perItem.reduce(0, +)))
        }
        if includeFileCount {
            // Files inside selected folders, plus selected loose files
            totalParts.append("(\(fileCounts.reduce(0) { $0 + ($1 ?? 1) }))")
        }
        if !totalParts.isEmpty {
            lines.append("Total " + totalParts.joined(separator: " "))
        }

        let text = applyReplacements(lines.joined(separator: "\n"))

        DispatchQueue.main.async {
            deliverOutput(text, baseName: "filenames")
        }
    }
}

func getSelectedFolderPaths() -> [String]? {
    let script = """
    tell application "Finder"
        set theSelection to selection
        set folderPaths to {}
        repeat with theItem in theSelection
            if (class of theItem is folder) then
                set end of folderPaths to (POSIX path of (theItem as alias))
            end if
        end repeat
        return folderPaths
    end tell
    """
    guard let appleScript = NSAppleScript(source: script) else { return nil }
    var errorDict: NSDictionary?
    let result = appleScript.executeAndReturnError(&errorDict)
    if errorDict != nil {
        return nil
    }

    var paths: [String] = []
    if result.numberOfItems > 0 {
        for i in 1...result.numberOfItems {
            if let item = result.atIndex(i), let str = item.stringValue {
                paths.append(str)
            }
        }
    }
    return paths
}

func showAccessibilityAlert() {
    let alert = NSAlert()
    alert.messageText = "Accessibility Permission Required"
    alert.informativeText = "Grant deselectfolders access in System Settings → Privacy & Security → Accessibility, then try again."
    alert.addButton(withTitle: "Open Settings")
    alert.addButton(withTitle: "Cancel")
    if alert.runModal() == .alertFirstButtonReturn {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

func showErrorAlert(title: String, message: String) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = title
    alert.informativeText = message
    alert.addButton(withTitle: "OK")
    alert.runModal()
}

func showInfoAlert(title: String, message: String) {
    let alert = NSAlert()
    alert.alertStyle = .informational
    alert.messageText = title
    alert.informativeText = message
    alert.addButton(withTitle: "OK")
    alert.runModal()
}

func isFolder(_ row: AXUIElement) -> Bool {
    var childrenValue: CFTypeRef?
    AXUIElementCopyAttributeValue(row, kAXChildrenAttribute as CFString, &childrenValue)
    guard let cells = childrenValue as? [AXUIElement] else { return false }
    for cell in cells {
        var cellChildren: CFTypeRef?
        AXUIElementCopyAttributeValue(cell, kAXChildrenAttribute as CFString, &cellChildren)
        guard let children = cellChildren as? [AXUIElement] else { continue }
        for child in children {
            var roleValue: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleValue)
            if let role = roleValue as? String, role == "AXDisclosureTriangle" {
                return true
            }
        }
    }
    return false
}

func getRowName(_ row: AXUIElement) -> String? {
    var childrenValue: CFTypeRef?
    AXUIElementCopyAttributeValue(row, kAXChildrenAttribute as CFString, &childrenValue)
    guard let cells = childrenValue as? [AXUIElement] else { return nil }
    for cell in cells {
        var cellChildren: CFTypeRef?
        AXUIElementCopyAttributeValue(cell, kAXChildrenAttribute as CFString, &cellChildren)
        guard let children = cellChildren as? [AXUIElement] else { continue }
        for child in children {
            var roleValue: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleValue)
            if let role = roleValue as? String, role == "AXTextField" {
                var valueRef: CFTypeRef?
                AXUIElementCopyAttributeValue(child, kAXValueAttribute as CFString, &valueRef)
                return valueRef as? String
            }
        }
    }
    return nil
}

func fileExtension(of name: String) -> String? {
    let parts = name.split(separator: ".")
    guard parts.count > 1 else { return nil }
    return parts.last?.lowercased()
}

func findAllOutlines(in element: AXUIElement, results: inout [AXUIElement]) {
    var roleValue: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleValue)
    if let role = roleValue as? String, role == "AXOutline" {
        results.append(element)
    }
    var childrenValue: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenValue)
    guard let children = childrenValue as? [AXUIElement] else { return }
    for child in children {
        findAllOutlines(in: child, results: &results)
    }
}

// MARK: - Preferences for the Copy Filenames action

enum CopySortMode: String {
    case abc, descending, ascending, fileCount
}

enum CopySizeMode: String {
    case none, binary, decimal
}

func currentSizeMode() -> CopySizeMode {
    CopySizeMode(rawValue: UserDefaults.standard.string(forKey: "copySizeMode") ?? "") ?? .binary
}

func currentIncludeDurations() -> Bool {
    UserDefaults.standard.bool(forKey: "copyDurations")
}

func currentIncludeFileCount() -> Bool {
    UserDefaults.standard.bool(forKey: "copyFileCount")
}

// MARK: - Output search and replace

let replacementRowCount = 3
let replacementsKey = "outputReplacements"

func savedReplacements() -> [(find: String, replace: String)] {
    let raw = UserDefaults.standard.array(forKey: replacementsKey) as? [[String]] ?? []
    return raw.compactMap { $0.count == 2 ? (find: $0[0], replace: $0[1]) : nil }
}

func saveReplacements(_ pairs: [(find: String, replace: String)]) {
    UserDefaults.standard.set(pairs.map { [$0.find, $0.replace] }, forKey: replacementsKey)
}

/// Replacements applied in row order; rows with an empty Find are skipped.
/// Special characters in Find, everything else is plain text:
///   *  any text on the same line: as little as possible, or the rest of the line when it ends the search
///   ^  as the first character: start of a line
///   $  as the last character: end of a line
func applyReplacements(_ text: String) -> String {
    savedReplacements().reduce(text) { result, pair in
        var find = pair.find
        guard !find.isEmpty else { return result }

        let atStart = find.hasPrefix("^")
        if atStart { find.removeFirst() }
        let atEnd = find.hasSuffix("$")
        if atEnd { find.removeLast() }

        guard atStart || atEnd || find.contains("*") else {
            return result.replacingOccurrences(of: find, with: pair.replace, options: .literal)
        }

        // Escape everything between the asterisks so it stays plain text
        var body = find
            .components(separatedBy: "*")
            .map { NSRegularExpression.escapedPattern(for: $0) }
            .joined(separator: ".*?")
        if find.hasSuffix("*") { body.removeLast() }   // trailing .*? becomes .*

        // (?m) makes ^ and $ apply to each line rather than the whole output
        let pattern = "(?m)" + (atStart ? "^" : "") + body + (atEnd ? "$" : "")

        return result.replacingOccurrences(
            of: pattern,
            with: NSRegularExpression.escapedTemplate(for: pair.replace),
            options: .regularExpression)
    }
}

// MARK: - Output delivery (clipboard + optional TextEdit)

func deliverOutput(_ text: String, baseName: String) {
    // Always copy to the clipboard
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)

    guard UserDefaults.standard.bool(forKey: "openInTextEdit") else {
        NSSound(named: "Pop")?.play()
        return
    }

    let formatter = DateFormatter()
    formatter.dateFormat = "yyyyMMdd_HHmmss"
    let fileName = "\(baseName).\(formatter.string(from: Date())).txt"
    let fileURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(fileName)

    do {
        try text.write(to: fileURL, atomically: true, encoding: .utf8)
    } catch {
        showErrorAlert(title: "Could Not Open TextEdit", message: error.localizedDescription)
        return
    }

    NSWorkspace.shared.open(
        [fileURL],
        withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"),
        configuration: NSWorkspace.OpenConfiguration(),
        completionHandler: nil
    )
}

func currentSortMode() -> CopySortMode {
    CopySortMode(rawValue: UserDefaults.standard.string(forKey: "copySortMode") ?? "") ?? .abc
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
