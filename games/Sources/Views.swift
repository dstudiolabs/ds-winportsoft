// Главное окно DS WinPortSoft: боковая панель (бутылки), библиотека с обложками, панель игры, подготовка движка,
// окна поверх (установка, добавление, новая бутылка, удаление, обложка, лицензия D3DMetal). Тема — DStudioKit (светлая/тёмная).
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Картинка из файла с кешем
final class ImageCache {
    nonisolated(unsafe) static let shared = ImageCache()
    private var c: [URL: NSImage] = [:]
    func image(_ u: URL?) -> NSImage? {
        guard let u else { return nil }
        if let i = c[u] { return i }
        let i = NSImage(contentsOf: u); c[u] = i; return i
    }
    func forget(under dir: URL) { c = c.filter { !$0.key.path.hasPrefix(dir.path) } }
}

struct RootView: View {
    @EnvironmentObject var kit: Kit
    @ObservedObject var s: Store
    @ObservedObject var engine = Engine.shared
    @ObservedObject var comps = Kit.shared.components
    @State private var dropping = false

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(s: s).frame(width: 232)
            Rectangle().fill(DS.line).frame(width: 1)
            ZStack {
                if !engine.ready && !s.demo { SetupView(s: s) } else { LibraryView(s: s) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let g = s.selected {
                Rectangle().fill(DS.line).frame(width: 1)
                GameInspector(s: s, game: g).frame(width: 360).transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: s.selection)
        .background(DS.bg)
        .onDrop(of: [.fileURL], isTargeted: $dropping) { items in
            guard engine.ready || s.demo, let p = items.first else { return false }
            _ = p.loadObject(ofClass: URL.self) { u, _ in
                guard let u, ["exe", "msi"].contains(u.pathExtension.lowercased()) else { return }
                DispatchQueue.main.async { s.modal = .install(s.defaultBottle?.id, u) }
            }
            return true
        }
        .overlay { if dropping { DropHint() } }
        .overlay(alignment: .bottom) { ToastView(s: s) }
        .overlay { if s.busyBottle != nil { BusyOverlay(text: s.busyText) } }
        .overlay { if let m = s.modal { ModalHost(s: s, modal: m) } }
        .onChange(of: comps.states) { _, _ in engine.refresh() }
        .onAppear { engine.refresh() }
    }
}

// MARK: - Боковая панель

struct Sidebar: View {
    @EnvironmentObject var kit: Kit
    @ObservedObject var s: Store
    @ObservedObject var engine = Engine.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                DLogo(size: 26, animated: false)
                VStack(alignment: .leading, spacing: 1) {
                    Text(kit.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    Text(L("side.sub")).font(DS.caption).foregroundStyle(DS.faint).lineLimit(1)
                }
            }
            .padding(.horizontal, 16).padding(.top, 34).padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    header(L("side.library"))
                    row(id: nil, title: L("side.all"), symbol: "square.grid.2x2.fill", sub: nil, count: s.games.count)
                    header(L("side.bottles")).padding(.top, 12)
                    if s.bottles.isEmpty {
                        Text(engine.ready || s.demo ? L("side.nobottles") : L("side.nobottles.engine"))
                            .font(DS.small).foregroundStyle(DS.faint).padding(.horizontal, 10).fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(s.bottles) { b in
                        row(id: b.id, title: b.name, symbol: b.hasSteam ? "shippingbox.fill" : "shippingbox", sub: subtitle(b),
                            count: s.games.filter { $0.bottle == b }.count, subColor: s.steamUp[b.id] == true ? DS.green : DS.faint)
                            .contextMenu { bottleMenu(b) }
                    }
                }
                .padding(.horizontal, 8)
            }
            Spacer(minLength: 0)
            VStack(spacing: 2) {
                Divider().opacity(0.5).padding(.bottom, 6)
                if engine.ready || s.demo {
                    sideButton(L("side.newbottle"), "plus.circle") { s.modal = .newBottle }
                    sideButton(L("side.connect"), "link.badge.plus") { s.modal = .connect }
                }
                sideButton(L("side.settings"), "gearshape") { kit.showSettings() }
            }
            .padding(.horizontal, 8).padding(.bottom, 12)
        }
        .background(DS.sidebar)
    }

    @ViewBuilder func bottleMenu(_ b: Bottle) -> some View {
        if b.hasSteam { Button(L("act.opensteam")) { s.openSteam(b) } } else { Button(L("act.installsteam")) { s.installSteam(b) } }
        Button(L("act.install")) { s.modal = .install(b.id, nil) }
        Button(L("act.addexe")) { s.modal = .add(b.id) }
        Divider()
        Button(L("act.revealc")) { s.reveal(b.driveC) }
        Button(L("act.stopall")) { s.stopAll(b) }
        Divider()
        Button(L(b.external ? "act.disconnect" : "act.deletebottle"), role: .destructive) { s.modal = .deleteBottle(b.id) }
    }

    func subtitle(_ b: Bottle) -> String {
        if s.busyBottle == b.id { return L("side.busy") }
        if b.hasSteam { return s.steamUp[b.id] == true ? L("side.steam.on") : L("side.steam.off") }
        return b.external ? L("side.connected") : L("side.own")
    }

    func header(_ t: String) -> some View {
        Text(t.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundStyle(DS.faint).padding(.horizontal, 10).padding(.vertical, 4)
    }

    func row(id: String?, title: String, symbol: String, sub: String?, count: Int, subColor: Color = DS.faint) -> some View {
        let on = s.filter == id
        return Button { s.filter = id; s.selection = nil } label: {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(on ? DS.onAccent : DS.accentInk).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1).foregroundStyle(on ? DS.onAccent : DS.text)
                    if let sub { Text(sub).font(.system(size: 11)).foregroundStyle(on ? DS.onAccent.opacity(0.7) : subColor).lineLimit(1) }
                }
                Spacer(minLength: 4)
                Text("\(count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(on ? DS.onAccent.opacity(0.75) : DS.faint)
            }
            .padding(.horizontal, 10).padding(.vertical, sub == nil ? 7 : 5)
            .background(RoundedRectangle(cornerRadius: DS.rSmall).fill(on ? DS.lime : Color.clear))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    func sideButton(_ t: String, _ sym: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            HStack(spacing: 9) { Image(systemName: sym).frame(width: 18); Text(t).lineLimit(1); Spacer() }
                .font(.system(size: 13, weight: .medium)).foregroundStyle(DS.dim)
                .padding(.horizontal, 10).frame(height: 30).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

// MARK: - Подготовка (движок ещё не скачан)

struct SetupView: View {
    @ObservedObject var s: Store
    @ObservedObject var engine = Engine.shared
    @ObservedObject var comps = Kit.shared.components

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.s5) {
                HStack(alignment: .center, spacing: 18) {
                    if let img = NSImage(named: "AppIconArt") ?? Bundle.main.image(forResource: "AppIconArt") {
                        Image(nsImage: img).resizable().interpolation(.high).frame(width: 84, height: 84)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("setup.title")).font(DS.title(26))
                        Text(L("setup.sub")).font(DS.body).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
                VStack(spacing: 12) {
                    if isAppleSilicon { rosettaStep }
                    compStep(n: isAppleSilicon ? 2 : 1, id: EngineIDs.engine, title: L("setup.engine"), detail: L("setup.engine.detail"), symbol: "wineglass")
                    compStep(n: isAppleSilicon ? 3 : 2, id: EngineIDs.wrapper, title: L("setup.wrapper"), detail: L("setup.wrapper.detail"), symbol: "shippingbox.and.arrow.backward")
                }
                if !engine.done(.engine) || !engine.done(.wrapper) {
                    HStack(spacing: 10) {
                        PrimaryButton(title: L("setup.all"), symbol: "arrow.down.circle.fill") {
                            for id in [EngineIDs.engine, EngineIDs.wrapper] where comps.state(id) == .absent || isFailed(id) { comps.install(id) }
                        }
                        Text(L("setup.total", fmtBytes(totalSize))).font(DS.small).foregroundStyle(DS.faint)
                    }
                }
                Notice(text: L("setup.sources"), symbol: "checkmark.shield.fill", color: DS.green)
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(36)
            .frame(maxWidth: .infinity)
        }
    }

    var totalSize: Int64 { comps.specs.reduce(0) { $0 + $1.size } }
    func isFailed(_ id: String) -> Bool { if case .failed = comps.state(id) { return true }; return false }

    var rosettaStep: some View {
        StepCard(n: 1, title: L("setup.rosetta"), detail: L("setup.rosetta.detail"), symbol: "cpu", done: engine.rosettaOK) {
            if engine.rosettaOK { StatusPill(text: L("st.ready"), symbol: "checkmark", kind: .ok) }
            else { SecondaryButton(title: engine.rosettaBusy ? L("setup.rosetta.busy") : L("setup.rosetta.install"), symbol: "arrow.down.circle") { engine.installRosetta() } }
        }
    }

    func compStep(n: Int, id: String, title: String, detail: String, symbol: String) -> some View {
        let st = comps.state(id)
        let un = engine.unpack[id] ?? .none
        let done = id == EngineIDs.engine ? engine.done(.engine) : engine.done(.wrapper)
        return StepCard(n: n, title: title, detail: detail, symbol: symbol, done: done) {
            VStack(alignment: .trailing, spacing: 6) {
                if done { StatusPill(text: L("st.ready"), symbol: "checkmark", kind: .ok) }
                else if un == .running { StatusPill(text: L("st.unpacking"), symbol: "shippingbox", kind: .info) }
                else if case .failed = un { SecondaryButton(title: L("comp.retry"), symbol: "arrow.clockwise") { engine.retryUnpack(id) } }
                else {
                    switch st {
                    case .absent: SecondaryButton(title: L("setup.download", fmtBytes(comps.spec(id)?.size ?? 0)), symbol: "arrow.down.circle") { comps.install(id) }
                    case .downloading(let p, _):
                        HStack(spacing: 8) {
                            KitProgress(value: p).frame(width: 120)
                            Text("\(Int(p * 100))%").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(DS.dim)
                            Button { comps.cancel(id) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(DS.faint) }.buttonStyle(.plain).help(L("comp.cancel"))
                        }
                    case .verifying: StatusPill(text: L("st.verifying"), symbol: "checkmark.shield", kind: .info)
                    case .installed: StatusPill(text: L("st.unpacking"), symbol: "shippingbox", kind: .info)
                    case .failed: SecondaryButton(title: L("comp.retry"), symbol: "arrow.clockwise") { comps.install(id) }
                    }
                }
            }
        } extra: {
            if case .failed(let m) = st { Notice(text: m, symbol: "exclamationmark.triangle.fill", color: DS.orange) }
            if case .failed(let m) = un { Notice(text: L("setup.unpack.failed", m), symbol: "exclamationmark.triangle.fill", color: DS.orange) }
        }
    }
}

struct StepCard<Trailing: View, Extra: View>: View {
    var n: Int, title: String, detail: String, symbol: String, done: Bool
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var extra: Extra
    init(n: Int, title: String, detail: String, symbol: String, done: Bool, @ViewBuilder trailing: () -> Trailing, @ViewBuilder extra: () -> Extra = { EmptyView() }) {
        self.n = n; self.title = title; self.detail = detail; self.symbol = symbol; self.done = done; self.trailing = trailing(); self.extra = extra()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    Circle().fill(done ? DS.green.opacity(0.15) : DS.lime).frame(width: 30, height: 30)
                    if done { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(DS.green) }
                    else { Text("\(n)").font(.system(size: 13, weight: .bold)).foregroundStyle(DS.onAccent) }
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) { Image(systemName: symbol).foregroundStyle(DS.accentInk); Text(title).font(DS.h2) }
                    Text(detail).font(DS.small).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 10)
                trailing
            }
            extra
        }
        .card(padding: 16)
    }
}

