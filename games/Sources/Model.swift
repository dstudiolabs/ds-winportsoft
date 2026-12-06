// Модель DS WinPortSoft: пути, бутылки, игры, поиск игр Steam, графика, запуск Wine.
// Логика скопирована из DGames (программа «Игры» владельца) и сделана независимой: всё лежит в папке программы
// (~/Library/Application Support/ua.dstudio.winportsoft/), движок и обёртка — из «Компонентов» (GitHub Sikarugir-App),
// ничего из ~/Games и с наших серверов.
import AppKit
import SwiftUI

// MARK: - Пути

@MainActor
enum Paths {
    static var root: URL { Kit.shared.supportDir }
    static var bottles: URL { root.appendingPathComponent("Bottles") }
    static var config: URL { root.appendingPathComponent("library.json") }
    static var logs: URL { root.appendingPathComponent("Logs") }
    static var covers: URL { root.appendingPathComponent("Covers") }
    static var downloads: URL { root.appendingPathComponent("Downloads") }
    static var home: URL { URL(fileURLWithPath: NSHomeDirectory()) }
}

// MARK: - Графика

enum Graphics: String, Codable, CaseIterable, Identifiable {
    case d3dmetal, dxmt, dxvk
    var id: String { rawValue }
    var title: String {
        switch self { case .d3dmetal: return "D3DMetal"; case .dxmt: return "DXMT"; case .dxvk: return "DXVK" }
    }
    var hintKey: String { "gfx.\(rawValue).hint" }
    var symbol: String {
        switch self { case .d3dmetal: return "apple.logo"; case .dxmt: return "cpu"; case .dxvk: return "square.stack.3d.up" }
    }
}

/// Mac на Apple silicon (D3DMetal работает только на нём)
let isAppleSilicon: Bool = {
    var v: Int32 = 0; var n = MemoryLayout<Int32>.size
    if sysctlbyname("hw.optional.arm64", &v, &n, nil, 0) == 0 { return v == 1 }
    return false
}()

// MARK: - Сохраняемые настройки

struct GameSettings: Codable, Equatable {
    var graphics: Graphics? = nil      // nil — по умолчанию (D3DMetal, если принята лицензия Apple, иначе DXMT)
    var metalHUD = false
    var exe: String?                   // свой .exe вместо найденного (путь Mac)
    var args: String = ""
}

struct CustomGame: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var bottle: String                 // id бутылки (путь .app)
    var name: String
    var exe: String                    // путь Mac к .exe
}

struct LibraryFile: Codable {
    var settings: [String: GameSettings] = [:]
    var custom: [CustomGame] = []
    var hidden: [String] = []
    /// свои обёртки Sikarugir/Wineskin, подключённые человеком (пути .app вне папки программы)
    var external: [String] = []
    var englishLayout = true
    /// человек прочитал и принял лицензию Apple Game Porting Toolkit (D3DMetal)
    var d3dmetalAccepted = false

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        settings = (try? c.decode([String: GameSettings].self, forKey: .settings)) ?? [:]
        custom = (try? c.decode([CustomGame].self, forKey: .custom)) ?? []
        hidden = (try? c.decode([String].self, forKey: .hidden)) ?? []
        external = (try? c.decode([String].self, forKey: .external)) ?? []
        englishLayout = (try? c.decode(Bool.self, forKey: .englishLayout)) ?? true
        d3dmetalAccepted = (try? c.decode(Bool.self, forKey: .d3dmetalAccepted)) ?? false
    }
}

// MARK: - Бутылка и игра

struct Bottle: Identifiable, Hashable {
    let url: URL                       // …/Bottles/Steam.app
    var external = false
    var id: String { url.standardizedFileURL.path }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var support: URL { url.appendingPathComponent("Contents/SharedSupport") }
    var prefix: URL { support.appendingPathComponent("prefix") }
    var wine: URL { support.appendingPathComponent("wine") }
    var driveC: URL { prefix.appendingPathComponent("drive_c") }
    var steamDir: URL { driveC.appendingPathComponent("Program Files (x86)/Steam") }
    var hasSteam: Bool { FileManager.default.fileExists(atPath: steamDir.appendingPathComponent("steam.exe").path) }

    /// путь Mac → путь Windows внутри бутылки
    func windowsPath(_ mac: URL) -> String {
        let p = mac.standardizedFileURL.path, c = driveC.standardizedFileURL.path
        if p.hasPrefix(c + "/") || p == c { return "C:" + p.dropFirst(c.count).replacingOccurrences(of: "/", with: "\\") }
        return "Z:" + p.replacingOccurrences(of: "/", with: "\\")
    }

