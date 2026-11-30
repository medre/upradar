import SwiftUI
import AppKit
import UserNotifications
import ServiceManagement

// MARK: - Model

struct Site: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var url: String
}

enum Status: Equatable {
    case unknown
    case up(code: Int, ms: Double)
    case down(String)

    var isDown: Bool { if case .down = self { return true } else { return false } }
    var isUp: Bool { if case .up = self { return true } else { return false } }
}

struct Header: Identifiable, Hashable {
    let id: Int
    let name: String
    let value: String
}

struct SiteState {
    var status: Status = .unknown
    var lastChecked: Date?
    var checking = false
    /// Headers of the most recent HTTP response (after redirects). Empty when the last check
    /// got no response at all. Kept in memory only — never written to disk.
    var headers: [Header] = []

    var color: Color {
        switch status {
        case .up: return .green
        case .down: return .red
        case .unknown: return .gray
        }
    }

    var detail: String {
        if checking && status == .unknown { return "Checking…" }
        switch status {
        case .unknown: return "—"
        case let .up(code, ms): return "\(code) · \(Int(ms)) ms"
        case let .down(msg): return msg
        }
    }
}

// Shared session: 10s timeout, no caching.
let probeSession: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = 10
    c.timeoutIntervalForResource = 15
    c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
    return URLSession(configuration: c)
}()

// MARK: - Monitor

@MainActor
final class Monitor: ObservableObject {
    @Published var sites: [Site] = [] { didSet { save() } }
    @Published var states: [UUID: SiteState] = [:]
    @Published var interval: Double = 60 {
        didSet {
            UserDefaults.standard.set(interval, forKey: "interval")
            schedule()
        }
    }

    private var timer: Timer?
    private var running = false

    init() {
        // Earlier names of this app. Sites and settings are copied over once from the newest one
        // that has data; the old files are left untouched.
        //   "Pulsebar"  — bundle id io.github.medre.pulsebar
        //   "WebStatus" — bundle id com.local.webstatus
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let legacyFiles = ["Pulsebar/sites.json", "WebStatus/sites.json"].map { support.appendingPathComponent($0) }
        let legacyDefaults = ["io.github.medre.pulsebar", "com.local.webstatus"].compactMap { UserDefaults(suiteName: $0) }

        if let data = try? Data(contentsOf: Monitor.storeURL),
           let saved = try? JSONDecoder().decode([Site].self, from: data) {
            sites = saved
        } else if let saved = (legacyFiles.compactMap { try? Data(contentsOf: $0) }
                               + legacyDefaults.compactMap { $0.data(forKey: "sites") })
                    .compactMap({ try? JSONDecoder().decode([Site].self, from: $0) }).first {
            sites = saved
            save()
        }
        var iv = UserDefaults.standard.double(forKey: "interval")
        if iv <= 0 { iv = legacyDefaults.map { $0.double(forKey: "interval") }.first { $0 > 0 } ?? 0 }
        interval = iv > 0 ? iv : 60
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        schedule()
        Task { await checkAll() }
    }

    /// Menu bar icon: the Upradar mark when everything is fine (or nothing is monitored yet),
    /// a system symbol when something needs attention. `nil` means "show the Upradar mark".
    var alertSymbol: String? {
        if sites.isEmpty { return nil }
        if sites.contains(where: { states[$0.id]?.status.isDown == true }) { return "exclamationmark.triangle.fill" }
        if sites.allSatisfy({ states[$0.id]?.status.isUp == true }) { return nil }
        return "circle.dashed"
    }

    /// Display order: DOWN first, then unchecked, then UP. Stable within each group.
    var sortedSites: [Site] {
        func rank(_ s: Site) -> Int {
            switch states[s.id]?.status ?? .unknown {
            case .down: return 0
            case .unknown: return 1
            case .up: return 2
            }
        }
        return sites.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }

    var summary: String {
        let up = sites.filter { states[$0.id]?.status.isUp == true }.count
        return "\(up)/\(sites.count) up"
    }