// MARK: - Библиотека

struct LibraryView: View {
    @ObservedObject var s: Store

    var title: String { s.bottles.first { $0.id == s.filter }?.name ?? L("side.all") }
    var currentBottle: Bottle? { s.bottles.first { $0.id == s.filter } }

    var titleView: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(DS.title(26)).lineLimit(1)
            Text(L("lib.count", "\(s.visible.count)")).font(.system(size: 13)).foregroundStyle(DS.faint).fixedSize()
        }
    }

    @ViewBuilder var actions: some View {
        PrimaryButton(title: L("act.install.short"), symbol: "square.and.arrow.down") { s.modal = .install(s.defaultBottle?.id, nil) }
            .help(L("act.install.help")).disabled(s.bottles.isEmpty)
        SecondaryButton(title: L("act.addexe.short"), symbol: "plus.square.on.square") { s.modal = .add(s.defaultBottle?.id) }
            .help(L("act.addexe.help")).disabled(s.bottles.isEmpty)
        if let b = currentBottle ?? (s.filter == nil ? s.bottles.first(where: { $0.hasSteam }) : nil) {
            if b.hasSteam {
                SecondaryButton(title: s.steamUp[b.id] == true ? L("act.showsteam") : L("act.opensteam"),
                                symbol: s.steamUp[b.id] == true ? "checkmark.circle.fill" : "arrow.up.right.square",
                                tint: s.steamUp[b.id] == true ? DS.green : DS.text) { s.openSteam(b) }
            } else if currentBottle != nil {
                SecondaryButton(title: L("act.installsteam"), symbol: "arrow.down.app") { s.installSteam(b) }
            }
        }
        if let b = currentBottle {
            Menu {
                Button { s.reveal(b.driveC) } label: { Label(L("act.revealc"), systemImage: "folder") }
                Button { s.stopAll(b) } label: { Label(L("act.stopall"), systemImage: "stop.circle") }
                Divider()
                Button(role: .destructive) { s.modal = .deleteBottle(b.id) } label: { Label(L(b.external ? "act.disconnect" : "act.deletebottle"), systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .bold)).foregroundStyle(DS.text)
                    .frame(width: 34, height: 34).background(RoundedRectangle(cornerRadius: DS.rSmall).fill(DS.text.opacity(0.07)))
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help(L("act.more.help"))
        }
    }

    var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(DS.faint)
            TextField(L("lib.search"), text: $s.search).textFieldStyle(.plain).font(DS.body)
            if !s.search.isEmpty { Button { s.search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(DS.faint) }.buttonStyle(.plain) }
        }
        .padding(.horizontal, 10).frame(height: 32).frame(maxWidth: 260)
        .background(RoundedRectangle(cornerRadius: DS.rSmall).fill(DS.card))
        .overlay(RoundedRectangle(cornerRadius: DS.rSmall).strokeBorder(DS.line))
    }

    var body: some View {
        let list = s.visible
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 8) { titleView; Spacer(minLength: 12); actions }
                    VStack(alignment: .leading, spacing: 12) { titleView; HStack(spacing: 8) { actions } }
                }
                if !s.games.isEmpty { searchField }
                if list.isEmpty {
                    EmptyLibrary(s: s, searching: !s.search.isEmpty)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 210), spacing: 18)], alignment: .leading, spacing: 22) {
                        ForEach(list) { g in GameCard(s: s, game: g) }
                    }
                }
            }
            .padding(.horizontal, 28).padding(.top, 30).padding(.bottom, 28)
        }
        .background(DS.bg)
    }
}

