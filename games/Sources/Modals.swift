// Окна поверх библиотеки: шаги пронумерованы, выбор карточками, итог внизу перед главной кнопкой,
// неактивная главная кнопка видна, но не нажимается (с причиной в итоге).
import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ModalHost: View {
    @ObservedObject var s: Store
    let modal: Modal
    var body: some View {
        ZStack {
            Color.black.opacity(0.38).ignoresSafeArea().onTapGesture { }
            Group {
                switch modal {
                case .install(let b, let f): InstallModal(s: s, bottle: s.bottle(b) ?? s.defaultBottle, file: f)
                case .add(let b): AddGameModal(s: s, bottle: s.bottle(b) ?? s.defaultBottle)
                case .newBottle: NewBottleModal(s: s)
                case .deleteBottle(let id): if let b = s.bottle(id) { DeleteBottleModal(s: s, bottle: b) }
                case .cover(let id): if let g = s.games.first(where: { $0.id == id }) { CoverModal(s: s, game: g) }
                case .license: LicenseModal(s: s)
                case .connect: ConnectModal(s: s)
                }
            }
            .background(RoundedRectangle(cornerRadius: DS.rLarge).fill(DS.panel).shadow(color: .black.opacity(0.3), radius: 30, y: 10))
            .overlay(RoundedRectangle(cornerRadius: DS.rLarge).strokeBorder(DS.line))
            .clipShape(RoundedRectangle(cornerRadius: DS.rLarge))
        }
        .transition(.opacity)
        .onExitCommand { s.modal = nil }
    }
}

/// Каркас окна: заголовок, тело, нижняя панель с итогом и кнопками
struct ModalFrame<Content: View>: View {
    @ObservedObject var s: Store
    var title: String, symbol: String
    var summary: String?
    var primary: String, primaryEnabled: Bool, primarySymbol: String
    var width: CGFloat = 560, height: CGFloat = 540
    var danger = false
    var action: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(danger ? DS.red : DS.accentInk)
                Text(title).font(.system(size: 18, weight: .bold)).lineLimit(2)
                Spacer()
                Button { s.modal = nil } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(DS.faint).frame(width: 26, height: 26) }
                    .buttonStyle(.plain).help(L("common.cancel"))
            }.padding(.horizontal, 20).padding(.vertical, 16)
            Divider().opacity(0.5)
            ScrollView { VStack(alignment: .leading, spacing: 20) { content }.padding(20).frame(maxWidth: .infinity, alignment: .leading) }
            Divider().opacity(0.5)
            HStack(spacing: 12) {
                if let summary { Text(summary).font(DS.small).foregroundStyle(DS.dim).lineLimit(4).fixedSize(horizontal: false, vertical: true) }
                Spacer()
                SecondaryButton(title: L("common.cancel")) { s.modal = nil }.keyboardShortcut(.cancelAction)
                if danger {
                    Button(action: action) {
                        HStack(spacing: 6) { Image(systemName: primarySymbol).font(.system(size: 12, weight: .bold)); Text(primary).font(.system(size: 13, weight: .bold)) }
                            .foregroundStyle(primaryEnabled ? .white : DS.faint).padding(.horizontal, 16).frame(minHeight: 34)
                            .background(RoundedRectangle(cornerRadius: DS.rSmall).fill(primaryEnabled ? DS.red : DS.text.opacity(0.06)))
                    }.buttonStyle(.plain).disabled(!primaryEnabled)
                } else {
                    PrimaryButton(title: primary, symbol: primarySymbol, action: action).disabled(!primaryEnabled).opacity(primaryEnabled ? 1 : 0.45)
                }
            }.padding(16)
        }
        .frame(width: width, height: height)
    }
}

/// Пронумерованный шаг формы
struct StepHeader: View {
    var n: Int, title: String, symbol: String
    var body: some View {
        HStack(spacing: 10) {
            Text("\(n)").font(.system(size: 12, weight: .bold)).foregroundStyle(DS.onAccent)
                .frame(width: 22, height: 22).background(Circle().fill(DS.lime))
            Image(systemName: symbol).foregroundStyle(DS.dim)
            Text(title).font(.system(size: 14, weight: .semibold))
            Spacer()
        }
    }
}