    /// похоже ли на бутылку-обёртку (есть prefix/drive_c)
    static func looksValid(_ u: URL) -> Bool {
        FileManager.default.fileExists(atPath: u.appendingPathComponent("Contents/SharedSupport/prefix/drive_c").path)
    }
}

enum GameKind: Equatable { case steam(appid: String), custom(id: String) }

struct Game: Identifiable, Hashable {
    let id: String                     // steam:<appid>@<bottle> | custom:<uuid>
    let kind: GameKind
    let bottle: Bottle
    var name: String
    var folder: URL?
    var exe: URL?
    var sizeBytes: Int64 = 0
    var cover: URL?
    var hero: URL?
    var icon: URL?
    var needsUpdate = false

    static func == (a: Game, b: Game) -> Bool {
        a.id == b.id && a.exe == b.exe && a.name == b.name && a.needsUpdate == b.needsUpdate && a.cover == b.cover && a.hero == b.hero && a.icon == b.icon
    }
    func hash(into h: inout Hasher) { h.combine(id) }
    var isSteam: Bool { if case .steam = kind { return true }; return false }
}

// MARK: - Поиск игр

enum Scanner {
    static let skipExe = ["crash", "unins", "redist", "setup", "vc_", "vcredist", "dxsetup", "prereq", "easyanticheat",
                          "battleye", "report", "helper", "unitycrash", "launcherpatcher", "dotnet", "directx", "install"]

    static func bottles(in dir: URL, external: [String]) -> [Bottle] {
        let fm = FileManager.default
        var out: [Bottle] = []
        if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            out += items.filter { $0.pathExtension == "app" && Bottle.looksValid($0) }.map { Bottle(url: $0) }
        }
        for p in external {
            let u = URL(fileURLWithPath: p)
            if Bottle.looksValid(u), !out.contains(where: { $0.id == u.standardizedFileURL.path }) { out.append(Bottle(url: u, external: true)) }
        }
        return out.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func steamGames(in b: Bottle) -> [Game] {
        let apps = b.steamDir.appendingPathComponent("steamapps")
        guard let files = try? FileManager.default.contentsOfDirectory(at: apps, includingPropertiesForKeys: nil) else { return [] }
        var out: [Game] = []
        for f in files where f.lastPathComponent.hasPrefix("appmanifest_") {
            guard let txt = try? String(contentsOf: f, encoding: .utf8) else { continue }
            let v = vdf(txt)
            guard let appid = v["appid"], let name = v["name"], let dir = v["installdir"] else { continue }
            if name.hasPrefix("Steamworks") || name.hasPrefix("Proton") { continue }
            let folder = apps.appendingPathComponent("common/\(dir)")
            var g = Game(id: "steam:\(appid)@\(b.id)", kind: .steam(appid: appid), bottle: b, name: name, folder: folder)
            g.exe = mainExe(in: folder)
            g.sizeBytes = Int64(v["SizeOnDisk"] ?? "0") ?? 0
            g.needsUpdate = (Int(v["StateFlags"] ?? "4") ?? 4) != 4
            let art = art(b, appid)
            g.cover = art.cover; g.hero = art.hero
            out.append(g)
        }
        return out
    }

    /// очень простой разбор Valve KeyValues: только верхние "ключ" "значение"
    static func vdf(_ s: String) -> [String: String] {
        var d: [String: String] = [:]
        for line in s.split(separator: "\n") {
            let parts = line.split(separator: "\"", omittingEmptySubsequences: false)
            if parts.count >= 5 { let k = String(parts[1]); if d[k] == nil { d[k] = String(parts[3]) } }
        }
        return d
    }

