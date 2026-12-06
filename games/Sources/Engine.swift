// Движок: Wine и обёртка Sikarugir ставятся через «Компоненты» (публичные выпуски GitHub Sikarugir-App, SHA-256),
// после скачивания распаковываются рядом (Components/<id>/unpacked). Rosetta 2 — проверка и установка по кнопке.
// D3DMetal (Apple Game Porting Toolkit) лежит внутри обёртки Sikarugir; программа включает его только после того,
// как человек прочитал и принял лицензию Apple (там разрешено только некоммерческое распространение и использование).
import AppKit
import SwiftUI
import Combine

enum EngineIDs {
    static let engine = "engine"       // WS12WineSikarugir11.0_1.tar.xz → wswine.bundle
    static let wrapper = "wrapper"     // Template-1.0.29.tar.xz → Template-1.0.29.app
    static let engineFile = "WS12WineSikarugir11.0_1.tar.xz"
    static let wrapperFile = "Template-1.0.29.tar.xz"
    static let engineURL = "https://github.com/Sikarugir-App/Engines/releases/download/v1.0/"
    static let wrapperURL = "https://github.com/Sikarugir-App/Template/releases/download/v1.0/"
    static let steamSetup = "https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe"
    static let gptkPage = "https://developer.apple.com/games/game-porting-toolkit/"
    static let sikarugir = "https://github.com/Sikarugir-App"
}

@MainActor
final class Engine: ObservableObject {
    static let shared = Engine()
    enum Unpack: Equatable { case none, running, done, failed(String) }
    @Published var unpack: [String: Unpack] = [:]
    @Published var rosettaOK: Bool = Engine.rosettaInstalled()
    @Published var rosettaBusy = false
    /// для снимков и проверок: подменить «Rosetta есть/нет»
    var fakeRosetta: Bool? = nil { didSet { rosettaOK = fakeRosetta ?? Engine.rosettaInstalled() } }

    nonisolated static func rosettaInstalled() -> Bool {
        if !isAppleSilicon { return true }
        return FileManager.default.fileExists(atPath: "/Library/Apple/usr/share/rosetta/rosetta")
    }