    func add(_ site: Site) {
        sites.append(site)
        Task { await check([site]) }
    }

    func update(_ site: Site) {
        guard let i = sites.firstIndex(where: { $0.id == site.id }) else { return }
        let urlChanged = sites[i].url != site.url
        sites[i] = site
        if urlChanged {
            states[site.id] = SiteState()
            Task { await check([site]) }
        }
    }

    func remove(_ site: Site) {
        sites.removeAll { $0.id == site.id }
        states[site.id] = nil
    }

    func checkAll() async {
        guard !running else { return }
        running = true
        await check(sites)
        running = false
    }

    func check(_ list: [Site]) async {
        await withTaskGroup(of: (UUID, Status, [Header]).self) { group in
            for s in list {
                states[s.id, default: SiteState()].checking = true
                let id = s.id, url = s.url
                group.addTask {
                    let (status, headers) = await Monitor.probe(url)
                    return (id, status, headers)
                }
            }
            for await (id, status, headers) in group {
                guard sites.contains(where: { $0.id == id }) else { continue }
                let old = states[id]?.status ?? .unknown
                states[id] = SiteState(status: status, lastChecked: Date(), checking: false, headers: headers)
                notifyIfChanged(id: id, old: old, new: status)
            }
        }
    }

    nonisolated static func probe(_ urlString: String) async -> (Status, [Header]) {
        guard let url = webURL(urlString) else { return (.down("Invalid URL"), []) }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Upradar/1.0 (macOS uptime monitor)", forHTTPHeaderField: "User-Agent")
        let start = Date()
        do {
            // Only the status line matters: stop as soon as the headers arrive instead of
            // buffering the body, so a huge or endless response can't eat memory.
            let (body, resp) = try await probeSession.bytes(for: req)
            body.task.cancel()
            let ms = Date().timeIntervalSince(start) * 1000
            let http = resp as? HTTPURLResponse
            let code = http?.statusCode ?? 0
            let headers = (http?.allHeaderFields ?? [:])
                .map { (name: "\($0.key)", value: "\($0.value)") }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                .enumerated()
                .map { Header(id: $0.offset, name: $0.element.name, value: $0.element.value) }
            return ((200..<400).contains(code) ? .up(code: code, ms: ms) : .down("HTTP \(code)"), headers)
        } catch let e as URLError {
            let reason: String
            switch e.code {
            case .timedOut: reason = "Timeout"
            case .cannotFindHost, .dnsLookupFailed: reason = "DNS failed"
            case .cannotConnectToHost: reason = "Connection refused"
            case .notConnectedToInternet: reason = "No internet"
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                 .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot: reason = "SSL error"
            default: reason = e.localizedDescription
            }
            return (.down(reason), [])
        } catch {
            return (.down(error.localizedDescription), [])
        }
    }

    private func notifyIfChanged(id: UUID, old: Status, new: Status) {
        guard let site = sites.first(where: { $0.id == id }) else { return }
        let content = UNMutableNotificationContent()
        if new.isDown && !old.isDown {
            content.title = "🔴 \(site.name) is DOWN"
            if case let .down(msg) = new { content.body = "\(msg) — \(displayHost(site.url))" }
        } else if new.isUp && old.isDown {
            content.title = "🟢 \(site.name) is back UP"
            content.body = displayHost(site.url)
        } else {
            return
        }
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        )
    }

    private func schedule() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.checkAll() }
        }
    }

    /// ~/Library/Application Support/Upradar/sites.json — independent of the app bundle,
    /// so rebuilding/reinstalling the app never touches it.
    static let storeURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Upradar", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("sites.json")
    }()

    private func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(sites) {
            try? data.write(to: Monitor.storeURL, options: .atomic)
        }
    }
}

// MARK: - Updates

/// True when version `a` is newer than `b`. Accepts "v1.2.0", "1.2", "1.2.0-beta" style strings;
/// only the numeric dot-separated parts are compared, missing parts count as 0.
func isVersion(_ a: String, newerThan b: String) -> Bool {
    func parts(_ v: String) -> [Int] {
        v.drop { !$0.isNumber }.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }
    let x = parts(a), y = parts(b)
    for i in 0..<max(x.count, y.count) {
        let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
        if l != r { return l > r }
    }
    return false
}

