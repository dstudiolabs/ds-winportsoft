// Английская раскладка в играх: Wine берёт игровые клавиши из текущей раскладки Mac (на UA/RU-раскладке WASD не работают).
// Пока впереди окно Wine из наших бутылок — включаем ABC, ушли — возвращаем прежнюю. Работает, пока открыта программа
// (в DGames это был отдельный LaunchAgent). В режиме проверки раскладку НЕ трогаем — только считаем, что сделали бы.
import AppKit
import Carbon

@MainActor
final class LayoutGuard {
    static let shared = LayoutGuard()
    private var saved: String?
    private var observer: NSObjectProtocol?
    /// в режиме проверки: сколько раз «переключили бы»
    private(set) var fakeSwitches: [String] = []
    let abcID = "com.apple.keylayout.ABC"

    func start() {
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { LayoutGuard.shared.tick(app?.executableURL) }
        }
    }

    /// путь программы на переднем плане → решить, какая нужна раскладка
    func tick(_ exe: URL?) {
        guard Store.shared?.lib.englishLayout ?? true else { restore(); return }
        if isGame(exe) { toABC() } else { restore() }
    }

    func isGame(_ exe: URL?) -> Bool {
        guard let p = exe?.resolvingSymlinksInPath().path.lowercased() else { return false }
        var roots = [Paths.bottles.resolvingSymlinksInPath().path.lowercased()]
        roots += (Store.shared?.lib.external ?? []).map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path.lowercased() }
        return roots.contains { p.hasPrefix($0 + "/") }
    }

    private var fake: Bool { Runner.shared.fake }

    private func toABC() {
        if fake { if saved == nil { saved = "fake"; fakeSwitches.append("abc") }; return }
        let cur = currentID()
        guard cur != abcID, let abc = source(abcID) else { return }
        if saved == nil { saved = cur }
        TISSelectInputSource(abc)
    }

    func restore() {
        guard let s = saved else { return }
        saved = nil
        if fake { fakeSwitches.append("restore"); return }
        if currentID() == abcID, let src = source(s) { TISSelectInputSource(src) }
    }

    private func currentID() -> String {
        let s = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        guard let p = TISGetInputSourceProperty(s, kTISPropertyInputSourceID) else { return "" }
        return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
    }

    private func source(_ id: String) -> TISInputSource? {
        let l = TISCreateInputSourceList([kTISPropertyInputSourceID: id] as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource]
        return l?.first
    }
}
