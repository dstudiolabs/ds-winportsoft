// Состояние библиотеки: бутылки, игры, запуск/закрытие, установка, бутылки. Скопировано из DGames/Store.swift
// и переведено на папку программы, «Компоненты» и Runner (в режиме проверки ничего не запускается).
import AppKit
import SwiftUI

enum RunState: Equatable { case idle, starting(String), running, stopping }

struct Toast: Identifiable, Equatable { let id = UUID(); var text: String; var symbol: String; var bad = false }

/// Окна поверх библиотеки (рисуются внутри окна — их видно на снимках и нельзя «потерять» за другим окном)
enum Modal: Identifiable, Equatable {
    case install(String?, URL?), add(String?), newBottle, deleteBottle(String), cover(String), license, connect
    var id: String {
        switch self {
        case .install: return "install"; case .add: return "add"; case .newBottle: return "new"; case .deleteBottle: return "delete"
        case .cover: return "cover"; case .license: return "license"; case .connect: return "connect"
        }
    }
}

@MainActor
final class Store: ObservableObject {
    static var shared: Store?
    @Published var bottles: [Bottle] = []
    @Published var games: [Game] = []
    @Published var lib = LibraryFile()
    @Published var selection: String?            // id игры
    @Published var filter: String? = nil          // nil = все, иначе id бутылки
    @Published var search = ""
    @Published var run: [String: RunState] = [:]  // по id игры
    @Published var steamUp: [String: Bool] = [:]  // по id бутылки
    @Published var toast: Toast?
    @Published var busyBottle: String?            // бутылка, где идёт установка/создание
    @Published var busyText = ""
    @Published var modal: Modal?
    @Published var coverVersion = 0
    /// демо-библиотека для снимков (без настоящих файлов)
    var demo = false

    private var timer: Timer?