/// Asks GitHub for the latest published release and compares it with the running version.
/// The request carries nothing but the app's name and version in the User-Agent.
@MainActor
final class Updater: ObservableObject {
    enum State: Equatable {
        case idle, checking, upToDate
        case available(version: String, url: URL)
        case failed(String)
    }

    nonisolated static let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    nonisolated static let releasesPage = URL(string: "https://github.com/medre/upradar/releases/latest")!
    nonisolated static let updateGuide = URL(string: "https://github.com/medre/upradar/blob/main/docs/building.md#update-to-a-newer-version")!
    private nonisolated static let api = URL(string: "https://api.github.com/repos/medre/upradar/releases/latest")!

    @Published var state: State = .idle
    @Published var autoCheck: Bool {
        didSet {
            UserDefaults.standard.set(autoCheck, forKey: "autoUpdateCheck")
            if autoCheck { Task { await check(notify: true) } }
        }
    }
    private var timer: Timer?

    var availableVersion: String? {
        if case let .available(version, _) = state { return version } else { return nil }
    }

    /// `start: false` creates an inert instance (no network, no timer) for previews and tests.
    init(start: Bool = true) {
        autoCheck = UserDefaults.standard.object(forKey: "autoUpdateCheck") as? Bool
            ?? UserDefaults(suiteName: "io.github.medre.pulsebar")?.object(forKey: "autoUpdateCheck") as? Bool
            ?? true
        guard start else { return }
        if autoCheck { Task { await check(notify: true) } }
        // Re-check twice a day while the app keeps running.
        timer = Timer.scheduledTimer(withTimeInterval: 12 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.autoCheck else { return }
                await self.check(notify: true)
            }
        }
    }

    /// `notify`: post a notification for a new release (once per version). Manual checks pass false —
    /// the result is already on screen.
    func check(notify: Bool) async {
        guard state != .checking else { return }
        state = .checking
        state = await Updater.fetch()
        if notify, case let .available(version, url) = state,
           UserDefaults.standard.string(forKey: "notifiedVersion") != version {
            UserDefaults.standard.set(version, forKey: "notifiedVersion")
            let content = UNMutableNotificationContent()
            content.title = "Upradar \(version) is available"
            content.body = "You have \(Updater.currentVersion). Click to open the release page."
            content.sound = .default
            content.userInfo = ["url": url.absoluteString]
            try? await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: "update-\(version)", content: content, trigger: nil))
        }
    }

    private struct Release: Decodable {
        let tag_name: String
        let html_url: String
    }

    nonisolated static func fetch() async -> State {
        var req = URLRequest(url: api)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Upradar/\(currentVersion) (macOS uptime monitor)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await probeSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else {
                return .failed(code == 404 ? "No releases published yet." : "GitHub answered HTTP \(code).")
            }
            let release = try JSONDecoder().decode(Release.self, from: data)
            let version = String(release.tag_name.drop { !$0.isNumber })
            guard isVersion(version, newerThan: currentVersion) else { return .upToDate }
            // Only ever link to GitHub over https, whatever the response says.
            let page = webURL(release.html_url).flatMap { $0.scheme == "https" && $0.host == "github.com" ? $0 : nil }
            return .available(version: version, url: page ?? releasesPage)
        } catch let e as URLError {
            return .failed(e.code == .notConnectedToInternet ? "No internet connection." : e.localizedDescription)
        } catch {
            return .failed("Unexpected response from GitHub.")
        }
    }
}

// MARK: - Views

/// Parses a stored URL, accepting only http(s) with a host. sites.json can be edited by hand,
/// so anything else (file:, custom app schemes, …) is never probed or opened.
func webURL(_ raw: String) -> URL? {
    guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
          scheme == "http" || scheme == "https", url.host != nil else { return nil }
    return url
}