struct GameCard: View {
    @ObservedObject var s: Store
    let game: Game
    @State private var hover = false

    var body: some View {
        let sel = s.selection == game.id
        let st = s.run[game.id] ?? .idle
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                Group {
                    if let img = ImageCache.shared.image(game.cover) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
                    else { GeneratedCover(name: game.name, icon: ImageCache.shared.image(game.icon)) }
                }
                .frame(minWidth: 0, maxWidth: .infinity).aspectRatio(2/3, contentMode: .fit).clipped()
                VStack(alignment: .leading, spacing: 6) {
                    if st == .running { CoverPill(text: L("st.playing"), symbol: "play.fill", color: DSN.green) }
                    else if case .starting = st { CoverPill(text: L("st.starting"), symbol: "hourglass", color: DSN.lime) }
                    if game.needsUpdate { CoverPill(text: L("st.needsupdate"), symbol: "arrow.down.circle.fill", color: DSN.orange) }
                }.padding(8)
                if hover && st == .idle {
                    Color.black.opacity(0.35)
                    Button { s.selection = game.id; s.play(game) } label: {
                        Image(systemName: "play.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(DS.onAccent)
                            .frame(width: 56, height: 56).background(Circle().fill(DS.lime)).shadow(radius: 10)
                    }
                    .buttonStyle(.plain).frame(maxWidth: .infinity, maxHeight: .infinity).help(L("act.play"))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.r))
            .overlay(RoundedRectangle(cornerRadius: DS.r).strokeBorder(sel ? DS.accentInk : DS.line, lineWidth: sel ? 3 : 1))
            .shadow(color: .black.opacity(hover ? 0.35 : 0.15), radius: hover ? 14 : 5, y: hover ? 7 : 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(game.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(s.filter == nil ? game.bottle.name : (game.sizeBytes > 0 ? fmtBytes(game.sizeBytes) : L("lib.ownprogram")))
                    .font(.system(size: 11)).foregroundStyle(DS.faint).lineLimit(1)
            }.padding(.horizontal, 2)
        }
        .scaleEffect(hover ? 1.025 : 1)
        .animation(.easeOut(duration: 0.18), value: hover)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(count: 2) { s.selection = game.id; s.play(game) }
        .onTapGesture { s.selection = game.id }
        .contextMenu {
            Button { s.selection = game.id; s.play(game) } label: { Label(L("act.play"), systemImage: "play.fill") }
            Button { s.modal = .cover(game.id) } label: { Label(L("act.cover"), systemImage: "photo.on.rectangle.angled") }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { items in s.dropCover(items, on: game) }
        .help(L("lib.card.help"))
    }
}

/// Значок поверх обложки: всегда на тёмной подложке (обложки бывают любые)
struct CoverPill: View {
    var text: String, symbol: String, color: NSColor
    var body: some View {
        let c = Color(nsColor: color.resolvedForDark)
        HStack(spacing: 4) { Image(systemName: symbol).font(.system(size: 10, weight: .bold)); Text(text).font(.system(size: 11, weight: .semibold)) }
            .foregroundStyle(c).padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(Color.black.opacity(0.62))).overlay(Capsule().strokeBorder(c.opacity(0.5), lineWidth: 1)).fixedSize()
    }
}