    init() {
        Store.shared = self
        load()
        reload()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in Task { @MainActor in self?.poll() } }
    }

    // MARK: данные

    func load() {
        if let d = try? Data(contentsOf: Paths.config), let l = try? JSONDecoder().decode(LibraryFile.self, from: d) { lib = l }
    }
    func save() {
        guard !Kit.shared.uninstalling, !demo else { return }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? FileManager.default.createDirectory(at: Paths.root, withIntermediateDirectories: true)
        try? enc.encode(lib).write(to: Paths.config)
    }

    func reload() {
        bottles = Scanner.bottles(in: Paths.bottles, external: lib.external)
        var all: [Game] = []
        for b in bottles { all += Scanner.steamGames(in: b) }
        for c in lib.custom {
            guard let b = bottles.first(where: { $0.id == c.bottle }) else { continue }
            let exe = URL(fileURLWithPath: c.exe)
            all.append(Game(id: "custom:\(c.id)", kind: .custom(id: c.id), bottle: b, name: c.name, folder: exe.deletingLastPathComponent(), exe: exe))
        }
        for i in all.indices {
            let g = all[i]
            if let c = Covers.cover(g) { all[i].cover = c }
            if let h = Covers.hero(g) { all[i].hero = h }
            all[i].icon = Covers.icon(g)
        }
        games = all.filter { !lib.hidden.contains($0.id) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if let s = selection, !games.contains(where: { $0.id == s }) { selection = nil }
        if let f = filter, !bottles.contains(where: { $0.id == f }) { filter = nil }
        fetchCovers()
    }

    /// Нет обложки или значка — найти сами (один раз за запуск на игру). Обложки — из магазина Steam (только название игры).
    private var coverTried: Set<String> = []
    func fetchCovers() {
        if Runner.shared.fake { return }       // проверки — без сети
        let todo = games.filter { g in !coverTried.contains(g.id) && (g.cover == nil || (g.icon == nil && g.exe != nil && g.hero == nil)) }
        guard !todo.isEmpty else { return }
        todo.forEach { coverTried.insert($0.id) }
        Task {
            await withTaskGroup(of: Void.self) { grp in
                for g in todo { grp.addTask { await Covers.auto(g) } }
            }
            ImageCache.shared.forget(under: Paths.covers)
            self.reload()
        }
    }

    func dropCover(_ items: [NSItemProvider], on g: Game) -> Bool {
        guard let p = items.first else { return false }
        _ = p.loadObject(ofClass: URL.self) { u, _ in
            guard let u, ["png", "jpg", "jpeg", "webp", "heic", "gif", "bmp", "tiff"].contains(u.pathExtension.lowercased()) else { return }
            DispatchQueue.main.async {
                if Covers.setCustom(u, for: g) { self.coverChanged(g); self.say(L("toast.cover.set")) }
            }
        }
        return true
    }

    func coverChanged(_ g: Game) {
        ImageCache.shared.forget(under: Covers.folder(g))
        coverTried.insert(g.id)
        reload()
        coverVersion += 1
    }

    var visible: [Game] {
        games.filter { g in
            (filter == nil || g.bottle.id == filter) && (search.isEmpty || g.name.localizedCaseInsensitiveContains(search))
        }
    }
    var selected: Game? { games.first { $0.id == selection } }
    var defaultBottle: Bottle? { bottles.first { $0.id == filter } ?? bottles.first }
    func bottle(_ id: String?) -> Bottle? { id.flatMap { i in bottles.first { $0.id == i } } }

    func settings(_ g: Game) -> GameSettings { lib.settings[g.id] ?? GameSettings() }
    func update(_ g: Game, _ f: (inout GameSettings) -> Void) {
        var s = settings(g); f(&s); lib.settings[g.id] = s; save(); objectWillChange.send()
    }
    func exe(_ g: Game) -> URL? { settings(g).exe.map { URL(fileURLWithPath: $0) } ?? g.exe }

    /// D3DMetal можно, только если Mac на Apple silicon и человек принял лицензию Apple
    var d3dmetalAllowed: Bool { isAppleSilicon && lib.d3dmetalAccepted }
    var defaultGraphics: Graphics { d3dmetalAllowed ? .d3dmetal : .dxmt }
    /// какая графика на самом деле будет у игры
    func graphics(_ g: Game) -> Graphics {
        let want = settings(g).graphics ?? defaultGraphics
        return want == .d3dmetal && !d3dmetalAllowed ? .dxmt : want
    }
    func pickGraphics(_ g: Game, _ gx: Graphics) {
        if gx == .d3dmetal && !d3dmetalAllowed {
            if isAppleSilicon { modal = .license } else { say(L("gfx.d3dmetal.intel"), "info.circle", bad: true) }
            return
        }
        update(g) { $0.graphics = gx }
    }
    func acceptLicense(_ yes: Bool) {
        lib.d3dmetalAccepted = yes; save(); objectWillChange.send()
        if yes { say(L("toast.license.ok")) }
    }

    func say(_ t: String, _ symbol: String = "checkmark.circle.fill", bad: Bool = false) {
        let x = Toast(text: t, symbol: symbol, bad: bad); toast = x
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in if self?.toast == x { self?.toast = nil } }
    }

    // MARK: состояние процессов

    func poll() {
        if demo || Runner.shared.fake { return }
        let ps = Shell.processes().map { ($0.0, $0.1.lowercased()) }
        for b in bottles {
            let pre = "c:\\program files (x86)\\steam\\steam.exe"
            steamUp[b.id] = ps.contains { $0.1.hasPrefix(pre) }
        }
        for g in games {
            guard let e = exe(g) else { continue }
            let name = e.lastPathComponent.lowercased()
            let alive = ps.contains { $0.1.contains("\\" + name) || $0.1.hasSuffix(name) }
            switch run[g.id] ?? .idle {
            case .starting where alive, .idle where alive: run[g.id] = .running
            case .running where !alive, .stopping where !alive: run[g.id] = .idle
            default: break
            }
        }
    }

    func isBusy(_ g: Game) -> Bool { if case .starting = run[g.id] ?? .idle { return true }; return run[g.id] == .stopping }

    func logFile(_ g: Game) -> URL { Paths.logs.appendingPathComponent("\(g.name.replacingOccurrences(of: "/", with: "-")).log") }

    // MARK: запуск

    func play(_ g: Game) {
        guard !isBusy(g), run[g.id] != .running else { return }
        guard Engine.shared.rosettaOK else { say(L("toast.need.rosetta"), "exclamationmark.triangle.fill", bad: true); return }
        guard let exe = exe(g), FileManager.default.fileExists(atPath: exe.path) || demo else {
            say(L("toast.noexe"), "exclamationmark.triangle.fill", bad: true); return
        }
        let s = settings(g), b = g.bottle, gfx = graphics(g)
        let needSteam = g.isSteam && steamUp[b.id] != true
        run[g.id] = .starting(needSteam ? L("run.steam") : L("run.starting"))
        let win = b.windowsPath(exe)
        let args = s.args.split(separator: " ").map(String.init)
        let log = logFile(g), steamLog = Paths.logs.appendingPathComponent("steam-\(b.name).log")
        let isSteam = g.isSteam, hud = s.metalHUD, fake = Runner.shared.fake
        Task {
            if needSteam {
                _ = await Runner.shared.wine(b, ["C:\\Program Files (x86)\\Steam\\steam.exe", "-silent"], gfx: gfx, log: steamLog, wait: false)
            }
            // ждём, пока Steam войдёт в аккаунт (без входа игра не стартует). До 5 минут — время ввести пароль.
            var loggedIn = !isSteam || fake
            if !loggedIn { loggedIn = await Store.steamLoggedIn(b) }
            var waited = 0
            while !loggedIn && waited < 300 {
                try? await Task.sleep(nanoseconds: 3_000_000_000); waited += 3
                loggedIn = await Store.steamLoggedIn(b)
                if waited == 24 { self.run[g.id] = .starting(L("run.login")) }
            }
            if !loggedIn {
                self.run[g.id] = .idle; self.say(L("toast.steam.nologin"), "exclamationmark.triangle.fill", bad: true)
                return
            }
            if needSteam && !fake { try? await Task.sleep(nanoseconds: 4_000_000_000) }
            self.run[g.id] = .starting(L("run.starting"))
            _ = await Runner.shared.wine(b, [win] + args, gfx: gfx, hud: hud, cwd: exe.deletingLastPathComponent(), log: log, wait: false)
            if fake { self.run[g.id] = .idle; return }
            try? await Task.sleep(nanoseconds: 90_000_000_000)
            if case .starting = self.run[g.id] ?? .idle {
                self.run[g.id] = .idle
                self.say(L("toast.timeout"), "exclamationmark.triangle.fill", bad: true)
            }
        }
    }

    /// Steam вошёл в аккаунт: HKCU\Software\Valve\Steam\ActiveProcess\ActiveUser ≠ 0
    static func steamLoggedIn(_ b: Bottle) async -> Bool {
        Shell.steamUserFromReg(await Runner.shared.output(b, ["reg", "query", "HKCU\\Software\\Valve\\Steam\\ActiveProcess", "/v", "ActiveUser"]))
    }

    func stop(_ g: Game) {
        guard let e = exe(g) else { return }
        run[g.id] = .stopping
        if !Runner.shared.fake {
            let name = e.lastPathComponent.lowercased()
            let stem = (name as NSString).deletingPathExtension
            for (pid, cmd) in Shell.processes() {
                let c = cmd.lowercased()
                if c.contains("\\" + name) || c.contains(stem + "-win64-shipping") { kill(pid, SIGTERM) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (Runner.shared.fake ? 0.3 : 8)) { [weak self] in if self?.run[g.id] == .stopping { self?.run[g.id] = .idle } }
    }

    func openSteam(_ b: Bottle) {
        let steam = "C:\\Program Files (x86)\\Steam\\steam.exe"
        let up = steamUp[b.id] == true
        Task { _ = await Runner.shared.wine(b, up ? [steam, "steam://open/main"] : [steam],
                                            log: up ? nil : Paths.logs.appendingPathComponent("steam-\(b.name).log"), wait: false) }
        say(up ? L("toast.steam.show") : L("toast.steam.opening"), up ? "macwindow" : "arrow.triangle.2.circlepath")
    }

    func stopAll(_ b: Bottle) {
        Task { _ = await Runner.shared.wine(b, ["--kill"], wait: false) }
        for g in games where g.bottle == b && run[g.id] == .running { run[g.id] = .stopping }
        say(L("toast.stopall", b.name))
    }

    // MARK: добавление и установка

    func addGame(exe: URL, to b: Bottle, name: String) {
        let c = CustomGame(bottle: b.id, name: name, exe: exe.path)
        lib.custom.append(c); save(); reload()
        selection = "custom:\(c.id)"
        say(L("toast.added", name))
    }

    func remove(_ g: Game) {
        if case .custom(let id) = g.kind { lib.custom.removeAll { $0.id == id } } else { lib.hidden.append(g.id) }
        lib.settings[g.id] = nil; save(); selection = nil; reload()
        say(L("toast.removed"))
    }

    func install(_ file: URL, in b: Bottle, done: @escaping (Bool) -> Void) {
        busyBottle = b.id; busyText = L("busy.install", file.deletingPathExtension().lastPathComponent)
        let win = b.windowsPath(file)
        let isMsi = file.pathExtension.lowercased() == "msi"
        Task {
            let code = await Runner.shared.wine(b, isMsi ? ["msiexec", "/i", win] : [win], cwd: file.deletingLastPathComponent(),
                                                log: Paths.logs.appendingPathComponent("install.log"), wait: true)
            self.busyBottle = nil
            self.reload()
            done(code == 0)
        }
    }

    /// Steam для Windows: скачать официальный установщик Valve и запустить его в бутылке
    func installSteam(_ b: Bottle) {
        busyBottle = b.id; busyText = L("busy.steam")
        let dest = Paths.downloads.appendingPathComponent("SteamSetup.exe")
        Task {
            var ok = true
            if !Runner.shared.fake {
                do {
                    try FileManager.default.createDirectory(at: Paths.downloads, withIntermediateDirectories: true)
                    let (tmp, resp) = try await URLSession.shared.download(from: URL(string: EngineIDs.steamSetup)!)
                    guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                    try? FileManager.default.removeItem(at: dest)
                    try FileManager.default.moveItem(at: tmp, to: dest)
                } catch { ok = false }
            }
            if ok {
                self.busyText = L("busy.steam.run")
                ok = await Runner.shared.wine(b, [b.windowsPath(dest), "/S"], log: Paths.logs.appendingPathComponent("steam-setup.log"), wait: true) == 0
            }
            self.busyBottle = nil
            self.reload()
            self.say(ok ? L("toast.steam.installed") : L("toast.steam.failed"), ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill", bad: !ok)
        }
    }

    // MARK: бутылки

    static func nameProblem(_ clean: String, existing: [Bottle]) -> String? {
        if clean.isEmpty { return nil }
        if existing.contains(where: { $0.name.lowercased() == clean.lowercased() }) { return "bottle.err.exists" }
        if clean.contains("/") || clean.contains(":") || clean.hasPrefix(".") { return "bottle.err.chars" }
        if clean.count > 40 { return "bottle.err.long" }
        return nil
    }

    func createBottle(_ name: String) {
        let clean = name.trimmingCharacters(in: .whitespaces)
        guard Store.nameProblem(clean, existing: bottles) == nil, !clean.isEmpty else { return }
        let fake = Runner.shared.fake
        guard fake || Engine.shared.ready, let tpl = Engine.shared.template ?? (fake ? URL(fileURLWithPath: "/nonexistent") : nil) else {
            say(L("toast.engine.notready"), "exclamationmark.triangle.fill", bad: true); return
        }
        let dest = Paths.bottles.appendingPathComponent("\(clean).app")
        let engine = Engine.shared.engineBundle
        let accepted = lib.d3dmetalAccepted
        busyBottle = dest.standardizedFileURL.path; busyText = L("busy.create", clean)
        Task {
            let fm = FileManager.default
            var ok = true
            do {
                try fm.createDirectory(at: Paths.bottles, withIntermediateDirectories: true)
                if fm.fileExists(atPath: tpl.path), let engine {
                    try fm.copyItem(at: tpl, to: dest)
                    try fm.copyItem(at: engine, to: dest.appendingPathComponent("Contents/SharedSupport/wine"))
                    let plist = dest.appendingPathComponent("Contents/Info.plist").path
                    for cmd in ["Set :D3DMETAL \(accepted ? 1 : 0)", "Set :D9VK 0", "Set :CNC_DDRAW 0", "Set :WINEDEBUG -all",
                                "Set :CFBundleIdentifier ua.dstudio.winportsoft.bottle.\(UUID().uuidString.prefix(8).lowercased())", "Set :CFBundleName \(clean)"] {
                        WinPortSoft.run("/usr/libexec/PlistBuddy", ["-c", cmd, plist])
                    }
                    WinPortSoft.run("/usr/bin/xattr", ["-drs", "com.apple.quarantine", dest.path])
                } else {
                    // режим проверки без движка: пустая бутылка той же формы
                    try fm.createDirectory(at: dest.appendingPathComponent("Contents/SharedSupport/prefix/drive_c/Program Files"), withIntermediateDirectories: true)
                }
                ok = await Runner.shared.wine(Bottle(url: dest), ["wineboot", "-i"], log: Paths.logs.appendingPathComponent("create-\(clean).log"), wait: true) == 0
            } catch { ok = false }
            self.busyBottle = nil
            self.reload()
            if ok { self.filter = dest.standardizedFileURL.path; self.say(L("toast.bottle.ready", clean)) }
            else { self.say(L("toast.bottle.failed"), "exclamationmark.triangle.fill", bad: true) }
        }
    }

    /// Подключить уже существующую обёртку (Sikarugir, Wineskin, наша старая) — без копирования
    func connect(_ u: URL) -> Bool {
        guard Bottle.looksValid(u) else { say(L("toast.connect.bad"), "exclamationmark.triangle.fill", bad: true); return false }
        let p = u.standardizedFileURL.path
        if !lib.external.contains(p) && !p.hasPrefix(Paths.bottles.standardizedFileURL.path) { lib.external.append(p); save() }
        reload(); filter = p
        say(L("toast.connected", u.deletingPathExtension().lastPathComponent))
        return true
    }

    /// Удаление бутылки: закрыть всё внутри, в Корзину (своя) или только отключить (подключённая)
    func deleteBottle(_ b: Bottle) {
        busyBottle = b.id; busyText = L("busy.delete", b.name)
        Task {
            _ = await Runner.shared.wine(b, ["--kill"], wait: true)
            var ok = true
            if b.external {
                self.lib.external.removeAll { $0 == b.id }
            } else if Kit.shared.isTest {
                do { try FileManager.default.removeItem(at: b.url) } catch { ok = false }
            } else {
                do { try FileManager.default.trashItem(at: b.url, resultingItemURL: nil) } catch { ok = false }
            }
            self.busyBottle = nil
            if ok {
                self.lib.custom.removeAll { $0.bottle == b.id }
                self.save()
                if self.filter == b.id { self.filter = nil }
                self.selection = nil
                self.reload()
                self.say(L(b.external ? "toast.bottle.disconnected" : "toast.bottle.trashed", b.name), "trash")
            } else { self.say(L("toast.bottle.delfailed", b.name), "exclamationmark.triangle.fill", bad: true) }
        }
    }

    nonisolated static func bottleSize(_ b: Bottle) -> Int64 {
        let out = Shell.output("/usr/bin/du", ["-sk", b.url.path])
        guard let kb = Double(out.split(separator: "\t").first ?? "") else { return 0 }
        return Int64(kb * 1024)
    }

    func reveal(_ u: URL) { if !Kit.shared.isTest { NSWorkspace.shared.activateFileViewerSelecting([u]) } }

    // MARK: состояние для проверок

    func stateDump() -> [String: Any] {
        [
            "bottles": bottles.map { ["name": $0.name, "external": $0.external, "steam": $0.hasSteam] },
            "games": games.map { ["id": $0.id, "name": $0.name, "bottle": $0.bottle.name, "graphics": graphics($0).rawValue] },
            "selection": selection ?? "", "filter": filter ?? "", "modal": modal?.id ?? "",
            "busy": busyBottle ?? "", "d3dmetalAccepted": lib.d3dmetalAccepted, "englishLayout": lib.englishLayout,
            "run": run.mapValues { st -> String in
                switch st { case .idle: return "idle"; case .starting: return "starting"; case .running: return "running"; case .stopping: return "stopping" }
            },
            "runnerFake": Runner.shared.fake, "runnerJournal": Runner.shared.journal, "realLaunches": Runner.shared.realLaunches,
        ]
    }
}