/// Host (and port) only — used in notifications so credentials, paths and query tokens
/// in a URL never show up on the lock screen.
func displayHost(_ raw: String) -> String {
    guard let url = webURL(raw), let host = url.host else { return "" }
    return url.port.map { "\(host):\($0)" } ?? host
}

func openInBrowser(_ raw: String) {
    if let url = webURL(raw) { NSWorkspace.shared.open(url) }
}

/// Trims input and adds https:// when no scheme is given.
func normalizeURL(_ raw: String) -> String {
    var u = raw.trimmingCharacters(in: .whitespaces)
    let lower = u.lowercased()
    if !u.isEmpty && !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
        u = "https://" + u
    }
    return u
}

struct ContentView: View {
    @EnvironmentObject var m: Monitor
    @EnvironmentObject var updater: Updater
    @State private var newName = ""
    @State private var newURL = ""
    @State private var launchAtLogin = false
    @State private var showAbout = false

    var body: some View {
        ZStack {
            panel
                .disabled(showAbout)
                .accessibilityHidden(showAbout)
            if showAbout {
                // Modal: dims the panel and swallows clicks until dismissed.
                Color.black.opacity(0.35)
                    .contentShape(Rectangle())
                    .onTapGesture { showAbout = false }
                AboutView { showAbout = false }
            }
        }
        // The About card needs room even when the site list is empty.
        .frame(minHeight: showAbout ? (updater.availableVersion == nil ? 420 : 540) : nil)
        .frame(width: 400)
        .onAppear { launchAtLogin = SMAppService.mainApp.status == .enabled }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button { showAbout = true } label: {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().interpolation(.high)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain).help("About Upradar")
                Text("Upradar").font(.headline)
                if let v = updater.availableVersion {
                    Button { showAbout = true } label: {
                        Label("Update \(v)", systemImage: "arrow.down.circle.fill")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderless).foregroundStyle(Color.accentColor)
                    .help("Version \(v) is available — click for details")
                }
                Spacer()
                Text(m.summary).font(.caption).foregroundStyle(.secondary)
            }

            Divider()

