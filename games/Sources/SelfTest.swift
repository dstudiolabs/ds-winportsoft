// Демо-библиотека для снимков и самопроверка функции — только в режиме проверки (тестовый профиль DSKIT_PROFILE).
// Никакого настоящего Wine: Runner в режиме проверки ничего не запускает, раскладка не переключается.
import AppKit
import SwiftUI

extension Store {
    /// demo library|empty|nobottle|setup — правдоподобные данные в папке тестового профиля (вымышленные игры)
    func loadDemo(_ kind: String) {
        guard Kit.shared.isTest else { return }
        let fm = FileManager.default
        try? fm.removeItem(at: Paths.bottles)
        lib = LibraryFile(); selection = nil; filter = nil; search = ""; modal = nil; run = [:]
        demo = kind != "setup"
        if kind == "library" || kind == "empty" {
            let steam = Bottle(url: Paths.bottles.appendingPathComponent("Steam.app"))
            try? fm.createDirectory(at: steam.steamDir.appendingPathComponent("steamapps/common"), withIntermediateDirectories: true)
            fm.createFile(atPath: steam.steamDir.appendingPathComponent("steam.exe").path, contents: Data())
            if kind == "library" {
                let list: [(String, String, String, Int64, Int)] = [("1001", "Northwind Saga", "NorthwindSaga", 48_200_000_000, 4),
                                                                ("1002", "Iron Harbor", "IronHarbor", 21_700_000_000, 4),
                                                                ("1003", "Frostline", "Frostline", 9_400_000_000, 6),
                                                                ("1004", "Pixel Rally", "PixelRally", 3_100_000_000, 4)]
                for (id, name, dir, size, flags) in list {
                    let folder = steam.steamDir.appendingPathComponent("steamapps/common/\(dir)/Bin")
                    try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
                    fm.createFile(atPath: folder.appendingPathComponent("\(dir).exe").path, contents: Data(count: 1024))
                    let m = "\"AppState\"\n{\n\t\"appid\"\t\t\"\(id)\"\n\t\"name\"\t\t\"\(name)\"\n\t\"StateFlags\"\t\t\"\(flags)\"\n\t\"installdir\"\t\t\"\(dir)\"\n\t\"SizeOnDisk\"\t\t\"\(size)\"\n}\n"
                    try? m.write(to: steam.steamDir.appendingPathComponent("steamapps/appmanifest_\(id).acf"), atomically: true, encoding: .utf8)
                }
                let own = Bottle(url: Paths.bottles.appendingPathComponent("Retro.app"))
                for (name, dir) in [("Old Mill Tycoon", "OldMill"), ("Space Courier", "SpaceCourier")] {
                    let folder = own.driveC.appendingPathComponent("Games/\(dir)")
                    try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
                    let exe = folder.appendingPathComponent("\(dir).exe")
                    fm.createFile(atPath: exe.path, contents: Data(count: 512))
                    lib.custom.append(CustomGame(bottle: own.id, name: name, exe: exe.path))
                }
            }
        }
        reload()
    }
}

