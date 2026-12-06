// DS WinPortSoft — запуск Windows-игр на Маке. Wine 11 (Sikarugir) + графика DXMT / DXVK / D3DMetal,
// библиотека игр Steam и своих .exe с обложками, бутылки, установка из файла. Обычная программа с окном (не строка меню).
// Движок и обёртка — «Компоненты» с публичных выпусков GitHub (Sikarugir-App), не с нашего сервера.
import AppKit
import SwiftUI

let SYMBOL = "gamecontroller.fill"
let TAGLINE = "app.tagline"
let FEED = "https://dstudio.com.ua/soft/ds-winportsoft/latest.json"   // запасной; основной адрес — GitHub (Info.plist DSUpdateFeeds)

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var store: Store!

    static func main() {
        let app = NSApplication.shared
        if MainActor.assumeIsolated({ kitHandleCLI(symbol: SYMBOL, name: Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? L("app.name"), tagline: TAGLINE) }) { return }
        let d = AppDelegate()
        app.delegate = d
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        var cfg = KitConfig(tagline: TAGLINE, symbol: SYMBOL, updateFeed: FEED)
        cfg.features = [("gamecontroller.fill", "feat.library"),
                        ("shippingbox.fill", "feat.engine"),
                        ("sparkles.tv", "feat.graphics")]
        var specs = [
            ComponentSpec(id: EngineIDs.engine, title: "comp.engine", detail: "comp.engine.detail", symbol: "wineglass",
                          url: URL(string: EngineIDs.engineURL + EngineIDs.engineFile)!,
                          sha256: "67e29fb3d74f363af39c69ba11f9b13a79812c5db07cf4748672658e4a200a0e", size: 167_322_744,
                          fileName: EngineIDs.engineFile, recommended: true),
            ComponentSpec(id: EngineIDs.wrapper, title: "comp.wrapper", detail: "comp.wrapper.detail", symbol: "shippingbox.and.arrow.backward",
                          url: URL(string: EngineIDs.wrapperURL + EngineIDs.wrapperFile)!,
                          sha256: "3604e2b9cecca69d8251d4e6104bff509e754b39e3b9d0bfb6b8c96294f505f4", size: 95_811_820,
                          fileName: EngineIDs.wrapperFile, recommended: true),
        ]
        // для проверки ошибок: подменить адрес компонентов (локальный сервер)
        if let base = ProcessInfo.processInfo.environment["DEMO_COMPONENT_BASE"] {
            specs = specs.map { c in ComponentSpec(id: c.id, title: c.title, detail: c.detail, symbol: c.symbol, url: URL(string: base + c.fileName)!,
                                                   sha256: c.sha256, size: c.size, fileName: c.fileName, recommended: c.recommended) }
        }
        cfg.components = specs
        cfg.generalPane = { AnyView(GamesGeneral()) }
        cfg.onboardingFinish = { AnyView(OnboardingFinish()) }
        cfg.offersLaunchAtLogin = false
        cfg.aboutNote = "about.note"
        cfg.stateDump = { [weak self] in
            var d = self?.store?.stateDump() ?? [:]
            d["engine"] = Engine.shared.stateDump()
            d["layoutFake"] = LayoutGuard.shared.fakeSwitches
            return d
        }
        cfg.onUninstall = { LayoutGuard.shared.restore(); return true }
        Kit.start(cfg)
        store = Store()
        buildMenu()
        installHooks()
        LayoutGuard.shared.start()
        Engine.shared.observe(); Engine.shared.refresh()
        showMain()
    }

    func showMain() {
        let w = Kit.shared.window("main", title: Kit.shared.name, size: NSSize(width: 1180, height: 760), resizable: true) { RootView(s: self.store) }
        w.minSize = NSSize(width: 980, height: 620)
        w.titleVisibility = .hidden
    }

    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { if !hasVisibleWindows { showMain() }; return true }
    func applicationWillTerminate(_ n: Notification) { LayoutGuard.shared.restore() }

    // MARK: меню

    func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let app = NSMenu()
        app.addItem(item(L("menu.about.app", Kit.shared.name), #selector(openAbout)))
        app.addItem(item(L("menu.checkupdates"), #selector(checkUpdates)))
        app.addItem(.separator())
        app.addItem(item(L("menu.settings.dots"), #selector(openSettings), key: ","))
        app.addItem(.separator())
        app.addItem(withTitle: L("menu.hide", Kit.shared.name), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: L("menu.quit.app", Kit.shared.name), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app

        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: L("menu.edit"))
        edit.addItem(withTitle: L("menu.undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(.separator())
        edit.addItem(withTitle: L("menu.cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("menu.copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("menu.paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("menu.selectall"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit

        let gamesItem = NSMenuItem(); main.addItem(gamesItem)
        let games = NSMenu(title: L("menu.games"))
        games.addItem(item(L("menu.library"), #selector(openLibrary), key: "1"))
        games.addItem(item(L("menu.reload"), #selector(reloadLibrary), key: "r"))
        games.addItem(item(L("menu.play"), #selector(playSelected), key: "\r"))
        games.addItem(.separator())
        games.addItem(item(L("side.newbottle"), #selector(newBottle), key: "n"))
        games.addItem(item(L("act.install"), #selector(installGame), key: "i"))
        gamesItem.submenu = games

        let winItem = NSMenuItem(); main.addItem(winItem)
        let win = NSMenu(title: L("menu.window"))
        win.addItem(withTitle: L("menu.minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: L("menu.close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winItem.submenu = win
        NSApp.windowsMenu = win
        NSApp.mainMenu = main
    }

    func item(_ t: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: t, action: sel, keyEquivalent: key); i.target = self; return i
    }

    @objc func openAbout() { Kit.shared.showSettings("about") }
    @objc func openSettings() { Kit.shared.showSettings() }
    @objc func checkUpdates() { Kit.shared.showSettings("updates"); Kit.shared.updater.check(manual: true) }
    @objc func openLibrary() { showMain() }
    @objc func reloadLibrary() { store.reload(); store.say(L("toast.reloaded"), "arrow.clockwise") }
    @objc func playSelected() { if let g = store.selected { store.play(g) } }
    @objc func newBottle() { showMain(); if Engine.shared.ready { store.modal = .newBottle } }
    @objc func installGame() { showMain(); if Engine.shared.ready && !store.bottles.isEmpty { store.modal = .install(store.defaultBottle?.id, nil) } }

    // MARK: тестовые хуки (только DSKIT_TEST — основа ставит их лишь в режиме проверки)

    func installHooks() {
        let h = Kit.shared.hooks
        h.on("main") { [weak self] _ in self?.showMain() }
        h.on("demo") { [weak self] a in self?.store.loadDemo(a.first ?? "library") }
        h.on("select") { [weak self] a in
            guard let s = self?.store else { return }
            let q = a.joined(separator: " ").lowercased()
            s.selection = q.isEmpty ? nil : s.games.first { $0.name.lowercased().contains(q) }?.id
        }
        h.on("filter") { [weak self] a in
            guard let s = self?.store else { return }
            let q = a.joined(separator: " ")
            s.filter = q.isEmpty ? nil : s.bottles.first { $0.name == q }?.id
        }
        h.on("search") { [weak self] a in self?.store.search = a.joined(separator: " ") }
        h.on("modal") { [weak self] a in
            guard let s = self?.store else { return }
            let b = s.defaultBottle?.id
            switch a.first {
            case "install": s.modal = .install(b, a.count > 1 ? URL(fileURLWithPath: a.dropFirst().joined(separator: " ")) : nil)
            case "add": s.modal = .add(b)
            case "new": s.modal = .newBottle
            case "connect": s.modal = .connect
            case "license": s.modal = .license
            case "delete": if let id = s.bottles.first(where: { $0.hasSteam })?.id ?? b { s.modal = .deleteBottle(id) }
            case "cover": if let g = s.selected ?? s.games.first { s.modal = .cover(g.id) }
            default: s.modal = nil
            }
        }
        h.on("toast") { [weak self] a in self?.store.say(a.joined(separator: " ")) }
        h.on("busy") { [weak self] a in
            guard let s = self?.store else { return }
            if a.first == "off" { s.busyBottle = nil } else { s.busyBottle = s.bottles.first?.id ?? "x"; s.busyText = L("busy.create", a.joined(separator: " ")) }
        }
        h.on("run") { [weak self] a in   // run <starting|running|login|idle> — состояние выбранной игры (снимок)
            guard let s = self?.store, let g = s.selected else { return }
            switch a.first {
            case "starting": s.run[g.id] = .starting(L("run.starting"))
            case "login": s.run[g.id] = .starting(L("run.login"))
            case "running": s.run[g.id] = .running
            default: s.run[g.id] = .idle
            }
        }
        h.on("play") { [weak self] _ in if let s = self?.store, let g = s.selected { s.play(g) } }
        h.on("rosetta") { a in Engine.shared.fakeRosetta = a.first.map { $0 == "1" } }
        h.on("license") { [weak self] a in self?.store.acceptLicense(a.first == "1") }
        h.on("create") { [weak self] a in self?.store.createBottle(a.joined(separator: " ")) }
        h.on("layout") { a in LayoutGuard.shared.tick(a.isEmpty ? nil : URL(fileURLWithPath: a.joined(separator: " "))) }
        h.on("selftest") { a in
            guard let out = a.first else { return }
            Task { @MainActor in
                let r = await SelfTest.run()
                if let d = try? JSONSerialization.data(withJSONObject: r, options: [.prettyPrinted, .sortedKeys]) { try? d.write(to: URL(fileURLWithPath: out)) }
            }
        }
    }
}

// MARK: - «Основное»

struct GamesGeneral: View {
    @ObservedObject var s: Store = Store.shared!
    @ObservedObject var engine = Engine.shared
    var body: some View {
        VStack(alignment: .leading, spacing: DS.s5) {
            SettingsGroup(L("gen.games")) {
                SettingsRow("keyboard", L("gen.layout"), detail: L("gen.layout.detail")) {
                    KitToggle(isOn: Binding(get: { s.lib.englishLayout }, set: { s.lib.englishLayout = $0; s.save(); if !$0 { LayoutGuard.shared.restore() } }))
                }
                SettingsRow("apple.logo", L("gen.d3dmetal"), detail: !isAppleSilicon ? L("gen.d3dmetal.intel") : s.lib.d3dmetalAccepted ? L("gen.d3dmetal.on") : L("gen.d3dmetal.off"), divider: false) {
                    if isAppleSilicon {
                        if s.lib.d3dmetalAccepted { SecondaryButton(title: L("gen.d3dmetal.revoke")) { s.acceptLicense(false) } }
                        else { SecondaryButton(title: L("gen.d3dmetal.read"), symbol: "doc.text") { Kit.shared.close("settings"); (NSApp.delegate as? AppDelegate)?.showMain(); s.modal = .license } }
                    }
                }
            }
            SettingsGroup(L("gen.files")) {
                SettingsRow("folder", L("gen.files.bottles"), detail: L("gen.files.bottles.detail"), divider: false) {
                    HStack(spacing: 8) {
                        SecondaryButton(title: L("gen.files.open"), symbol: "folder") { try? FileManager.default.createDirectory(at: Paths.bottles, withIntermediateDirectories: true); s.reveal(Paths.bottles) }
                        SecondaryButton(title: L("gen.files.logs"), symbol: "doc.text") { try? FileManager.default.createDirectory(at: Paths.logs, withIntermediateDirectories: true); s.reveal(Paths.logs) }
                    }
                }
            }
            Text(L("gen.credits")).font(DS.small).foregroundStyle(DS.faint).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct OnboardingFinish: View {
    var body: some View {
        VStack(spacing: 10) {
            Text(L("finish.hint")).font(.system(size: 14)).foregroundStyle(DS.dim).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                StatusPill(text: L("finish.free"), symbol: "heart.fill", kind: .ok)
                StatusPill(text: L("finish.github"), symbol: "checkmark.shield.fill", kind: .info)
            }
        }
        .frame(maxWidth: 440)
    }
}