            if m.sites.isEmpty {
                Text("No sites yet — add one below.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            } else {
                let list = VStack(spacing: 4) {
                    ForEach(m.sortedSites) { SiteRow(site: $0) }
                }
                // Short lists render directly; long lists scroll inside a fixed height.
                if m.sites.count <= 7 {
                    list
                } else {
                    ScrollView { list }.frame(height: 340)
                }
            }

            Divider()

            HStack(spacing: 6) {
                TextField("Name", text: $newName).frame(width: 90)
                TextField("https://example.com", text: $newURL).onSubmit(add)
                Button(action: add) { Image(systemName: "plus") }
                    .disabled(newURL.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .textFieldStyle(.roundedBorder)

            HStack {
                Picker("Every", selection: $m.interval) {
                    Text("30 sec").tag(30.0)
                    Text("1 min").tag(60.0)
                    Text("5 min").tag(300.0)
                    Text("15 min").tag(900.0)
                }
                .frame(width: 140)
                Spacer()
                Button("Check now") { Task { await m.checkAll() } }
            }

            HStack {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .toggleStyle(.checkbox)
                    .onChange(of: launchAtLogin) { on in
                        do {
                            if on { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Spacer()
                Button("About") { showAbout = true }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .font(.caption)
        }
        .padding(12)
    }

    private func add() {
        let u = normalizeURL(newURL)
        guard !u.isEmpty else { return }
        let n = newName.trimmingCharacters(in: .whitespaces)
        m.add(Site(name: n.isEmpty ? (URL(string: u)?.host ?? u) : n, url: u))
        newName = ""
        newURL = ""
    }
}

struct AboutView: View {
    @EnvironmentObject var updater: Updater
    let close: () -> Void

    private var version: String {
        let info = Bundle.main.infoDictionary
        guard let short = info?["CFBundleShortVersionString"] as? String else { return "Development build" }
        let build = info?["CFBundleVersion"] as? String
        return "Version \(short)" + (build.map { " (\($0))" } ?? "")
    }

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().interpolation(.high)
                .frame(width: 72, height: 72)
            Text("Upradar").font(.title2.weight(.semibold))
            Text(version).font(.caption).foregroundStyle(.secondary)
            Text("A tiny, native macOS menu bar app that tells you whether your websites are up or down.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            HStack(spacing: 14) {
                Link("GitHub", destination: URL(string: "https://github.com/medre/upradar")!)
                Link("Report an issue", destination: URL(string: "https://github.com/medre/upradar/issues")!)
                Link("MIT License", destination: URL(string: "https://github.com/medre/upradar/blob/main/LICENSE")!)
            }
            .font(.caption)
            .padding(.top, 2)
            Text("© 2026 medre").font(.caption2).foregroundStyle(.secondary)

            Divider().padding(.vertical, 4)
            updateSection

            Button("Done", action: close)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 6)
        }
        .padding(18)
        .frame(width: 320)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
    }
}

extension AboutView {
    @ViewBuilder var updateSection: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button("Check for Updates") { Task { await updater.check(notify: false) } }
                    .disabled(updater.state == .checking)
                if updater.state == .checking { ProgressView().controlSize(.small) }
            }

            switch updater.state {
            case .idle, .checking:
                EmptyView()
            case .upToDate:
                Label("You're up to date.", systemImage: "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(.green)
            case let .failed(reason):
                Label("Couldn't check: \(reason)", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            case let .available(version, url):
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Version \(version) is available", systemImage: "arrow.down.circle.fill")
                            .font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
                        Spacer()
                        Link("Release page", destination: url).font(.caption)
                    }
                    Text("How to update")
                        .font(.caption.weight(.semibold))
                    Text("1. Download Upradar.zip from the release page.\n2. Quit Upradar and replace the copy in Applications.\n3. Open it again — your sites and settings are kept.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Built from source? Run  git pull && ./build.sh")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
            }

            HStack {
                Toggle("Check automatically", isOn: $updater.autoCheck).toggleStyle(.checkbox)
                Spacer()
                Link("How to update", destination: Updater.updateGuide)
            }
            .font(.caption)
        }
    }
}

struct SiteRow: View {
    @EnvironmentObject var m: Monitor
    let site: Site
    @State private var hover = false
    @State private var editing = false
    @State private var showDetails = false
    @State private var editName = ""
    @State private var editURL = ""

    var body: some View {
        if editing {
            editView
        } else {
            VStack(spacing: 2) {
                rowView
                if showDetails { HeadersView(state: m.states[site.id] ?? SiteState()) }
            }
        }
    }

    private func startEdit() {
        editName = site.name
        editURL = site.url
        editing = true
    }

    private func saveEdit() {
        let u = normalizeURL(editURL)
        guard !u.isEmpty else { return }
        let n = editName.trimmingCharacters(in: .whitespaces)
        var updated = site
        updated.name = n.isEmpty ? (URL(string: u)?.host ?? u) : n
        updated.url = u
        m.update(updated)
        editing = false
        hover = false
    }