    static func art(_ b: Bottle, _ appid: String) -> (cover: URL?, hero: URL?) {
        let dir = b.steamDir.appendingPathComponent("appcache/librarycache/\(appid)")
        var found: [String: URL] = [:]
        if let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) {
            for case let u as URL in e { found[u.lastPathComponent] = found[u.lastPathComponent] ?? u }
        }
        let cover = found["library_600x900.jpg"] ?? found["library_capsule.jpg"]
        let hero = found["library_hero.jpg"] ?? found["library_header.jpg"] ?? found["header.jpg"]
        return (cover, hero)
    }

    static func mainExe(in folder: URL) -> URL? {
        let fm = FileManager.default
        guard let e = fm.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else { return nil }
        var best: (URL, Int, Int)? = nil   // url, depth, size
        let base = folder.pathComponents.count
        for case let u as URL in e {
            let depth = u.pathComponents.count - base
            if depth > 4 { e.skipDescendants(); continue }
            guard u.pathExtension.lowercased() == "exe" else { continue }
            let n = u.lastPathComponent.lowercased()
            if skipExe.contains(where: { n.contains($0) }) { continue }
            let size = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if let b = best { if depth < b.1 || (depth == b.1 && size > b.2) { best = (u, depth, size) } } else { best = (u, depth, size) }
        }
        return best?.0
    }
}

// MARK: - Запуск Wine

/// Окружение Wine для бутылки — как у запускалки обёртки Sikarugir (из DGames/scripts/wrap-wine).
/// Без WINEDLLPATH Wine 11 молча не стартует дочерние процессы («failed to start wineboot»).
enum WineEnv {
    static func make(_ b: Bottle, gfx: Graphics, hud: Bool) -> [String: String] {
        let c = b.url.appendingPathComponent("Contents").path, s = b.support.path, w = b.wine.path
        var e: [String: String] = [
            "WINEPREFIX": "\(s)/prefix", "CX_ROOT": w, "PATH": "\(w)/bin:/usr/bin:/bin:/usr/sbin:/sbin",
            "DYLD_FALLBACK_LIBRARY_PATH": "\(w)/lib:\(w)/lib64:\(c)/Frameworks:\(c)/Frameworks/GStreamer.framework/Libraries:/usr/lib:/usr/libexec:/usr/lib/system",
            "WINEDLLPATH": "\(w)/lib/x86_64-windows:\(w)/lib/i386-windows:\(w)/lib/x86_64-unix",
            "WINEDLLPATH_PREPEND": "\(s)/renderer/\(gfx.rawValue)/wine",
            "WINEDLLPATH_DXMT": "\(s)/renderer/dxmt/wine",
            "GST_PLUGIN_PATH": "\(c)/Frameworks/GStreamer.framework/Libraries/gstreamer-1.0",
            "VK_DRIVER_FILES": "\(c)/Resources/vulkan/icd.d/kosmickrisp_mesa_icd.json", "DRIRC_CONFIGDIR": "\(c)/Resources/drirc.d",
            "WINEMSYNC": "1", "WINEBOOT_HIDE_DIALOG": "1", "ROSETTA_ADVERTISE_AVX": "1", "CX_FWD_COMPAT_GL_CTX": "1",
            "SikarugirAppWine11": "1", "MVK_CONFIG_RESUME_LOST_DEVICE": "1", "DXMT_ALLOW_CROSS_PROCESS_SWAPCHAIN": "1",
            "DOTNET_EnableWriteXorExecute": "0", "SDL_JOYSTICK_MFI": "0", "WINEDEBUG": "-all", "MTL_HUD_ENABLED": hud ? "1" : "0",
        ]
        // D3DMetal — только когда выбран (и человек принял лицензию Apple); иначе пути к нему не даём вовсе
        if gfx == .d3dmetal {
            e["WINEDLLPATH_D3DMETAL"] = "\(s)/renderer/d3dmetal/wine"
            e["CX_D3DMETALPATH"] = "\(s)/renderer/d3dmetal"
            e["CX_APPLEGPTK_LIBD3DSHARED_PATH"] = "\(s)/renderer/d3dmetal/external/libd3dshared.dylib"
            e["CX_APPLEGPT_LIBD3DSHARED_PATH"] = "\(s)/renderer/d3dmetal/external/libd3dshared.dylib"
        }
        switch gfx {
        case .dxvk:
            e["VK_DRIVER_FILES"] = "\(c)/Resources/vulkan/icd.d/MoltenVK_icd.json"; e["DXVK_ASYNC"] = "1"
            e["WINEDLLOVERRIDES"] = "dxgi,d3d9,d3d10core,d3d11=n,b"
        case .dxmt: e["WINEDLLOVERRIDES"] = "dxgi,d3d10core,d3d11,winemetal=n,b"
        case .d3dmetal: break
        }
        return e
    }
}