@MainActor
enum SelfTest {
    static func run() async -> [String: Any] {
        var r: [String: Any] = [:]
        var all = true
        func check(_ name: String, _ ok: Bool, _ note: String = "") { r[name] = ok ? "ok" : "FAIL \(note)"; if !ok { all = false } }
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("wps-selftest-\(UUID().uuidString.prefix(6))")
        try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        // 0. безопасность: режим проверки → никакого настоящего запуска
        check("runner_fake_in_test", Runner.shared.fake)
        let before = Runner.shared.realLaunches

        // 1. разбор Valve KeyValues
        let v = Scanner.vdf("\"AppState\"\n{\n\t\"appid\"\t\t\"292030\"\n\t\"name\"\t\t\"The Game\"\n\t\"installdir\"\t\t\"TheGame\"\n}")
        check("vdf_parse", v["appid"] == "292030" && v["name"] == "The Game" && v["installdir"] == "TheGame", "\(v)")

        // 2. путь Mac → путь Windows
        let b = Bottle(url: tmp.appendingPathComponent("B.app"))
        try? fm.createDirectory(at: b.driveC.appendingPathComponent("Games/X"), withIntermediateDirectories: true)
        let inC = b.windowsPath(b.driveC.appendingPathComponent("Games/X/run.exe"))
        let outC = b.windowsPath(URL(fileURLWithPath: "/Volumes/Games/Downloads/setup.exe"))
        check("windows_path_drive_c", inC == "C:\\Games\\X\\run.exe", inC)
        check("windows_path_outside_z", outC == "Z:\\Volumes\\Games\\Downloads\\setup.exe", outC)
        check("bottle_valid", Bottle.looksValid(b.url) && !Bottle.looksValid(tmp))

        // 3. главный .exe: пропускает установщики/крэш-репортеры, берёт ближний и крупный
        let g = tmp.appendingPathComponent("Game")
        try? fm.createDirectory(at: g.appendingPathComponent("Bin"), withIntermediateDirectories: true)
        fm.createFile(atPath: g.appendingPathComponent("unins000.exe").path, contents: Data(count: 9000))
        fm.createFile(atPath: g.appendingPathComponent("CrashReporter.exe").path, contents: Data(count: 9000))
        fm.createFile(atPath: g.appendingPathComponent("Bin/Game.exe").path, contents: Data(count: 5000))
        fm.createFile(atPath: g.appendingPathComponent("Bin/Tool.exe").path, contents: Data(count: 100))
        check("main_exe_heuristic", Scanner.mainExe(in: g)?.lastPathComponent == "Game.exe", Scanner.mainExe(in: g)?.lastPathComponent ?? "nil")

        // 4. окружение Wine для каждой графики
        let eD = WineEnv.make(b, gfx: .dxmt, hud: false), eV = WineEnv.make(b, gfx: .dxvk, hud: true), eM = WineEnv.make(b, gfx: .d3dmetal, hud: false)
        check("env_winedllpath", (eD["WINEDLLPATH"] ?? "").contains("/lib/x86_64-windows") && eD["WINEPREFIX"]?.hasSuffix("/SharedSupport/prefix") == true)
        check("env_dxmt", eD["WINEDLLOVERRIDES"]?.contains("winemetal=n,b") == true && eD["CX_D3DMETALPATH"] == nil, "\(eD["WINEDLLOVERRIDES"] ?? "")")
        check("env_dxvk_moltenvk", eV["VK_DRIVER_FILES"]?.hasSuffix("MoltenVK_icd.json") == true && eV["MTL_HUD_ENABLED"] == "1")
        check("env_d3dmetal_only_when_chosen", eM["CX_D3DMETALPATH"]?.hasSuffix("renderer/d3dmetal") == true && eM["WINEDLLOVERRIDES"] == nil)

        // 5. Steam: игры из appmanifest, нужен ли апдейт, вход по реестру
        let sb = Bottle(url: tmp.appendingPathComponent("S.app"))
        let apps = sb.steamDir.appendingPathComponent("steamapps")
        try? fm.createDirectory(at: apps.appendingPathComponent("common/Foo/bin"), withIntermediateDirectories: true)
        fm.createFile(atPath: apps.appendingPathComponent("common/Foo/bin/Foo.exe").path, contents: Data(count: 10))
        try? "\"AppState\"\n{\n\"appid\" \"7\"\n\"name\" \"Foo\"\n\"installdir\" \"Foo\"\n\"StateFlags\" \"6\"\n}".write(to: apps.appendingPathComponent("appmanifest_7.acf"), atomically: true, encoding: .utf8)
        try? "\"AppState\"\n{\n\"appid\" \"228980\"\n\"name\" \"Steamworks Common Redistributables\"\n\"installdir\" \"SW\"\n}".write(to: apps.appendingPathComponent("appmanifest_228980.acf"), atomically: true, encoding: .utf8)
        let sg = Scanner.steamGames(in: sb)
        check("steam_games_scan", sg.count == 1 && sg.first?.name == "Foo" && sg.first?.exe?.lastPathComponent == "Foo.exe" && sg.first?.needsUpdate == true, "\(sg.map(\.name))")
        check("steam_login_reg", Shell.steamUserFromReg("    ActiveUser    REG_DWORD    0x1a2b3c") && !Shell.steamUserFromReg("    ActiveUser    REG_DWORD    0x0") && !Shell.steamUserFromReg(""))

        // 6. имя бутылки
        check("bottle_name_rules", Store.nameProblem("Steam", existing: [Bottle(url: URL(fileURLWithPath: "/x/steam.app"))]) == "bottle.err.exists"
              && Store.nameProblem("a/b", existing: []) == "bottle.err.chars" && Store.nameProblem("Games", existing: []) == nil
              && Store.nameProblem(String(repeating: "x", count: 41), existing: []) == "bottle.err.long")

        // 7. распаковка tar.xz (как у компонентов) и снятие карантина
        let src = tmp.appendingPathComponent("src/wswine.bundle/bin")
        try? fm.createDirectory(at: src, withIntermediateDirectories: true)
        fm.createFile(atPath: src.appendingPathComponent("wine").path, contents: Data("#!/bin/sh\n".utf8))
        let arc = tmp.appendingPathComponent("e.tar.xz")
        let (tc, _) = KitRun.tar(["-cJf", arc.path, "-C", tmp.appendingPathComponent("src").path, "wswine.bundle"])
        let dest = tmp.appendingPathComponent("Components/engine/unpacked")
        try? fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        let err = tc == 0 ? Engine.extract(arc, into: dest) : "tar \(tc)"
        check("unpack_tar_xz", err == nil && fm.fileExists(atPath: dest.appendingPathComponent("wswine.bundle/bin/wine").path), err ?? "")
        check("unpack_no_leftovers", !fm.fileExists(atPath: dest.deletingLastPathComponent().appendingPathComponent("unpacking").path))
        let bad = tmp.appendingPathComponent("bad.tar.xz"); try? Data("not an archive".utf8).write(to: bad)
        check("unpack_broken_archive_error", Engine.extract(bad, into: tmp.appendingPathComponent("x/unpacked")) != nil)

        // 8. D3DMetal — только после принятия лицензии и только на Apple silicon
        let s = Store.shared!
        let keep = s.lib.d3dmetalAccepted
        s.lib.d3dmetalAccepted = false
        let fakeGame = Game(id: "custom:selftest", kind: .custom(id: "selftest"), bottle: b, name: "T")
        s.lib.settings[fakeGame.id] = GameSettings(graphics: .d3dmetal)
        check("d3dmetal_blocked_without_license", s.graphics(fakeGame) == .dxmt && s.defaultGraphics == .dxmt)
        s.lib.d3dmetalAccepted = true
        check("d3dmetal_after_license", s.graphics(fakeGame) == (isAppleSilicon ? .d3dmetal : .dxmt))
        s.lib.d3dmetalAccepted = keep; s.lib.settings[fakeGame.id] = nil

        // 9. запуск в режиме проверки: команды записаны, процесс не создан
        let j0 = Runner.shared.journal.count
        let code = await Runner.shared.wine(b, ["C:\\Games\\X\\run.exe", "-windowed"], gfx: .dxmt, wait: true)
        check("runner_records_not_runs", code == 0 && Runner.shared.journal.count == j0 + 1 && Runner.shared.journal.last?.contains("run.exe -windowed") == true)
        check("no_real_processes", Runner.shared.realLaunches == before, "\(Runner.shared.realLaunches)")

        // 10. раскладка: окно Wine из наших бутылок → ABC, ушли → вернуть (мнимо)
        let l0 = LayoutGuard.shared.fakeSwitches.count
        LayoutGuard.shared.tick(Paths.bottles.appendingPathComponent("Steam.app/Contents/SharedSupport/wine/bin/wine64-preloader"))
        LayoutGuard.shared.tick(URL(fileURLWithPath: "/System/Applications/TextEdit.app/Contents/MacOS/TextEdit"))
        check("layout_switch_fake", Array(LayoutGuard.shared.fakeSwitches.dropFirst(l0)) == ["abc", "restore"], "\(LayoutGuard.shared.fakeSwitches.dropFirst(l0))")
        check("layout_ignores_other_apps", !LayoutGuard.shared.isGame(URL(fileURLWithPath: "/Applications/Safari.app/Contents/MacOS/Safari")))

        // 11. имя игры по папке .exe
        check("guess_name", AddGameModal.guessName(URL(fileURLWithPath: "/c/Games/Witcher/bin/x64/witcher3.exe")) == "witcher3"
              && AddGameModal.guessName(URL(fileURLWithPath: "/c/Games/Old Mill/OldMill.exe")) == "Old Mill")

        // 12. значок из PE: пустой/битый файл не роняет программу
        let fakeExe = tmp.appendingPathComponent("broken.exe"); try? Data(count: 200).write(to: fakeExe)
        check("pe_icon_broken_safe", PEIcon.extract(fakeExe) == nil)

        // 13. адреса компонентов — только публичные GitHub, с SHA-256
        let specs = Kit.shared.components.specs
        let base = ProcessInfo.processInfo.environment["DEMO_COMPONENT_BASE"]
        check("components_public_sources", specs.count == 2 && specs.allSatisfy { ($0.url.host == "github.com" || base != nil) && $0.sha256.count == 64 },
              specs.map { $0.url.absoluteString }.joined(separator: " "))

        r["ALL"] = all ? "ok" : "FAIL"
        return r
    }
}

enum KitRun {
    static func tar(_ args: [String]) -> (Int32, String) { run("/usr/bin/tar", args) }
}