extension NSColor {
    /// вариант динамического цвета для тёмной темы (для значков на картинках)
    var resolvedForDark: NSColor {
        var out = self
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance { out = self.usingColorSpace(.sRGB) ?? self }
        return out
    }
}

struct EmptyLibrary: View {
    @ObservedObject var s: Store
    var searching: Bool
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: searching ? "magnifyingglass" : (s.bottles.isEmpty ? "shippingbox" : "gamecontroller")).font(.system(size: 44, weight: .light)).foregroundStyle(DS.accentInk)
            Text(searching ? L("empty.search.title") : s.bottles.isEmpty ? L("empty.nobottle.title") : L("empty.title")).font(.system(size: 20, weight: .bold))
            Text(searching ? L("empty.search.text") : s.bottles.isEmpty ? L("empty.nobottle.text") : (s.defaultBottle?.hasSteam ?? false) ? L("empty.text.steam") : L("empty.text"))
                .font(DS.body).foregroundStyle(DS.dim).multilineTextAlignment(.center).frame(maxWidth: 420)
            if !searching {
                HStack(spacing: 10) {
                    if s.bottles.isEmpty {
                        PrimaryButton(title: L("side.newbottle"), symbol: "plus") { s.modal = .newBottle }
                        SecondaryButton(title: L("side.connect"), symbol: "link.badge.plus") { s.modal = .connect }
                    } else {
                        if let b = s.defaultBottle {
                            if b.hasSteam { SecondaryButton(title: L("act.opensteam"), symbol: "arrow.up.right.square") { s.openSteam(b) } }
                            else { SecondaryButton(title: L("act.installsteam"), symbol: "arrow.down.app") { s.installSteam(b) } }
                        }
                        PrimaryButton(title: L("act.install.short"), symbol: "square.and.arrow.down") { s.modal = .install(nil, nil) }
                    }
                }.padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 70)
    }
}