/// Запуск процессов Wine. В режиме проверки (DSKIT_TEST / WPS_FAKE) НИЧЕГО не запускается — команды только
/// записываются (видно в state), чтобы проверки не открывали окна Wine на экране владельца.
@MainActor
final class Runner {
    static let shared = Runner()
    let fake: Bool = {
        let e = ProcessInfo.processInfo.environment
        return e["DSKIT_TEST"] == "1" || e["WPS_FAKE"] == "1"
    }()
    /// что «запустили бы» в режиме проверки
    private(set) var journal: [String] = []
    /// сколько настоящих процессов запущено (в режиме проверки обязано быть 0)
    private(set) var realLaunches = 0

    /// wine <args> в бутылке. wait — дождаться (код возврата), иначе — сразу 0.
    nonisolated func wine(_ b: Bottle, _ args: [String], gfx: Graphics = .dxmt, hud: Bool = false, cwd: URL? = nil,
                          log: URL? = nil, wait: Bool) async -> Int32 {
        let tool = args.first == "--kill" ? "wineserver" : "wine"
        let a = args.first == "--kill" ? ["-k"] : args
        return await exec(b.wine.appendingPathComponent("bin/\(tool)"), a, env: WineEnv.make(b, gfx: gfx, hud: hud), cwd: cwd, log: log, wait: wait)
    }

    nonisolated func exec(_ tool: URL, _ args: [String], env: [String: String] = [:], cwd: URL? = nil, log: URL? = nil, wait: Bool) async -> Int32 {
        let isFake = await MainActor.run { () -> Bool in
            if fake { journal.append(([tool.lastPathComponent] + args).joined(separator: " ")); if journal.count > 200 { journal.removeFirst() } }
            return fake
        }
        if isFake { return 0 }
        // вторая защита: даже если флаг потерялся — в режиме проверки настоящий запуск запрещён
        if ProcessInfo.processInfo.environment["DSKIT_TEST"] == "1" { return -2 }
        let p = Process()
        p.executableURL = tool
        p.arguments = args
        var e = ProcessInfo.processInfo.environment
        for k in e.keys where k.hasPrefix("WINE") || k.hasPrefix("DYLD") || k.hasPrefix("CLAUDE") { e[k] = nil }
        env.forEach { e[$0] = $1 }
        p.environment = e
        if let cwd { p.currentDirectoryURL = cwd }
        if let log {
            try? FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: log.path, contents: nil)
            if let h = try? FileHandle(forWritingTo: log) { p.standardOutput = h; p.standardError = h }
        } else { p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice }
        p.standardInput = FileHandle.nullDevice
        await MainActor.run { realLaunches += 1 }
        return await withCheckedContinuation { cont in
            p.terminationHandler = { pr in if wait { cont.resume(returning: pr.terminationStatus) } }
            do { try p.run() } catch { cont.resume(returning: -1); return }
            if !wait { cont.resume(returning: 0) }
        }
    }

    /// вывод команды (reg query и т. п.)
    nonisolated func output(_ b: Bottle, _ args: [String]) async -> String {
        if await MainActor.run(body: { fake }) { return "" }
        if ProcessInfo.processInfo.environment["DSKIT_TEST"] == "1" { return "" }
        let p = Process(); let pipe = Pipe()
        p.executableURL = b.wine.appendingPathComponent("bin/wine"); p.arguments = args
        var e = ProcessInfo.processInfo.environment
        for k in e.keys where k.hasPrefix("WINE") || k.hasPrefix("DYLD") { e[k] = nil }
        WineEnv.make(b, gfx: .dxmt, hud: false).forEach { e[$0] = $1 }
        p.environment = e
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return String(decoding: d, as: UTF8.self)
    }
}

enum Shell {
    /// pid → командная строка всех процессов
    static func processes() -> [(Int32, String)] {
        let p = Process(); let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/ps"); p.arguments = ["-axww", "-o", "pid=,command="]
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { l in
            let t = l.trimmingCharacters(in: .whitespaces)
            guard let sp = t.firstIndex(of: " "), let pid = Int32(t[..<sp]) else { return nil }
            return (pid, String(t[sp...]).trimmingCharacters(in: .whitespaces))
        }
    }

    static func output(_ path: String, _ args: [String]) -> String {
        let p = Process(); let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return String(decoding: d, as: UTF8.self)
    }

    /// разобрать вывод `reg query … /v ActiveUser`: ≠ 0 — Steam вошёл в аккаунт
    static func steamUserFromReg(_ out: String) -> Bool {
        guard let r = out.range(of: "0x") else { return false }
        let hex = out[r.upperBound...].prefix { $0.isHexDigit }
        return (Int(hex, radix: 16) ?? 0) != 0
    }
}