    private var editView: some View {
        VStack(spacing: 6) {
            TextField("Name", text: $editName)
            TextField("https://example.com", text: $editURL).onSubmit(saveEdit)
            HStack {
                Spacer()
                Button("Cancel") { editing = false }
                Button("Save", action: saveEdit)
                    .disabled(editURL.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
    }

    private var rowView: some View {
        let st = m.states[site.id] ?? SiteState()
        return HStack(spacing: 8) {
            ZStack {
                Circle().fill(st.color).frame(width: 10, height: 10)
                if st.checking { ProgressView().controlSize(.mini).scaleEffect(0.6) }
            }
            .frame(width: 14)

            VStack(alignment: .leading, spacing: 2) {
                Text(site.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(site.url).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }

            Spacer(minLength: 6)

            if hover {
                Button(action: startEdit) {
                    Image(systemName: "pencil")
                }.buttonStyle(.borderless).help("Edit")
                Button { openInBrowser(site.url) } label: {
                    Image(systemName: "safari")
                }.buttonStyle(.borderless).help("Open in browser")
                Button { m.remove(site) } label: {
                    Image(systemName: "trash")
                }.buttonStyle(.borderless).help("Remove")
            } else {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(st.detail)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(st.status.isDown ? .red : .primary)
                        .lineLimit(1)
                    if let d = st.lastChecked {
                        (Text(d, style: .relative) + Text(" ago"))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: 150, alignment: .trailing)
            }

            // Always visible, in the same spot whether or not the row is hovered.
            Button { showDetails.toggle() } label: {
                Image(systemName: showDetails ? "info.circle.fill" : "info.circle")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(showDetails ? Color.accentColor : Color.secondary)
            .help(showDetails ? "Hide response headers" : "Show response headers")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(hover ? Color.primary.opacity(0.07) : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .help(st.detail)
        .contextMenu {
            Button("Edit…", action: startEdit)
            Button(showDetails ? "Hide Response Headers" : "Show Response Headers") { showDetails.toggle() }
            Button("Check Now") { Task { await m.check([site]) } }
            Button("Open in Browser") { openInBrowser(site.url) }
            Divider()
            Button("Remove") { m.remove(site) }
        }
    }
}

/// Details shown under a row: the headers of the site's most recent response.
struct HeadersView: View {
    let state: SiteState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Response headers").font(.caption.weight(.semibold))
                Text(state.detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                if !state.headers.isEmpty {
                    Button(action: copy) { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.borderless).help("Copy all headers")
                }
            }
            if state.headers.isEmpty {
                Text(state.lastChecked == nil ? "Not checked yet." : "The last check got no response, so there are no headers.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                let list = VStack(alignment: .leading, spacing: 3) {
                    ForEach(state.headers) { h in
                        (Text(h.name + ": ").foregroundColor(.secondary) + Text(h.value))
                            .font(.system(size: 11, design: .monospaced))
                            .lineLimit(3)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                // Same rule as the site list: short lists render directly, long ones scroll.
                if state.headers.count <= 8 {
                    list
                } else {
                    ScrollView { list }.frame(height: 150)
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
    }

    private func copy() {
        let text = state.headers.map { "\($0.name): \($0.value)" }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

// MARK: - App

/// The heartbeat-and-dot mark from the app icon, as a monochrome template image for the menu bar.
/// Same geometry as scripts/make-icon.swift, scaled from its 1024-pt canvas.
let pulseMark: NSImage = {
    let size = NSSize(width: 22, height: 16)
    let image = NSImage(size: size, flipped: false) { _ in
        let k = 20.0 / 676.0                                   // mark spans x 182…858 on the 1024 canvas
        func p(_ x: Double, _ y: Double) -> NSPoint { NSPoint(x: 1 + (x - 182) * k, y: 8 + (y - 512) * k) }
        let line = NSBezierPath()
        line.move(to: p(205, 512))
        for (x, y) in [(362.0, 512.0), (412, 440), (482, 716), (556, 300), (612, 566), (644, 512), (722, 512)] {
            line.line(to: p(x, y))
        }
        line.lineWidth = 1.6
        line.lineCapStyle = .round
        line.lineJoinStyle = .round
        NSColor.black.setStroke()
        line.stroke()
        let c = p(819, 512), r = 1.5
        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)).fill()
        return true
    }
    image.isTemplate = true
    return image
}()

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
    }
    // Show banners even though this is a menu-bar (accessory) app.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
    // Clicking the "update available" notification opens its release page.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let link = response.notification.request.content.userInfo["url"] as? String { openInBrowser(link) }
        completionHandler()
    }
}

@main
struct UpradarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var monitor = Monitor()
    @StateObject private var updater = Updater()

    var body: some Scene {
        MenuBarExtra {
            ContentView().environmentObject(monitor).environmentObject(updater)
        } label: {
            if let symbol = monitor.alertSymbol {
                Image(systemName: symbol)
            } else {
                Image(nsImage: pulseMark)
            }
        }
        .menuBarExtraStyle(.window)
    }
}