/// Выбор бутылки карточками (их обычно немного)
struct BottlePicker: View {
    @ObservedObject var s: Store
    @Binding var bottle: Bottle?
    var body: some View {
        if s.bottles.isEmpty {
            Notice(text: L("pick.nobottles"), symbol: "exclamationmark.triangle.fill", color: DS.orange)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                ForEach(s.bottles) { b in
                    Button { bottle = b } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "shippingbox.fill").foregroundStyle(bottle == b ? DS.accentInk : DS.faint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                Text(b.hasSteam ? L("pick.hassteam") : L("side.own")).font(.system(size: 11)).foregroundStyle(DS.dim).lineLimit(1)
                            }
                            Spacer()
                            if bottle == b { Image(systemName: "checkmark.circle.fill").foregroundStyle(DS.accentInk) }
                        }
                        .frame(minHeight: 40).card(padding: 12, selected: bottle == b).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

struct FileRow: View {
    var file: URL?, placeholder: String, button: String
    var pick: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: file == nil ? "doc.badge.plus" : "doc.fill").foregroundStyle(file == nil ? DS.faint : DS.accentInk)
            VStack(alignment: .leading, spacing: 2) {
                Text(file?.lastPathComponent ?? placeholder).font(.system(size: 13, weight: .medium)).foregroundStyle(file == nil ? DS.dim : DS.text).lineLimit(1)
                if let f = file { Text(f.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(.system(size: 11)).foregroundStyle(DS.faint).lineLimit(1).truncationMode(.middle) }
            }
            Spacer()
            SecondaryButton(title: button, symbol: "folder", action: pick)
        }
        .card(padding: 12, selected: file != nil)
    }
}

@MainActor
func openPanel(types: [String], dir: URL?, message: String, folders: Bool = false) -> URL? {
    if Kit.shared.isTest { return nil }
    let p = NSOpenPanel()
    if folders { p.canChooseDirectories = true; p.treatsFilePackagesAsDirectories = false; p.allowedContentTypes = [.application] }
    else { p.allowedContentTypes = types.compactMap { UTType(filenameExtension: $0) } }
    p.directoryURL = dir; p.message = message; p.prompt = L("act.choose.short")
    return p.runModal() == .OK ? p.url : nil
}

// MARK: - Установить из файла

struct InstallModal: View {
    @ObservedObject var s: Store
    @State var bottle: Bottle?
    @State var file: URL?

