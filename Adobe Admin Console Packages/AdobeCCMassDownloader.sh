#!/bin/zsh

# Script to mass download Adobe packages
# Requires: Adobe Admin Console Downloader disk images in the downloads folder,
#           Xcode Command Line Tools (swiftc), and Accessibility permission for this terminal.

# A glob with no matches expands to nothing (zsh would otherwise abort); empty results are checked below
setopt null_glob

helperDir=""
trap '[ -n "$helperDir" ] && rm -rf "$helperDir"' EXIT
pids=()
volumes=()
ejectFailed=0

# --- cleanup functions (begin)
# True only for a process that is still a live Adobe Package Downloader. This keeps us from signalling
# a recycled PID (the helper has already quit each downloader as it finished) and treats zombies as gone.
isOurDownloader() {
    [[ "$(ps -o command= -p "$1" 2>/dev/null)" == *"Adobe Package Downloader.app"* ]]
}

waitForReturn() {
    read -r "?Press Return when all downloads are complete..." || exit 1
}

# Quit only the downloader processes this script launched that are still running, and wait for them to exit
quitDownloaders() {
    local p
    for p in "${pids[@]}"; do
        isOurDownloader "$p" && kill "$p" 2>/dev/null
    done
    for _ in $(seq 1 10); do
        local alive=0
        for p in "${pids[@]}"; do isOurDownloader "$p" && alive=1; done
        [ "$alive" -eq 0 ] && break
        sleep 1
    done
}

# Eject all downloader disk images; sets ejectFailed when one will not go
ejectVolumes() {
    local v
    ejectFailed=0
    for v in "${volumes[@]}"; do
        if ! /usr/bin/hdiutil detach "$v" >/dev/null 2>&1; then
            sleep 2
            if ! /usr/bin/hdiutil detach -force "$v" >/dev/null 2>&1; then
                echo "WARNING: could not eject '$v'"
                ejectFailed=1
            fi
        fi
    done
}

# Ctrl-C (or a termination signal) after the downloaders were launched cancels the whole run:
# quit every downloader, eject the disk images, keep the DMGs, exit 130.
cancelRun() {
    trap '' INT TERM   # a second Ctrl-C must not interrupt the clean-up
    echo
    echo "Cancelled. Quitting the downloaders and ejecting the disk images..."
    quitDownloaders
    ejectVolumes
    echo "Any download that had not finished left an incomplete .pkg in the folder the downloader saves to; delete those before importing."
    echo "Your *_Downloader.dmg files have been kept."
    exit 130
}
# --- cleanup functions (end)