// MARK: - Панель игры

struct GameInspector: View {
    @ObservedObject var s: Store
    let game: Game
    @State private var advanced = false
    @State private var confirmRemove = false

    var body: some View {
        let st = s.run[game.id] ?? .idle
        let cfg = s.settings(game)
        let gfx = s.graphics(game)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero
                VStack(alignment: .leading, spacing: 18) {
                    playButton(st)
                    if game.needsUpdate { Notice(text: L("insp.needsupdate"), symbol: "arrow.down.circle.fill", color: DS.orange) }
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle(title: L("insp.graphics"), symbol: "sparkles.tv", help: L("insp.graphics.help"))
                        ForEach(Graphics.allCases) { gx in
                            GraphicsOption(gx: gx, selected: gfx == gx, locked: gx == .d3dmetal && !s.d3dmetalAllowed) { s.pickGraphics(game, gx) }
                                .disabled(st != .idle)
                        }
                        if st != .idle { Text(L("insp.graphics.locked")).font(.system(size: 11)).foregroundStyle(DS.faint) }
                    }
                    HStack(spacing: 12) {
                        IconTile(symbol: "speedometer", size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("insp.fps")).font(.system(size: 13, weight: .semibold))
                            Text(L("insp.fps.detail")).font(.system(size: 11)).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        KitToggle(isOn: Binding(get: { cfg.metalHUD }, set: { v in s.update(game) { $0.metalHUD = v } }))
                    }
                    .card(padding: 12)
                    DisclosureGroup(isExpanded: $advanced) { advancedBlock(cfg) } label: {
                        Label(L("insp.advanced"), systemImage: "slider.horizontal.3").font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.dim)
                    }
                    .tint(DS.dim)
                }
                .padding(18)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(DS.panel)
        .confirmationDialog(L("insp.remove.ask", game.name), isPresented: $confirmRemove) {
            Button(L("insp.remove"), role: .destructive) { s.remove(game) }
        } message: { Text(L("insp.remove.text")) }
    }

    var hero: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let img = ImageCache.shared.image(game.hero ?? game.cover) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
                else { GeneratedCover(name: game.name, icon: ImageCache.shared.image(game.icon), showName: false) }
            }
            .frame(width: 360, height: 196).clipped()
            LinearGradient(colors: [.clear, DS.panel.opacity(0.75), DS.panel], startPoint: .top, endPoint: .bottom).frame(width: 360, height: 196)
            VStack(alignment: .leading, spacing: 6) {
                Text(game.name).font(.system(size: 21, weight: .bold)).lineLimit(2)
                HStack(spacing: 6) {
                    chip(L("insp.bottle", game.bottle.name), "shippingbox.fill")
                    if game.sizeBytes > 0 { chip(fmtBytes(game.sizeBytes), "internaldrive") }
                }
            }.padding(.horizontal, 18).padding(.bottom, 8)
        }
        .frame(width: 360, height: 196)
        .overlay(alignment: .topTrailing) {
            Button { s.selection = nil } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 26, height: 26).background(Circle().fill(.black.opacity(0.55)))
            }.buttonStyle(.plain).padding(12).help(L("insp.close"))
        }
        .overlay(alignment: .topLeading) {
            Button { s.modal = .cover(game.id) } label: {
                HStack(spacing: 5) { Image(systemName: "photo.on.rectangle.angled").font(.system(size: 11, weight: .bold)); Text(L("insp.cover")).font(.system(size: 11, weight: .semibold)) }
                    .foregroundStyle(.white).padding(.horizontal, 10).frame(height: 26).background(Capsule().fill(.black.opacity(0.55)))
            }.buttonStyle(.plain).padding(12).help(L("insp.cover.help"))
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { items in s.dropCover(items, on: game) }
    }

    func chip(_ t: String, _ sym: String) -> some View {
        HStack(spacing: 4) { Image(systemName: sym).font(.system(size: 10)); Text(t).font(.system(size: 11, weight: .medium)).lineLimit(1) }
            .foregroundStyle(DS.dim).padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(DS.text.opacity(0.08)))
    }

    @ViewBuilder func playButton(_ st: RunState) -> some View {
        switch st {
        case .idle: PrimaryButton(title: L("act.play"), symbol: "play.fill", wide: true) { s.play(game) }
        case .starting(let t):
            VStack(alignment: .leading, spacing: 6) {
                PrimaryButton(title: t, symbol: "play.fill", busy: true, wide: true) {}
                if t == L("run.login") { Notice(text: L("insp.login"), symbol: "person.crop.circle.badge.exclamationmark", color: DS.orange) }
                else { Text(L("insp.firstrun")).font(.system(size: 11)).foregroundStyle(DS.faint) }
            }
        case .running:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) { Circle().fill(DS.green).frame(width: 8, height: 8); Text(L("insp.running")).font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.green) }
                SecondaryButton(title: L("act.stop"), symbol: "stop.fill", destructive: true) { s.stop(game) }
            }
        case .stopping: PrimaryButton(title: L("insp.stopping"), symbol: "stop.fill", busy: true, wide: true) {}
        }
    }

    @ViewBuilder func advancedBlock(_ cfg: GameSettings) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                FieldLabel(title: L("insp.exe"), help: L("insp.exe.help"))
                HStack(spacing: 8) {
                    Image(systemName: "doc.fill").foregroundStyle(DS.faint)
                    Text(s.exe(game)?.lastPathComponent ?? L("insp.exe.none")).font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(s.exe(game) == nil ? DS.orange : DS.text).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    SecondaryButton(title: L("act.choose"), symbol: "folder") { pickExe() }
                }
                .card(padding: 10)
                if cfg.exe != nil { LinkText(title: L("insp.exe.reset")) { s.update(game) { $0.exe = nil } } }
            }
            VStack(alignment: .leading, spacing: 6) {
                FieldLabel(title: L("insp.args"), help: L("insp.args.help"))
                TextField(L("insp.args.placeholder"), text: Binding(get: { cfg.args }, set: { v in s.update(game) { $0.args = v } }))
                    .textFieldStyle(.plain).font(.system(size: 12, design: .monospaced)).card(padding: 10)
            }
            HStack(spacing: 8) {
                if let f = game.folder { SecondaryButton(title: L("insp.folder"), symbol: "folder") { s.reveal(f) } }
                SecondaryButton(title: L("insp.log"), symbol: "doc.text.magnifyingglass") {
                    let l = s.logFile(game)
                    if FileManager.default.fileExists(atPath: l.path) { if !Kit.shared.isTest { NSWorkspace.shared.open(l) } } else { s.say(L("toast.nolog"), "info.circle") }
                }
            }
            Divider().opacity(0.4)
            SecondaryButton(title: L("insp.remove"), symbol: "eye.slash", destructive: true) { confirmRemove = true }
        }
        .padding(.top, 12)
    }

    func pickExe() {
        if Kit.shared.isTest { return }
        let p = NSOpenPanel()
        p.allowedContentTypes = [UTType(filenameExtension: "exe") ?? .data]
        p.directoryURL = game.folder ?? game.bottle.driveC
        p.message = L("insp.exe.pick")
        p.prompt = L("act.choose.short")
        if p.runModal() == .OK, let u = p.url { s.update(game) { $0.exe = u.path }; s.say(L("toast.exe", u.lastPathComponent)) }
    }
}