    var body: some View {
        ModalFrame(s: s, title: L("install.title"), symbol: "square.and.arrow.down",
                   summary: bottle == nil ? L("sum.pickbottle") : (file.map { L("install.sum", $0.lastPathComponent, bottle!.name) } ?? L("install.sum.nofile")),
                   primary: L("install.go"), primaryEnabled: bottle != nil && file != nil, primarySymbol: "arrow.down.circle") {
            guard let b = bottle, let f = file else { return }
            s.modal = nil
            s.install(f, in: b) { ok in
                s.say(ok ? L("toast.install.ok") : L("toast.install.fail"), ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill", bad: !ok)
                if ok { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { s.modal = .add(b.id) } }
            }
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                StepHeader(n: 1, title: L("install.step1"), symbol: "shippingbox")
                BottlePicker(s: s, bottle: $bottle)
                Text(L("install.tip")).font(.system(size: 11)).foregroundStyle(DS.faint).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 10) {
                StepHeader(n: 2, title: L("install.step2"), symbol: "doc.zipper")
                FileRow(file: file, placeholder: L("install.file.ph"), button: L("act.choose")) {
                    if let u = openPanel(types: ["exe", "msi"], dir: Paths.home.appendingPathComponent("Downloads"), message: L("install.file.pick")) { file = u }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                StepHeader(n: 3, title: L("install.step3"), symbol: "list.number")
                Text(L("install.next")).font(DS.small).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Добавить установленную игру

struct AddGameModal: View {
    @ObservedObject var s: Store
    @State var bottle: Bottle?
    @State private var exe: URL?
    @State private var name = ""

    var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var summary: String {
        guard let b = bottle else { return L("sum.pickbottle") }
        guard exe != nil else { return L("add.sum.noexe", b.name) }
        return L("add.sum", cleanName.isEmpty ? L("add.noname") : cleanName, b.name)
    }

    var body: some View {
        ModalFrame(s: s, title: L("add.title"), symbol: "plus.square.on.square", summary: summary,
                   primary: L("add.go"), primaryEnabled: bottle != nil && exe != nil && !cleanName.isEmpty, primarySymbol: "plus") {
            if let b = bottle, let e = exe { s.addGame(exe: e, to: b, name: cleanName); s.modal = nil }
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                StepHeader(n: 1, title: L("add.step1"), symbol: "shippingbox")
                BottlePicker(s: s, bottle: Binding(get: { bottle }, set: { bottle = $0; exe = nil; name = "" }))
            }
            VStack(alignment: .leading, spacing: 10) {
                StepHeader(n: 2, title: L("add.step2"), symbol: "doc")
                FileRow(file: exe, placeholder: bottle == nil ? L("add.exe.first") : L("add.exe.ph"), button: L("act.choose")) {
                    guard let b = bottle else { return }
                    if let u = openPanel(types: ["exe"], dir: b.driveC.appendingPathComponent("Program Files"), message: L("add.exe.pick")) {
                        exe = u; if name.isEmpty { name = AddGameModal.guessName(u) }
                    }
                }
                .disabled(bottle == nil).opacity(bottle == nil ? 0.5 : 1)
                if let e = exe, let b = bottle, !e.path.hasPrefix(b.driveC.path) {
                    Notice(text: L("add.outside"), symbol: "info.circle.fill", color: DS.orange)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                StepHeader(n: 3, title: L("add.step3"), symbol: "textformat")
                TextField(L("add.name.ph"), text: $name).textFieldStyle(.plain).font(.system(size: 14)).card(padding: 12)
                    .disabled(exe == nil)
            }
        }
    }

    static func guessName(_ u: URL) -> String {
        let folder = u.deletingLastPathComponent().lastPathComponent
        let generic = ["bin", "bin64", "binaries", "win64", "x64", "game", "release"]
        return generic.contains(folder.lowercased()) ? u.deletingPathExtension().lastPathComponent : folder
    }
}

// MARK: - Новая бутылка

struct NewBottleModal: View {
    @ObservedObject var s: Store
    @State private var name = ""
    var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var problem: String? { Store.nameProblem(clean, existing: s.bottles).map { L($0) } }

    var body: some View {
        ModalFrame(s: s, title: L("new.title"), symbol: "shippingbox",
                   summary: clean.isEmpty ? L("new.sum.empty") : (problem ?? L("new.sum", clean, (s.d3dmetalAllowed ? Graphics.d3dmetal : .dxmt).title)),
                   primary: L("new.go"), primaryEnabled: !clean.isEmpty && problem == nil, primarySymbol: "plus", height: 430) {
            s.createBottle(clean); s.modal = nil
        } content: {
            Text(L("new.what")).font(DS.body).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                StepHeader(n: 1, title: L("new.step1"), symbol: "textformat")
                TextField(L("new.name.ph"), text: $name).textFieldStyle(.plain).font(.system(size: 14)).card(padding: 12)
                if let p = problem { Label(p, systemImage: "exclamationmark.circle.fill").font(DS.small).foregroundStyle(DS.orange) }
                HStack(spacing: 6) {
                    ForEach([L("new.sug.steam"), L("new.sug.games"), L("new.sug.old")].filter { sg in !s.bottles.contains { $0.name.lowercased() == sg.lowercased() } }, id: \.self) { sug in
                        Button { name = sug } label: {
                            Text(sug).font(.system(size: 12, weight: .medium)).padding(.horizontal, 10).frame(height: 26)
                                .background(Capsule().fill(DS.text.opacity(0.07)))
                        }.buttonStyle(.plain)
                    }
                }
            }
            Notice(text: L("new.inside"), symbol: "info.circle.fill", color: DS.blue)
        }
    }
}

// MARK: - Подключить свою обёртку

struct ConnectModal: View {
    @ObservedObject var s: Store
    @State private var picked: URL?
    var valid: Bool { picked.map(Bottle.looksValid) ?? false }
    var body: some View {
        ModalFrame(s: s, title: L("connect.title"), symbol: "link.badge.plus",
                   summary: picked == nil ? L("connect.sum.none") : (valid ? L("connect.sum", picked!.deletingPathExtension().lastPathComponent) : L("connect.sum.bad")),
                   primary: L("connect.go"), primaryEnabled: valid, primarySymbol: "link", height: 420) {
            if let p = picked, s.connect(p) { s.modal = nil }
        } content: {
            Text(L("connect.what")).font(DS.body).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                StepHeader(n: 1, title: L("connect.step1"), symbol: "app.dashed")
                FileRow(file: picked, placeholder: L("connect.ph"), button: L("act.choose")) {
                    if let u = openPanel(types: [], dir: Paths.home.appendingPathComponent("Applications"), message: L("connect.pick"), folders: true) { picked = u }
                }
                if picked != nil && !valid { Notice(text: L("connect.bad"), symbol: "exclamationmark.triangle.fill", color: DS.orange) }
            }
            Notice(text: L("connect.safe"), symbol: "lock.shield", color: DS.green)
        }
    }
}

// MARK: - Удаление бутылки

struct DeleteBottleModal: View {
    @ObservedObject var s: Store
    let bottle: Bottle
    @State private var size: Int64 = -1
    @State private var agree = false

    var body: some View {
        let games = s.games.filter { $0.bottle == bottle }
        let risky = !bottle.external && (bottle.hasSteam || !games.isEmpty)
        ModalFrame(s: s, title: L(bottle.external ? "del.title.ext" : "del.title", bottle.name), symbol: "trash.fill",
                   summary: bottle.external ? L("del.sum.ext") : L("del.sum"),
                   primary: L(bottle.external ? "act.disconnect.short" : "common.remove"), primaryEnabled: !risky || agree, primarySymbol: "trash.fill",
                   width: 500, height: risky ? 470 : 330, danger: true) {
            s.modal = nil; s.deleteBottle(bottle)
        } content: {
            HStack(spacing: 8) {
                chip("internaldrive", size < 0 ? L("del.size.counting") : L("del.size", fmtBytes(size)))
                chip("gamecontroller.fill", games.isEmpty ? L("del.nogames") : L("del.games", "\(games.count)"))
                if bottle.hasSteam { chip("cloud.fill", L("del.steam")) }
            }
            if bottle.external {
                Notice(text: L("del.ext.text"), symbol: "info.circle.fill", color: DS.blue)
            } else if risky {
                Notice(text: L(bottle.hasSteam ? "del.risk.steam" : "del.risk"), symbol: "exclamationmark.triangle.fill", color: DS.red)
                if !games.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(games.prefix(5)) { g in Label(g.name, systemImage: "gamecontroller").font(.system(size: 12)).foregroundStyle(DS.dim) }
                        if games.count > 5 { Text(L("del.more", "\(games.count - 5)")).font(.system(size: 12)).foregroundStyle(DS.faint) }
                    }
                }
                Toggle(isOn: $agree) { Text(L("del.agree")).font(.system(size: 13, weight: .semibold)) }.toggleStyle(.checkbox)
            } else {
                Notice(text: L("del.empty"), symbol: "checkmark.circle.fill", color: DS.green)
            }
        }
        .task {
            let b = bottle
            size = s.demo ? 2_400_000_000 : await Task.detached { Store.bottleSize(b) }.value
        }
    }

    func chip(_ sym: String, _ t: String) -> some View {
        HStack(spacing: 5) { Image(systemName: sym).font(.system(size: 10)); Text(t).font(.system(size: 12, weight: .medium)) }
            .foregroundStyle(DS.dim).padding(.horizontal, 9).padding(.vertical, 5).background(Capsule().fill(DS.text.opacity(0.08)))
    }
}

// MARK: - Лицензия D3DMetal (Apple)

struct LicenseModal: View {
    @ObservedObject var s: Store
    @State private var agree = false
    @State private var text = ""