    var comps: ComponentManager { Kit.shared.components }
    private var sub: AnyCancellable?
    /// следить за «Компонентами» без окна (SwiftUI не обновляет скрытые окна): скачали — распаковать, удалили — убрать
    func observe() {
        guard sub == nil else { return }
        sub = comps.$states.dropFirst().receive(on: RunLoop.main).sink { _ in
            MainActor.assumeIsolated { Engine.shared.refresh() }
        }
    }
    func unpackedDir(_ id: String) -> URL { Kit.shared.supportDir.appendingPathComponent("Components/\(id)/unpacked") }
    var engineBundle: URL? {
        let u = unpackedDir(EngineIDs.engine).appendingPathComponent("wswine.bundle")
        return FileManager.default.fileExists(atPath: u.appendingPathComponent("bin/wine").path) ? u : nil
    }
    var template: URL? {
        let d = unpackedDir(EngineIDs.wrapper)
        let items = (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []
        return items.first { $0.pathExtension == "app" && FileManager.default.fileExists(atPath: $0.appendingPathComponent("Contents/Info.plist").path) }
    }
    /// лицензия Apple D3DMetal из обёртки (если обёртка установлена)
    var d3dmetalLicense: URL? {
        guard let t = template else { return nil }
        let u = t.appendingPathComponent("Contents/SharedSupport/renderer/d3dmetal/License.rtf")
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    var ready: Bool { rosettaOK && engineBundle != nil && template != nil }

    /// Шаги готовности для экрана «Подготовка»
    enum Step: String, CaseIterable { case rosetta, engine, wrapper }
    func done(_ s: Step) -> Bool {
        switch s {
        case .rosetta: return rosettaOK
        case .engine: return engineBundle != nil
        case .wrapper: return template != nil
        }
    }

    /// компонент скачан — распаковать (один раз; повторные вызовы не мешают друг другу)
    func refresh() {
        for id in [EngineIDs.engine, EngineIDs.wrapper] {
            let st = comps.state(id)
            if st != .installed {
                // компонент удалили — убрать и распакованное (если распаковка идёт, уберёт себя по окончании)
                if st == .absent {
                    // остановить идущую распаковку и добрать то, что «Компоненты» не смогли удалить, пока tar писал в папку
                    Engine.cleanup(id, dir: unpackedDir(id))
                    try? FileManager.default.removeItem(at: unpackedDir(id).deletingLastPathComponent())
                }
                if unpack[id] != .running { unpack[id] = Unpack.none }
                continue
            }
            let have = id == EngineIDs.engine ? engineBundle != nil : template != nil
            if have { unpack[id] = .done; continue }
            if unpack[id] == .running { continue }
            if case .failed = unpack[id] ?? .none { continue }
            guard let archive = comps.file(for: id) else { continue }
            unpack[id] = .running
            let dest = unpackedDir(id)
            Task.detached {
                let err = Engine.extract(archive, into: dest)
                await MainActor.run {
                    if self.comps.state(id) != .installed {
                        // пока распаковывали, компонент удалили — не оставлять сирот
                        Engine.cleanup(id, dir: dest); self.unpack[id] = Unpack.none
                    } else {
                        self.unpack[id] = err == nil ? .done : .failed(err!)
                    }
                    self.objectWillChange.send()
                }
            }
        }
    }

    /// убрать распакованное и временную папку; пустую папку компонента — тоже
    /// идущие распаковки (чтобы остановить tar, если компонент удалили посреди распаковки)
    final class Tars: @unchecked Sendable {
        private var m: [String: Process] = [:]; private let q = NSLock()
        func set(_ k: String, _ p: Process?) { q.lock(); m[k] = p; q.unlock() }
        func stop(_ k: String) { q.lock(); let p = m[k]; q.unlock(); if let p, p.isRunning { p.terminate(); p.waitUntilExit() } }
    }
    nonisolated static let tars = Tars()

    nonisolated static func cleanup(_ id: String, dir: URL) {
        tars.stop(dir.path)
        let fm = FileManager.default
        let parent = dir.deletingLastPathComponent()
        try? fm.removeItem(at: dir); try? fm.removeItem(at: parent.appendingPathComponent("unpacking"))
        if let left = try? fm.contentsOfDirectory(atPath: parent.path), left.isEmpty { try? fm.removeItem(at: parent) }
    }

    func retryUnpack(_ id: String) { unpack[id] = Unpack.none; refresh() }

    /// tar.xz → папка (через временную; снимаем карантин, чтобы macOS не спрашивала про каждый файл Wine)
    nonisolated static func extract(_ archive: URL, into dest: URL) -> String? {
        let fm = FileManager.default
        let tmp = dest.deletingLastPathComponent().appendingPathComponent("unpacking")
        try? fm.removeItem(at: tmp); try? fm.removeItem(at: dest)
        do { try fm.createDirectory(at: tmp, withIntermediateDirectories: true) } catch { return error.localizedDescription }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        p.arguments = ["-xJf", archive.path, "-C", tmp.path]
        let pipe = Pipe(); p.standardError = pipe; p.standardOutput = FileHandle.nullDevice
        do { try p.run() } catch { return error.localizedDescription }
        Engine.tars.set(dest.path, p)
        let errData = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        Engine.tars.set(dest.path, nil)
        let code = p.terminationStatus
        let out = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard code == 0, p.terminationReason == .exit else { try? fm.removeItem(at: tmp); return out.isEmpty ? "tar \(code)" : out }
        run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", tmp.path])
        do { try fm.moveItem(at: tmp, to: dest) } catch { return error.localizedDescription }
        return nil
    }

    // MARK: Rosetta

    func installRosetta() {
        guard !rosettaOK, !rosettaBusy else { return }
        if Runner.shared.fake || Kit.shared.isTest { return }
        rosettaBusy = true
        Task.detached {
            // окно пароля администратора показывает сама macOS
            let (code, _) = run("/usr/bin/osascript", ["-e", "do shell script \"/usr/sbin/softwareupdate --install-rosetta --agree-to-license\" with administrator privileges"])
            await MainActor.run {
                self.rosettaBusy = false
                self.rosettaOK = Engine.rosettaInstalled()
                if code != 0 && !self.rosettaOK { Store.shared?.say(L("rosetta.failed"), "exclamationmark.triangle.fill", bad: true) }
            }
        }
    }

    func stateDump() -> [String: Any] {
        var u: [String: String] = [:]
        for (k, v) in unpack {
            switch v { case .none: u[k] = "none"; case .running: u[k] = "running"; case .done: u[k] = "done"; case .failed(let m): u[k] = "failed: " + m }
        }
        return ["rosetta": rosettaOK, "engineReady": engineBundle != nil, "templateReady": template != nil, "ready": ready, "unpack": u,
                "license": d3dmetalLicense != nil]
    }
}