struct SectionTitle: View {
    var title: String, symbol: String, help: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(DS.accentInk)
            Text(title).font(.system(size: 14, weight: .semibold))
            HelpDot(text: help)
            Spacer()
        }
    }
}

struct FieldLabel: View {
    var title: String, help: String
    var body: some View {
        HStack(spacing: 6) { Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.dim); HelpDot(text: help) }
    }
}

struct HelpDot: View {
    var text: String
    @State private var show = false
    var body: some View {
        Button { show.toggle() } label: { Image(systemName: "questionmark.circle").font(.system(size: 12)).foregroundStyle(DS.faint) }
            .buttonStyle(.plain)
            .popover(isPresented: $show, arrowEdge: .top) {
                Text(text).font(.system(size: 12)).padding(12).frame(width: 260).fixedSize(horizontal: false, vertical: true)
            }
            .help(text)
    }
}

struct GraphicsOption: View {
    let gx: Graphics
    let selected: Bool
    var locked = false
    let pick: () -> Void
    @State private var hover = false
    var title: some View { Text(gx.title).font(.system(size: 13, weight: .semibold)).fixedSize() }
    @ViewBuilder var badge: some View {
        if gx == .d3dmetal {
            if !isAppleSilicon { StatusPill(text: L("gfx.applesilicon"), symbol: "cpu", kind: .neutral) }
            else if locked { StatusPill(text: L("gfx.license.need"), symbol: "lock.fill", kind: .warn) }
            else { StatusPill(text: L("gfx.recommended"), symbol: "star.fill", kind: .ok) }
        }
    }
    var body: some View {
        Button(action: pick) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 16)).foregroundStyle(selected ? DS.accentInk : DS.faint).padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { title; badge }
                        VStack(alignment: .leading, spacing: 4) { title; badge }
                    }
                    Text(L(gx.hintKey)).font(.system(size: 11)).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: gx.symbol).foregroundStyle(DS.faint)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 12, selected: selected)
            .brightness(hover && !selected ? 0.02 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: selected)
    }
}