    var body: some View {
        ModalFrame(s: s, title: L("lic.title"), symbol: "apple.logo",
                   summary: agree ? L("lic.sum.ok") : L("lic.sum"),
                   primary: L("lic.go"), primaryEnabled: agree, primarySymbol: "checkmark", width: 600, height: 640) {
            s.acceptLicense(true); s.modal = nil
        } content: {
            Text(L("lic.what")).font(DS.body).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
            Notice(text: L("lic.key"), symbol: "exclamationmark.triangle.fill", color: DS.orange)
            ScrollView {
                Text(text.isEmpty ? L("lic.notloaded") : text).font(.system(size: 11)).foregroundStyle(DS.dim)
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
            .frame(height: 160).card(padding: 12)
            HStack(spacing: 14) {
                LinkText(title: L("lic.apple"), symbol: "arrow.up.right.square") { if !Kit.shared.isTest { NSWorkspace.shared.open(URL(string: EngineIDs.gptkPage)!) } }
                LinkText(title: L("lic.alt"), symbol: "cpu") { s.modal = nil; s.say(L("toast.license.alt"), "info.circle") }
            }
            Toggle(isOn: $agree) { Text(L("lic.agree")).font(.system(size: 13, weight: .semibold)) }.toggleStyle(.checkbox)
        }
        .task {
            if let u = Engine.shared.d3dmetalLicense, let a = try? NSAttributedString(url: u, options: [:], documentAttributes: nil) { text = a.string }
            else if s.demo { text = L("lic.demo") }
        }
    }
}

// MARK: - Обложка

struct CoverModal: View {
    @ObservedObject var s: Store
    let game: Game
    @State private var term = ""
    @State private var hits: [Covers.Hit] = []
    @State private var searching = false
    @State private var applying: String?