#Ask for the path of the Download folder
downloadsFolderPath=""
read -r "downloadsFolderPath?Drag in the default Download folder (the one with all the Admin Console Downloader disk images) and press Return (or just press Return for ~/Downloads): " || exit 1
# Terminal escapes dragged-in paths with backslashes and adds a trailing space
downloadsFolderPath=${downloadsFolderPath//\\/}
downloadsFolderPath=${downloadsFolderPath%"${downloadsFolderPath##*[![:space:]]}"}
downloadsFolderPath=${downloadsFolderPath/#\~/$HOME}
if [ -z "${downloadsFolderPath}" ]
then
    downloadsFolderPath="$HOME/Downloads"
fi
if [ ! -d "$downloadsFolderPath" ]; then
    echo "ERROR: '$downloadsFolderPath' is not a folder."
    exit 1
fi

#Collect the disk images
dmgs=()
for f in "$downloadsFolderPath"/*_Downloader.dmg; do
    [ -f "$f" ] && dmgs+=("$f")
done
if [ ${#dmgs[@]} -eq 0 ]; then
    echo "ERROR: no *_Downloader.dmg files found in '$downloadsFolderPath'."
    exit 1
fi

#Unmount any existing Adobe Package Downloader volumes first
for v in /Volumes/Adobe\ Package\ Downloader*; do
    [ -d "$v" ] && diskutil unmount force "$v" >/dev/null 2>&1
done

#Mount all found disk images
mounted=0
for f in "${dmgs[@]}"; do
    if /usr/bin/hdiutil attach -noverify "$f" >/dev/null 2>&1; then
        mounted=$((mounted + 1))
    else
        echo "WARNING: failed to mount '$f'"
    fi
done

#Wait (up to 20s) for every volume to appear
for _ in $(seq 1 20); do
    count=0
    for v in /Volumes/Adobe\ Package\ Downloader*; do
        [ -d "$v/Adobe Package Downloader.app" ] && count=$((count + 1))
    done
    [ "$count" -ge "$mounted" ] && break
    sleep 1
done
if [ "$count" -ne "${#dmgs[@]}" ]; then
    echo "WARNING: ${#dmgs[@]} disk images found but $count downloader volumes mounted."
    read -r "ans?Continue anyway? (y/n): " || exit 1
    [[ "$ans" =~ ^[Yy] ]] || exit 1
fi

#Open the downloader app for every volume, remembering exactly which PIDs we started
for v in /Volumes/Adobe\ Package\ Downloader*; do
    app="$v/Adobe Package Downloader.app"
    [ -d "$app" ] || continue
    volumes+=("$v")
    # The binary name varies between releases (Install / AdobePackageDownloader)
    exeName=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist" 2>/dev/null)
    exe="$app/Contents/MacOS/$exeName"
    if [ -z "$exeName" ] || [ ! -x "$exe" ]; then
        exe=$(find "$app/Contents/MacOS" -type f -perm -111 | head -1)
    fi
    if [ -z "$exe" ]; then
        echo "WARNING: no executable found in '$app'"
        continue
    fi
    "$exe" >/dev/null 2>&1 &
    pids+=($!)
    disown
done
if [ ${#pids[@]} -eq 0 ]; then
    echo "ERROR: no downloaders were launched."
    exit 1
fi
echo "Launched downloader PIDs: ${pids[*]}"

# The windows take a few seconds to load; the helper below waits for each one and presses Continue as it appears.

# --- helper section (begin)
trap cancelRun INT TERM   # from here on, Ctrl-C cancels the whole run

# Build a tiny helper that presses "Continue" via the Accessibility API addressed by PID.
# (System Events resolves clicks by process NAME, and all downloaders share one name,
#  so every click landed in the same window.)
helperDir=$(mktemp -d)
cat > "$helperDir/clicker.swift" <<'SWIFT'
import ApplicationServices
import Foundation

func attr(_ e: AXUIElement, _ a: String) -> AnyObject? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success else { return nil }
    return v
}
func str(_ e: AXUIElement, _ a: String) -> String {
    if let s = attr(e, a) as? String { return s }
    return ""
}
func descendants(_ e: AXUIElement) -> [AXUIElement] {
    var out: [AXUIElement] = []
    for c in (attr(e, "AXChildren") as? [AXUIElement]) ?? [] {
        out.append(c)
        out.append(contentsOf: descendants(c))
    }
    return out
}

// ---- Window state ------------------------------------------------------------
enum Phase: String { case waiting, downloading, verifying, complete, failed }

struct WindowState {
    var phase: Phase = .waiting
    var percent: Int? = nil
    var eta = ""
    var title = ""
    var savedPath = ""
    var checksum = ""
    var message = ""      // error text shown on a failed download
    var hasContinue = false
}

func percentIn(_ s: String) -> Int? {
    guard let open = s.firstIndex(of: "("), let pct = s.firstIndex(of: "%"), open < pct else { return nil }
    return Int(s[s.index(after: open)..<pct])
}

// Pure: turns the (role, text) pairs found in one downloader window into a WindowState.
func classify(_ texts: [(role: String, name: String)]) -> WindowState {
    var st = WindowState()
    var isComplete = false, isVerifying = false, isDownloading = false, isFailed = false
    var rest: [String] = []
    let boilerplate = ["SHA-256", "Package successfully", "Your ", "Click below", "Calculating", "Adobe Package Downloader",
                       "Proxy authentication", "Download Options", "Initiating download"]
    for (role, raw) in texts {
        let name = raw.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { continue }
        if role == "AXButton" {
            if name == "Continue" { st.hasContinue = true }
            continue
        }
        if name == "Download Complete" { isComplete = true }
        else if name.hasPrefix("Download Failed") { isFailed = true }
        else if name.hasPrefix("Verifying package") { isVerifying = true; st.percent = percentIn(name) ?? st.percent }
        else if name.hasPrefix("Downloading (") { isDownloading = true; st.percent = percentIn(name) ?? st.percent }
        else if name.hasPrefix("Saved: ") { st.savedPath = String(name.dropFirst(7)) }
        else if name.count == 64 && name.allSatisfy({ $0.isHexDigit }) { st.checksum = name }
        else if name.hasSuffix(" left") || name == "finishing up" { st.eta = name }
        else if boilerplate.contains(where: { name.hasPrefix($0) }) { continue }
        else { rest.append(name) }
    }
    if isComplete { st.phase = .complete; st.percent = 100 }
    else if isFailed { st.phase = .failed }
    else if isVerifying { st.phase = .verifying }
    else if isDownloading { st.phase = .downloading }
    // Titles look like "Dreamweaver(21.8.3)"; prefer the first text with "(<digit>", else the first leftover text.
    st.title = rest.first(where: { $0.range(of: #"^\S.*\(\d"#, options: .regularExpression) != nil }) ?? rest.first ?? ""
    st.message = rest.filter { $0 != st.title }.joined(separator: " ")
    return st
}

func describe(_ s: WindowState) -> String {
    let pct = s.percent.map { String($0) } ?? "-"
    return "\(s.phase.rawValue) \(pct) \(s.title.isEmpty ? "-" : s.title) | continue=\(s.hasContinue) saved=\(s.savedPath.isEmpty ? "-" : s.savedPath)"
}

// --selftest <fixtures>: prints "<scenario>: <describe(classify(texts))>" for every fixture block.
func runSelftest(_ path: String) -> Never {
    guard let content = try? String(contentsOfFile: path, encoding: .utf8) else {
        print("cannot read \(path)"); exit(2)
    }
    var name = ""
    var texts: [(role: String, name: String)] = []
    for line in content.components(separatedBy: "\n") {
        if line.hasPrefix("# expect:") {
            print("\(name): \(describe(classify(texts)))")
            name = ""; texts = []
            continue
        }
        if line.hasPrefix("# ") {
            let n = String(line.dropFirst(2))
            if n.range(of: "^[a-z][a-z0-9-]*$", options: .regularExpression) != nil { name = n; texts = [] }
            continue
        }
        if let bar = line.firstIndex(of: "|") {
            let role = line[..<bar].trimmingCharacters(in: .whitespaces)
            let text = line[line.index(after: bar)...].trimmingCharacters(in: .whitespaces)
            texts.append((role: role, name: text))
        }
    }
    exit(0)
}

// ---- Dashboard ---------------------------------------------------------------
struct Row {
    var pid: pid_t
    var state = WindowState()
    var lastPercentChange: Date
    var stalled = false
    var exited = false
    var done = false
}

func isStalled(lastChange: Date, now: Date, threshold: TimeInterval) -> Bool {
    return now.timeIntervalSince(lastChange) > threshold
}

// Unicode bars and ellipsis count as "wide" in terminals set to treat ambiguous-width characters as double;
// AACP_ASCII=1 switches the dashboard to plain ASCII for those.
var asciiOnly = false
func glyph(_ unicode: String, _ ascii: String) -> String {
    return asciiOnly ? ascii : unicode
}

func bar(_ pct: Int, width: Int = 16) -> String {
    let filled = max(0, min(100, pct)) * width / 100
    return "[" + String(repeating: glyph("█", "#"), count: filled) + String(repeating: glyph("░", "-"), count: width - filled) + "]"
}

// Shorten a title to `width` characters. A trailing version "(21.8.3)" is kept and the product name is
// trimmed instead, so "Substance 3D Designer(16.1.0)" stays recognisable.
func fitTitle(_ t: String, _ width: Int) -> String {
    if t.count <= width { return t }
    if let open = t.lastIndex(of: "(") {
        let version = String(t[open...])
        if version.count < width - 2 {
            return String(t[..<open].prefix(width - version.count - 1)) + glyph("…", "~") + version
        }
    }
    return String(t.prefix(width - 1)) + glyph("…", "~")
}

func pad(_ s: String, _ width: Int) -> String {
    return s + String(repeating: " ", count: max(0, width - s.count))
}

func clock(_ t: TimeInterval) -> String {
    let secs = Int(t)
    if secs >= 3600 { return String(format: "%d:%02d:%02d", secs / 3600, (secs % 3600) / 60, secs % 60) }
    return String(format: "%02d:%02d", secs / 60, secs % 60)
}

func rowTitle(_ r: Row) -> String {
    return r.state.title.isEmpty ? "PID \(r.pid)" : r.state.title
}

// Two downloaders for the same title (another platform or language) would look identical: add the PID.
func duplicateTitles(_ rows: [Row]) -> Set<String> {
    var seen = Set<String>(), dups = Set<String>()
    for r in rows where !r.state.title.isEmpty {
        if !seen.insert(r.state.title).inserted { dups.insert(r.state.title) }
    }
    return dups
}

func displayName(_ r: Row, _ dups: Set<String>) -> String {
    return dups.contains(r.state.title) ? "\(r.state.title) #\(r.pid)" : rowTitle(r)
}

func rowPercent(_ r: Row) -> Int {
    return r.done ? 100 : (r.state.percent ?? 0)
}

func rowLabel(_ r: Row) -> String {
    if r.done { return glyph("done ✔", "done") }
    if r.exited { return "exited" }
    if r.state.phase == .failed { return "failed" }
    if r.stalled { return "stalled" }
    if r.state.phase == .waiting { return r.state.hasContinue ? "ready" : "loading" }   // no progress shown yet
    return r.state.phase.rawValue
}

// One row of the dashboard, cut to fit `width` columns. The title column adapts so that, in an 80 column
// window, the longest row (title, bar, label and a time estimate) still fits; if it does not, the estimate
// goes first and then the end of the line.
func rowLine(_ r: Row, width: Int, dups: Set<String> = []) -> String {
    let live = !r.done && !r.exited && !r.stalled && r.state.phase != .failed
    let titleWidth = max(16, min(30, width - 1 - 56))
    let suffix = dups.contains(r.state.title) ? " #\(r.pid)" : ""
    let name = fitTitle(rowTitle(r), titleWidth - suffix.count) + suffix
    let base = " \(pad(name, titleWidth)) \(bar(rowPercent(r))) \(String(format: "%3d", rowPercent(r)))%  \(rowLabel(r))"
    let eta = live ? r.state.eta : ""
    let full = eta.isEmpty ? base : base + "  \(eta)"
    return String((full.count <= width - 1 ? full : base).prefix(width - 1))
}

// A stick man waiting for the downloads. He stands, and every eighth second glances at his watch for two;
// when everything is finished he cheers. Plain ASCII, so it is fine with AACP_ASCII=1 too.
func waiterPose(elapsed: TimeInterval, allDone: Bool) -> [String] {
    if allDone { return ["  \\O/", "   |       all done!", "  / \\"] }
    if (Int(elapsed) / 2) % 4 == 3 { return ["   O", "  /|\\_[o]   is it done yet?", "  / \\"] }
    return ["   O", "  /|\\      still waiting...", "  / \\"]
}

// Pure: the dashboard text. With tty, every line starts with "erase line"; the caller moves the cursor up.
// When the rows do not fit in `height` lines, finished rows are hidden first, then the rest are cut off.
func render(_ rows: [Row], elapsed: TimeInterval, tty: Bool, width: Int = 80, height: Int = Int.max) -> String {
    let erase = tty ? "\u{1B}[2K" : ""
    let doneCount = rows.filter { $0.done }.count
    let overall = rows.isEmpty ? 0 : rows.map { rowPercent($0) }.reduce(0, +) / rows.count
    let header = String("Adobe CC downloads    \(doneCount)/\(rows.count) complete".prefix(width - 1))
    let overallLine = String(" Overall \(bar(overall)) \(String(format: "%3d", overall))%   elapsed \(clock(elapsed))".prefix(width - 1))
    let maxLines = height == Int.max ? Int.max : max(1, height - 1)   // never fill the last line: it would scroll
    if maxLines < 4 {   // far too small for rows: just the totals (or only the overall line in a one or two line window)
        let tiny = maxLines >= 2 ? [header, overallLine] : [overallLine]
        return tiny.map { erase + $0 + "\n" }.joined()
    }
    let dups = duplicateTitles(rows)
    var shown = rows
    var hidden = 0
    if maxLines != Int.max && rows.count + 2 > maxLines {
        let capacity = maxLines - 3
        shown = Array((rows.filter { !$0.done } + rows.filter { $0.done }).prefix(capacity))
        hidden = rows.count - shown.count
    }
    var lines = [header]
    lines += shown.map { rowLine($0, width: width, dups: dups) }
    if hidden > 0 { lines.append(String(" ... \(hidden) more not shown (window too small)".prefix(width - 1))) }
    lines.append(overallLine)
    // The stick man goes under the bars, on a terminal, and only when there are spare lines for him
    let pose = waiterPose(elapsed: elapsed, allDone: !rows.isEmpty && rows.allSatisfy { $0.done })
    if tty && lines.count + 1 + pose.count <= maxLines {
        lines.append("")
        lines += pose.map { String($0.prefix(width - 1)) }
    }
    return lines.map { erase + $0 + "\n" }.joined()
}

// Pure: changes whenever the window shows progress. The time estimate is included so a slow download whose
// whole-number percent barely moves (but whose estimate does) is not mistaken for a stalled one.
func progressKey(_ st: WindowState) -> String {
    return "\(st.phase.rawValue)-\(st.percent ?? -1)-\(st.eta)"
}

// Pure: press Continue when it is showing and was never pressed, or was pressed `interval` seconds ago
// and is still there (the window was probably not ready for the first press).
// If the window changed since the press (for example to a proxy prompt) the press did something, so do not repeat it.
func shouldPressContinue(hasContinue: Bool, lastPress: Date?, now: Date, interval: TimeInterval, sameScreen: Bool = true) -> Bool {
    guard hasContinue else { return false }
    guard let last = lastPress else { return true }
    return sameScreen && now.timeIntervalSince(last) >= interval
}

// Pure: the line to print when output is not a terminal, or nil when nothing changed since `last`.
// A line is also printed when a title first becomes known, so a log never leaves a PID without a name.
func logLine(_ r: Row, elapsed: TimeInterval, last: String?, dups: Set<String> = []) -> (line: String?, key: String) {
    let key = "\(displayName(r, dups)): \(rowLabel(r))"
    if key == last { return (nil, key) }
    return ("[\(clock(elapsed))] \(key) \(rowPercent(r))%", key)
}

// Pure: the per-row update for one tick. Never kills or touches a row that is already done or exited;
// asks for a kill only when the window itself says "Download Complete".
func step(_ row: Row, texts: [(role: String, name: String)], gone: Bool, now: Date, previousKey: String?,
          threshold: TimeInterval) -> (row: Row, key: String?, kill: Bool) {
    var r = row
    if r.done || r.exited { return (r, previousKey, false) }
    if gone { r.exited = true; return (r, previousKey, false) }
    if texts.isEmpty {   // a live window that could not be read (timeout, or still opening): keep what we knew
        r.stalled = r.state.phase != .failed && isStalled(lastChange: r.lastPercentChange, now: now, threshold: threshold)
        return (r, previousKey, false)
    }
    var st = classify(texts)
    if st.title.isEmpty { st.title = r.state.title }
    let key = progressKey(st)   // any change resets the stall clock
    if key != previousKey { r.lastPercentChange = now }
    r.state = st
    r.stalled = st.phase != .failed && isStalled(lastChange: r.lastPercentChange, now: now, threshold: threshold)
    if st.phase == .complete {
        r.done = true
        r.stalled = false
        return (r, key, true)
    }
    return (r, key, false)
}

// Pure: after a long gap between ticks (the Mac slept, or the terminal was suspended) the wall clock has run on
// but the downloads were paused too, so nothing may count as stalled yet: restart every stall clock.
func resumeAfterGap(_ rows: [Row], lastTick: Date, now: Date, maxGap: TimeInterval) -> [Row] {
    guard now.timeIntervalSince(lastTick) > maxGap else { return rows }
    return rows.map { row in
        if row.done || row.exited { return row }
        var r = row
        r.lastPercentChange = now
        r.stalled = false
        return r
    }
}

// Pure: stop when everything is done, or everything left is stalled or has exited (never wait forever).
func shouldStop(_ rows: [Row]) -> Bool {
    let active = rows.filter { !$0.done }
    return active.isEmpty || active.allSatisfy { $0.stalled || $0.exited || $0.state.phase == .failed }
}

// Without Accessibility trust every window read comes back empty, so nothing could be monitored.
func trustExitStatus(_ trusted: Bool) -> Int32? {
    return trusted ? nil : 2
}

func terminalSize() -> (cols: Int, rows: Int) {
    var ws = winsize()
    if ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) == 0 && ws.ws_col > 0 && ws.ws_row > 0 {
        return (Int(ws.ws_col), Int(ws.ws_row))
    }
    return (80, 24)
}

func matchCount(_ pattern: String, in s: String) -> Int {
    guard let re = try? NSRegularExpression(pattern: pattern) else { return -1 }
    return re.numberOfMatches(in: s, range: NSRange(s.startIndex..., in: s))
}

// --selftest-render: facts about render()/isStalled() for three fixed rows.
func runRenderSelftest() -> Never {
    let now = Date()
    var a = WindowState(); a.phase = .downloading; a.percent = 63; a.title = "Photoshop(27.1)"; a.eta = "2-4 minutes left"
    var b = WindowState(); b.phase = .verifying; b.percent = 96; b.title = "Illustrator(30.0)"
    var c = WindowState(); c.phase = .complete; c.percent = 100; c.title = "Dreamweaver(21.8.3)"
    let rows = [Row(pid: 1, state: a, lastPercentChange: now),
                Row(pid: 2, state: b, lastPercentChange: now),
                Row(pid: 3, state: c, lastPercentChange: now, done: true)]
    let plain = render(rows, elapsed: 252, tty: false)
    let tty = render(rows, elapsed: 252, tty: true)
    print("render-count: \(plain.contains("1/3 complete"))")
    print("render-bars: \(matchCount("\\[[█░]{16}\\]", in: plain))")
    print("render-bar-63: \(plain.contains("[██████████░░░░░░]"))")
    print("render-escape-notty: \(plain.contains("\u{1B}"))")
    print("render-escape-tty: \(tty.contains("\u{1B}"))")
    print("stalled-299: \(isStalled(lastChange: now.addingTimeInterval(-299), now: now, threshold: 300))")
    print("stalled-301: \(isStalled(lastChange: now.addingTimeInterval(-301), now: now, threshold: 300))")

    // Narrow terminal: no line may reach 80 columns (it would wrap)
    let narrow = render(rows, elapsed: 252, tty: true, width: 80, height: 24)
        .components(separatedBy: "\n").map { $0.replacingOccurrences(of: "\u{1B}[2K", with: "") }
    print("render-width-fits: \(narrow.allSatisfy { $0.count <= 79 })")

    // 24 rows in a 24-line window: 20 unfinished rows + header + note + overall = 23 lines, finished rows hidden
    var many: [Row] = []
    for n in 1...24 {
        var st = WindowState(); st.title = "Title\(n)(1.0)"
        if n > 20 { st.phase = .complete; st.percent = 100; many.append(Row(pid: pid_t(n), state: st, lastPercentChange: now, done: true)) }
        else { st.phase = .downloading; st.percent = 10; st.eta = "2-4 minutes left"; many.append(Row(pid: pid_t(n), state: st, lastPercentChange: now)) }
    }
    let compact = render(many, elapsed: 5, tty: true, width: 80, height: 24)
    print("render-compact-lines: \(compact.split(separator: "\n").count)")
    print("render-compact-hides-done: \(!compact.contains("Title21(1.0)") && compact.contains("Title1(1.0)"))")
    print("render-compact-note: \(compact.contains("4 more not shown"))")

    // 80 columns: a row with a time estimate must still show the estimate
    var withEta = WindowState(); withEta.phase = .downloading; withEta.percent = 63; withEta.title = "Photoshop(27.1)"; withEta.eta = "2-4 minutes left"
    let r80 = render([Row(pid: 1, state: withEta, lastPercentChange: now)], elapsed: 5, tty: false, width: 80)
    print("render-eta-fits-80: \(r80.contains("2-4 minutes left") && r80.components(separatedBy: "\n").allSatisfy { $0.count <= 79 })")
    var longTitle = WindowState(); longTitle.phase = .downloading; longTitle.percent = 5; longTitle.title = "Substance 3D Designer(16.1.0)"
    let rl = render([Row(pid: 1, state: longTitle, lastPercentChange: now)], elapsed: 1, tty: false, width: 80)
    print("render-titles-keep-version: \(rl.contains("(16.1.0)"))")
    var twin = WindowState(); twin.phase = .downloading; twin.percent = 5; twin.title = "Audition(26.5.4)"
    let rd = render([Row(pid: 11, state: twin, lastPercentChange: now), Row(pid: 12, state: twin, lastPercentChange: now)], elapsed: 1, tty: false, width: 80)
    print("render-duplicate-titles: \(rd.contains("#11") && rd.contains("#12"))")
    print("render-tiny-height: \(render(rows, elapsed: 1, tty: false, width: 80, height: 3).split(separator: "\n").count)")
    asciiOnly = true
    let ascii = render(rows, elapsed: 252, tty: false, width: 80)
    asciiOnly = false
    print("render-ascii: \(ascii.unicodeScalars.allSatisfy { $0.value < 128 })")
    print("clock-minutes: \(clock(125))")
    print("clock-hours: \(clock(3725))")

    // the stick man
    let withArt = render(rows, elapsed: 0, tty: true, width: 80, height: 24)
    print("art-shown-with-room: \(withArt.contains("/|\\") && withArt.contains("still waiting..."))")
    print("art-hidden-when-tight: \(!compact.contains("/|\\"))")
    print("art-hidden-not-tty: \(!render(rows, elapsed: 0, tty: false, width: 80, height: 24).contains("/|\\"))")
    let watch = render(rows, elapsed: 6, tty: true, width: 80, height: 24)
    print("art-two-poses: \(watch.contains("is it done yet?") && !withArt.contains("is it done yet?"))")
    var allDoneRows = rows
    for i in allDoneRows.indices { allDoneRows[i].done = true }
    print("art-done-pose: \(render(allDoneRows, elapsed: 0, tty: true, width: 80, height: 24).contains("all done!"))")
    asciiOnly = true
    let artAscii = render(rows, elapsed: 6, tty: true, width: 80, height: 24).replacingOccurrences(of: "\u{1B}[2K", with: "")
    asciiOnly = false
    print("art-ascii: \(artAscii.unicodeScalars.allSatisfy { $0.value < 128 })")
    let narrowArt = render(rows, elapsed: 6, tty: true, width: 30, height: 24)
        .components(separatedBy: "\n").map { $0.replacingOccurrences(of: "\u{1B}[2K", with: "") }
    print("art-width-fits: \(narrowArt.allSatisfy { $0.count <= 29 })")
    exit(0)
}

// --selftest-step: facts about step(), shouldStop() and trustExitStatus().
func runStepSelftest() -> Never {
    let now = Date()
    let dl: [(role: String, name: String)] = [("AXStaticText", "Downloading (50%)"), ("AXStaticText", "Photoshop(27.1)")]
    let ver: [(role: String, name: String)] = [("AXStaticText", "Verifying package (98%)"), ("AXStaticText", "Photoshop(27.1)")]
    let wait: [(role: String, name: String)] = [("AXButton", "Continue")]
    let comp: [(role: String, name: String)] = [("AXStaticText", "Download Complete"), ("AXStaticText", "Photoshop(27.1)")]
    func fresh(_ ageSeconds: TimeInterval = 0, title: String = "") -> Row {
        var st = WindowState(); st.title = title
        return Row(pid: 1, state: st, lastPercentChange: now.addingTimeInterval(-ageSeconds))
    }
    func show(_ name: String, _ r: (row: Row, key: String?, kill: Bool)) {
        print("\(name): kill=\(r.kill) done=\(r.row.done)")
    }
    show("step-complete", step(fresh(), texts: comp, gone: false, now: now, previousKey: nil, threshold: 300))
    show("step-verifying", step(fresh(), texts: ver, gone: false, now: now, previousKey: nil, threshold: 300))
    show("step-waiting", step(fresh(), texts: wait, gone: false, now: now, previousKey: nil, threshold: 300))
    let g = step(fresh(), texts: [], gone: true, now: now, previousKey: nil, threshold: 300)
    print("step-gone: kill=\(g.kill) exited=\(g.row.exited) done=\(g.row.done)")
    var already = fresh(); already.done = true
    print("step-done-row-complete-again: kill=\(step(already, texts: comp, gone: false, now: now, previousKey: "complete-100", threshold: 300).kill)")
    let dlKey = progressKey(classify(dl))
    let same = step(fresh(301), texts: dl, gone: false, now: now, previousKey: dlKey, threshold: 300)
    print("step-stall-same-key-301s: stalled=\(same.row.stalled)")
    let moved = step(fresh(301), texts: [("AXStaticText", "Downloading (51%)")], gone: false, now: now, previousKey: dlKey, threshold: 300)
    print("step-stall-progress-resets: stalled=\(moved.row.stalled)")
    let etaA: [(role: String, name: String)] = dl + [("AXStaticText", "2-4 minutes left")]
    let etaB: [(role: String, name: String)] = dl + [("AXStaticText", "3-5 minutes left")]
    let etaMoved = step(fresh(301), texts: etaB, gone: false, now: now, previousKey: progressKey(classify(etaA)), threshold: 300)
    print("step-stall-eta-change-resets: stalled=\(etaMoved.row.stalled)")
    let kept = step(fresh(title: "Photoshop(27.1)"), texts: [("AXStaticText", "Downloading (10%)")], gone: false, now: now, previousKey: nil, threshold: 300)
    print("step-title-kept: \(kept.row.state.title)")
    var known = WindowState(); known.phase = .downloading; known.percent = 50; known.title = "Photoshop(27.1)"
    let empty = step(Row(pid: 1, state: known, lastPercentChange: now.addingTimeInterval(-301)), texts: [], gone: false,
                     now: now, previousKey: "k", threshold: 300)
    print("step-empty-read: phase=\(empty.row.state.phase.rawValue) key-kept=\(empty.key == "k") stalled=\(empty.row.stalled)")
    print("title-ignores-screen-headers: \(classify([("AXStaticText", "Proxy authentication required"), ("AXStaticText", "Dreamweaver(21.8.3)"), ("AXButton", "Continue")]).title)")

    print("continue-first: \(shouldPressContinue(hasContinue: true, lastPress: nil, now: now, interval: 10))")
    print("continue-too-soon: \(shouldPressContinue(hasContinue: true, lastPress: now.addingTimeInterval(-5), now: now, interval: 10))")
    print("continue-after-10s: \(shouldPressContinue(hasContinue: true, lastPress: now.addingTimeInterval(-10), now: now, interval: 10))")
    print("continue-not-showing: \(shouldPressContinue(hasContinue: false, lastPress: nil, now: now, interval: 10))")
    print("continue-same-screen: \(shouldPressContinue(hasContinue: true, lastPress: now.addingTimeInterval(-10), now: now, interval: 10, sameScreen: true))")
    print("continue-changed-screen: \(shouldPressContinue(hasContinue: true, lastPress: now.addingTimeInterval(-10), now: now, interval: 10, sameScreen: false))")

    let unnamed = fresh()
    var named = fresh(title: "Photoshop(27.1)")
    let l1 = logLine(unnamed, elapsed: 0, last: nil)
    print("log-first: \(l1.line ?? "none")")
    let l2 = logLine(named, elapsed: 3, last: l1.key)
    print("log-title-appears: \(l2.line ?? "none")")
    print("log-unchanged: \(logLine(named, elapsed: 4, last: l2.key).line ?? "none")")
    var ready = named; ready.state.hasContinue = true
    print("log-continue-showing: \(logLine(ready, elapsed: 4, last: l2.key).line ?? "none")")
    named.state.phase = .downloading; named.state.percent = 10
    print("log-phase-change: \(logLine(named, elapsed: 5, last: l2.key).line ?? "none")")
    var twinState = WindowState(); twinState.title = "Audition(26.5.4)"; twinState.phase = .downloading; twinState.percent = 5
    let twinRow = Row(pid: 11, state: twinState, lastPercentChange: now)
    print("log-duplicate-titles: \(logLine(twinRow, elapsed: 1, last: nil, dups: ["Audition(26.5.4)"]).line ?? "none")")

    let failedTexts: [(role: String, name: String)] = [
        ("AXStaticText", "Download Failed"), ("AXStaticText", "Dreamweaver(21.8.3)"),
        ("AXStaticText", "We are unable to reach Adobe servers…"), ("AXStaticText", "(Error Code: 107)"),
        ("AXButton", "Retry"), ("AXButton", "Cancel")]
    let fl = step(fresh(), texts: failedTexts, gone: false, now: now, previousKey: nil, threshold: 300)
    print("step-failed: kill=\(fl.kill) done=\(fl.row.done)")
    print("failed-message: \(classify(failedTexts).message)")
    print("failed-label: \(rowLabel(fl.row) == "failed")")

    var sleepy = fresh(301); sleepy.stalled = true
    var finished = fresh(301); finished.done = true
    let woke = resumeAfterGap([sleepy], lastTick: now.addingTimeInterval(-400), now: now, maxGap: 30)
    print("gap-after-sleep: stalled=\(woke[0].stalled)")
    let normal = resumeAfterGap([sleepy], lastTick: now.addingTimeInterval(-1), now: now, maxGap: 30)
    print("gap-normal-tick: stalled=\(normal[0].stalled)")
    let skipped = resumeAfterGap([finished], lastTick: now.addingTimeInterval(-400), now: now, maxGap: 30)
    print("gap-skips-done-rows: done=\(skipped[0].done)")

    var done = fresh(); done.done = true
    var stalled = fresh(); stalled.stalled = true
    var exited = fresh(); exited.exited = true
    print("stop-all-done: \(shouldStop([done, done]))")
    print("stop-done-and-stalled: \(shouldStop([done, stalled]))")
    print("stop-done-and-downloading: \(shouldStop([done, fresh()]))")
    print("stop-waiting-not-stalled: \(shouldStop([fresh()]))")
    print("stop-exited-only: \(shouldStop([exited]))")
    print("stop-done-and-failed: \(shouldStop([done, fl.row]))")
    print("stop-failed-and-downloading: \(shouldStop([fl.row, fresh()]))")
    print("stop-empty: \(shouldStop([]))")
    print("trust-untrusted: \(trustExitStatus(false).map { String($0) } ?? "none")")
    print("trust-trusted: \(trustExitStatus(true).map { String($0) } ?? "none")")
    exit(0)
}

// ---- Reading windows ---------------------------------------------------------
// Every (role, text) pair in the PID's windows, plus the Continue button if one is showing.
func snapshot(_ pid: pid_t) -> (texts: [(role: String, name: String)], cont: AXUIElement?) {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 1.0)   // a frozen downloader must not hold up every other window (default is ~1.5s per read)
    var texts: [(role: String, name: String)] = []
    var cont: AXUIElement? = nil
    for w in (attr(app, "AXWindows") as? [AXUIElement]) ?? [] {
        for e in descendants(w) {
            let role = str(e, "AXRole")
            var name = str(e, "AXTitle")
            if name.isEmpty { name = str(e, "AXValue") }
            if name.isEmpty { name = str(e, "AXDescription") }
            if role == "AXButton" && name == "Continue" && cont == nil { cont = e }
            texts.append((role: role, name: name))
        }
    }
    return (texts, cont)
}

// True when the process has gone, or is a zombie waiting to be reaped (kill(pid, 0) would still succeed).
func processGone(_ pid: pid_t) -> Bool {
    var info = proc_bsdinfo()
    let n = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
    return n <= 0 || info.pbi_status == 5   // 5 = SZOMB
}

if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--selftest" {
    runSelftest(CommandLine.arguments[2])
}
if CommandLine.arguments.count == 2 && CommandLine.arguments[1] == "--selftest-render" {
    runRenderSelftest()
}
if CommandLine.arguments.count == 2 && CommandLine.arguments[1] == "--selftest-step" {
    runStepSelftest()
}

// ---- Monitor -----------------------------------------------------------------
// Presses Continue where it shows, follows every downloader, quits each one (only the PIDs we were
// given, i.e. the ones the script launched) as soon as its window says "Download Complete".
// Exit status: 0 every download complete, 1 some stalled or exited unfinished, 2 no Accessibility trust, 130 interrupted.
if let code = trustExitStatus(AXIsProcessTrusted()) {
    print("WARNING: this terminal is not trusted for Accessibility (System Settings > Privacy & Security > Accessibility)")
    print("The downloader windows cannot be read, so nothing would be monitored.")
    exit(code)
}
asciiOnly = ProcessInfo.processInfo.environment["AACP_ASCII"] != nil
AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1.0)   // the per-window timeout alone may not cover every element
var interrupted: sig_atomic_t = 0
signal(SIGINT) { _ in interrupted = 1 }

let stallThreshold: TimeInterval = 300
let started = Date()
let tty = isatty(STDOUT_FILENO) != 0
let pids = CommandLine.arguments.dropFirst().compactMap { pid_t($0) }
var rows = pids.map { Row(pid: $0, lastPercentChange: started) }
var lastTickAt = started
var pressScreen: [pid_t: String] = [:]   // what the window showed when Continue was pressed
var lastPress: [pid_t: Date] = [:]   // when Continue was last pressed for each PID
var lastKey: [pid_t: String] = [:]     // phase + percent: a change resets the stall clock
var lastLabel: [pid_t: String] = [:]   // what was last printed for a row when not on a terminal
var drawnLines = 0

func tick() {
    let now = Date()
    rows = resumeAfterGap(rows, lastTick: lastTickAt, now: now, maxGap: 30)   // do not treat a sleep as a stall
    lastTickAt = now
    for i in rows.indices where !rows[i].done && !rows[i].exited {
        if interrupted != 0 { break }   // Ctrl-C waits for at most the read in progress
        let pid = rows[i].pid
        let gone = processGone(pid)
        var texts: [(role: String, name: String)] = []
        if !gone {
            let snap = snapshot(pid)
            texts = snap.texts
            let screen = snap.texts.map { $0.name }.joined(separator: "|")
            if let button = snap.cont,
               shouldPressContinue(hasContinue: true, lastPress: lastPress[pid], now: now, interval: 10,
                                   sameScreen: pressScreen[pid] == screen),
               AXUIElementPerformAction(button, kAXPressAction as CFString) == .success {
                if lastPress[pid] == nil { rows[i].lastPercentChange = now }   // only the first press counts as progress
                lastPress[pid] = now
                pressScreen[pid] = screen
            }
        }
        let result = step(rows[i], texts: texts, gone: gone, now: now, previousKey: lastKey[pid], threshold: stallThreshold)
        rows[i] = result.row
        lastKey[pid] = result.key
        if result.kill { _ = kill(pid, SIGTERM) }   // only ever a PID we were given, and only on "Download Complete"
    }
}

func draw() {
    let elapsed = Date().timeIntervalSince(started)
    if tty {
        let size = terminalSize()
        let text = render(rows, elapsed: elapsed, tty: true, width: size.cols, height: size.rows)
        if drawnLines > 0 { print("\u{1B}[\(drawnLines)A", terminator: "") }
        print(text + "\u{1B}[J", terminator: "")   // [J clears anything left below when the block shrinks
        drawnLines = text.filter { $0 == "\n" }.count
    } else {
        for r in rows {
            let entry = logLine(r, elapsed: elapsed, last: lastLabel[r.pid], dups: duplicateTitles(rows))
            lastLabel[r.pid] = entry.key
            if let line = entry.line { print(line) }
        }
    }
    fflush(stdout)
}

while interrupted == 0 {
    tick()
    draw()
    if shouldStop(rows) { break }
    Thread.sleep(forTimeInterval: 1)
}

if !tty { print("\(rows.filter { $0.done }.count)/\(rows.count) complete") }
let dupNames = duplicateTitles(rows)
for r in rows where r.done {
    print("SAVED \(r.state.savedPath) SHA256 \(r.state.checksum)")
}
for r in rows where !r.done {
    if r.state.phase == .failed && !r.exited {
        print("FAILED \(displayName(r, dupNames)): \(r.state.message) (delete its incomplete .pkg and download it again)")
    } else {
        print("\(r.exited ? "EXITED" : (r.stalled ? "STALLED" : "INCOMPLETE")) \(displayName(r, dupNames))")
    }
}
exit(interrupted != 0 ? 130 : (rows.allSatisfy { $0.done } ? 0 : 1))
SWIFT

if ! swiftc -O "$helperDir/clicker.swift" -o "$helperDir/clicker" 2>"$helperDir/swiftc.log"; then
    echo "ERROR: could not build the click helper (are the Xcode Command Line Tools installed?):"
    cat "$helperDir/swiftc.log"
    echo "Click Continue manually in each window."
    waitForReturn
else
    # The helper presses Continue, shows live progress and quits each downloader as it finishes.
    # It is told to ignore Ctrl-C here so that it, not this script, decides what to do with it.
    trap '' INT
    "$helperDir/clicker" "${pids[@]}"
    monitorStatus=$?
    trap cancelRun INT TERM
    case $monitorStatus in
        0)
            echo "All downloads complete."
            ;;
        1)
            echo "Not every downloader finished (see the lines above)."
            echo "Quitting a downloader that is still downloading leaves an incomplete .pkg. Only answer y for downloaders that have really stopped."
            read -r "quitAnyway?Quit these downloaders and continue anyway? (y/n): " || exit 1
            [[ "$quitAnyway" =~ ^[Yy] ]] || waitForReturn
            ;;
        2)
            echo "The progress monitor could not read the downloader windows. Give this terminal Accessibility permission"
            echo "(System Settings > Privacy & Security > Accessibility), or click Continue manually in each window."
            waitForReturn
            ;;
        130)
            cancelRun
            ;;
        *)
            echo "WARNING: the progress monitor stopped unexpectedly (status $monitorStatus)."
            echo "Check the downloader windows and click Continue manually where needed."
            waitForReturn
            ;;
    esac
fi
# --- helper section (end)

#Quit the downloaders that are still running, then eject all downloader disk images
quitDownloaders
ejectVolumes

# Ask if user wants to delete the DMGs
if [ "$ejectFailed" -eq 1 ]; then
    echo "Some volumes are still mounted, so the DMGs will not be offered for deletion."
else
    read -r "deleteDMGs?Would you like to delete the DMGs from your download folder? (y/n): " || exit 1
    if [[ "$deleteDMGs" =~ ^[Yy]$ ]]; then
        rm -v "${dmgs[@]}"
    fi
fi