// MARK: - Тост, «занято», перетаскивание

struct ToastView: View {
    @ObservedObject var s: Store
    var body: some View {
        if let t = s.toast {
            HStack(spacing: 10) {
                Image(systemName: t.symbol).foregroundStyle(t.bad ? DS.orange : DS.green)
                Text(t.text).font(.system(size: 13, weight: .medium))
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: DS.r).fill(DS.panel).shadow(color: .black.opacity(0.25), radius: 18, y: 6))
            .overlay(RoundedRectangle(cornerRadius: DS.r).strokeBorder(DS.line))
            .padding(.bottom, 24)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(t.id)
        }
    }
}

struct BusyOverlay: View {
    var text: String
    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                DLogo(size: 54, animated: true)
                Text(text).font(.system(size: 14, weight: .semibold)).multilineTextAlignment(.center)
                Text(L("busy.hint")).font(.system(size: 12)).foregroundStyle(DS.dim).multilineTextAlignment(.center)
            }
            .padding(28).frame(maxWidth: 400)
            .background(RoundedRectangle(cornerRadius: DS.rLarge).fill(DS.panel))
            .overlay(RoundedRectangle(cornerRadius: DS.rLarge).strokeBorder(DS.line))
        }
    }
}

struct DropHint: View {
    var body: some View {
        ZStack {
            DS.bg.opacity(0.88)
            VStack(spacing: 12) {
                Image(systemName: "square.and.arrow.down").font(.system(size: 44, weight: .light)).foregroundStyle(DS.accentInk)
                Text(L("drop.title")).font(.system(size: 20, weight: .bold))
                Text(L("drop.sub")).font(DS.body).foregroundStyle(DS.dim)
            }
            RoundedRectangle(cornerRadius: 20).strokeBorder(DS.accentInk, style: StrokeStyle(lineWidth: 2, dash: [10, 8])).padding(24)
        }.allowsHitTesting(false)
    }
}