    var body: some View {
        ModalFrame(s: s, title: L("cover.title", game.name), symbol: "photo.on.rectangle.angled", summary: L("cover.sum"),
                   primary: L("common.done"), primaryEnabled: true, primarySymbol: "checkmark", width: 600, height: 600) {
            s.modal = nil
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                StepHeader(n: 1, title: L("cover.step1"), symbol: "magnifyingglass")
                HStack(spacing: 8) {
                    TextField(L("cover.search.ph"), text: $term).textFieldStyle(.plain).font(DS.body).card(padding: 10).onSubmit { find() }
                    SecondaryButton(title: L("cover.find"), symbol: "magnifyingglass") { find() }
                }
                Group {
                    if searching { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
                    else if hits.isEmpty {
                        Text(L("cover.nothing")).font(DS.small).foregroundStyle(DS.dim).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 120)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) { ForEach(hits.prefix(12)) { h in hitCard(h) } }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                StepHeader(n: 2, title: L("cover.step2"), symbol: "square.grid.2x2")
                HStack(spacing: 8) {
                    SecondaryButton(title: L("cover.own"), symbol: "photo") { pickFile() }
                    SecondaryButton(title: L("cover.icon"), symbol: "wand.and.stars") {
                        Covers.clear(game); s.coverChanged(game); s.say(L("toast.cover.icon")); s.modal = nil
                    }
                }
            }
        }
        .onAppear { term = game.name; if !Runner.shared.fake { find() } }
    }

    func hitCard(_ h: Covers.Hit) -> some View {
        Button { apply(h) } label: {
            VStack(alignment: .leading, spacing: 5) {
                ZStack {
                    AsyncImage(url: h.cover ?? Covers.cdn(h.id, "library_600x900.jpg")) { ph in
                        switch ph {
                        case .success(let i): i.resizable().aspectRatio(contentMode: .fill)
                        default: DS.card.overlay(ProgressView().controlSize(.small))
                        }
                    }
                    if applying == h.id { Color.black.opacity(0.5); ProgressView().controlSize(.small) }
                }
                .frame(height: 140).frame(maxWidth: .infinity).clipped().clipShape(RoundedRectangle(cornerRadius: DS.rSmall))
                Text(h.name).font(.system(size: 11, weight: .medium)).foregroundStyle(DS.dim).lineLimit(2).frame(height: 28, alignment: .top)
            }
        }.buttonStyle(.plain).disabled(applying != nil).help(h.name)
    }

    func find() {
        let t = term.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !Runner.shared.fake else { return }
        searching = true
        Task { hits = await Covers.search(t); searching = false }
    }

    func apply(_ h: Covers.Hit) {
        applying = h.id
        Task {
            Covers.clear(game)
            let ok = await Covers.download(appid: h.id, into: Covers.folder(game))
            applying = nil
            s.coverChanged(game)
            if ok { s.say(L("toast.cover.set")); s.modal = nil } else { s.say(L("toast.cover.novertical"), "exclamationmark.triangle.fill", bad: true) }
        }
    }

    func pickFile() {
        if Kit.shared.isTest { return }
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]
        p.message = L("cover.pick")
        p.prompt = L("act.choose.short")
        if p.runModal() == .OK, let u = p.url {
            if Covers.setCustom(u, for: game) { s.coverChanged(game); s.say(L("toast.cover.set")); s.modal = nil }
            else { s.say(L("toast.cover.bad"), "exclamationmark.triangle.fill", bad: true) }
        }
    }
}
