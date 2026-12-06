import SwiftUI
import AppKit

// Обложки (скопировано из DGames/Covers.swift): 1) своя/скачанная в <папка программы>/Covers/<ключ>  2) кэш Steam
// 3) из магазина Steam по названию (отправляется только название игры, без входа)  4) собранная из значка .exe
@MainActor
enum Covers {
    static var dir: URL { Paths.covers }

    static func key(_ g: Game) -> String {
        switch g.kind {
        case .steam(let appid): return "steam-\(appid)"
        case .custom(let id): return "custom-\(id)"
        }
    }
    static func folder(_ g: Game) -> URL { dir.appendingPathComponent(key(g)) }
    static func cover(_ g: Game) -> URL? { existing(folder(g), ["cover.png", "cover.jpg"]) }
    static func hero(_ g: Game) -> URL? { existing(folder(g), ["hero.png", "hero.jpg"]) }
    static func icon(_ g: Game) -> URL? { existing(folder(g), ["icon.png"]) }

    private static func existing(_ d: URL, _ names: [String]) -> URL? {
        names.map { d.appendingPathComponent($0) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    // MARK: Steam

    struct Hit: Identifiable, Sendable, Hashable { let id: String; let name: String; var tiny: URL? = nil; var cover: URL? = nil }

    nonisolated static func cdn(_ appid: String, _ file: String) -> URL {
        URL(string: "https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/\(appid)/\(file)")!
    }

    /// Настоящие адреса картинок (у новых игр в адресе есть хэш): вертикальная обложка и шапка
    struct Art: Sendable { var cover: URL?; var hero: URL? }
    nonisolated static func art(_ ids: [String]) async -> [String: Art] {
        guard !ids.isEmpty else { return [:] }
        let req: [String: Any] = ["ids": ids.compactMap { Int($0) }.map { ["appid": $0] },
                                  "context": ["language": "english", "country_code": "US"],
                                  "data_request": ["include_assets": true]]
        guard let js = try? JSONSerialization.data(withJSONObject: req), let q = String(data: js, encoding: .utf8) else { return [:] }
        var c = URLComponents(string: "https://api.steampowered.com/IStoreBrowseService/GetItems/v1")!
        c.queryItems = [.init(name: "input_json", value: q)]
        guard let u = c.url, let (d, _) = try? await URLSession.shared.data(from: u),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let items = (j["response"] as? [String: Any])?["store_items"] as? [[String: Any]] else { return [:] }
        var out: [String: Art] = [:]
        for i in items {
            guard let id = i["appid"] as? Int, let a = i["assets"] as? [String: Any], let fmt = a["asset_url_format"] as? String else { continue }
            func url(_ k: [String]) -> URL? {
                guard let f = k.compactMap({ a[$0] as? String }).first else { return nil }
                return URL(string: "https://shared.akamai.steamstatic.com/store_item_assets/" + fmt.replacingOccurrences(of: "${FILENAME}", with: f))
            }
            out[String(id)] = Art(cover: url(["library_capsule_2x", "library_capsule"]), hero: url(["library_hero", "hero_capsule", "header"]))
        }
        return out
    }

    /// Поиск в магазине Steam по названию (без входа, отправляется только название игры)
    nonisolated static func search(_ term: String) async -> [Hit] {
        var c = URLComponents(string: "https://store.steampowered.com/api/storesearch/")!
        c.queryItems = [.init(name: "term", value: term), .init(name: "cc", value: "us"), .init(name: "l", value: "english")]
        guard let u = c.url, let (d, _) = try? await URLSession.shared.data(from: u),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let items = j["items"] as? [[String: Any]] else { return [] }
        let extras = ["soundtrack", "artbook", " ost", "wallpaper", "season pass", "dlc", "demo"]
        let hits: [Hit] = items.compactMap { i in
            guard let id = i["id"] as? Int, let n = i["name"] as? String else { return nil }
            return Hit(id: String(id), name: n, tiny: (i["tiny_image"] as? String).flatMap(URL.init(string:)))
        }
        let arts = await art(hits.map(\.id))
        let hits2 = hits.map { h -> Hit in var x = h; x.cover = arts[h.id]?.cover; return x }
        // сама игра — вперёд, саундтреки и дополнения — в конец; без вертикальной обложки — после
        return hits2.sorted { ($0.cover != nil ? 0 : 1) < ($1.cover != nil ? 0 : 1) }.filter { h in !extras.contains { h.name.lowercased().contains($0) } } + hits2.filter { h in extras.contains { h.name.lowercased().contains($0) } }
    }

    /// Скачать вертикальную обложку и шапку игры Steam. true — если обложка есть
    @discardableResult
    nonisolated static func download(appid: String, into d: URL) async -> Bool {
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        func get(_ files: [String], _ to: String) async -> Bool {
            for f in files {
                if let (data, r) = try? await URLSession.shared.data(from: cdn(appid, f)),
                   (r as? HTTPURLResponse)?.statusCode == 200, data.count > 2000, NSImage(data: data) != nil {
                    for old in ["\(to).png", "\(to).jpg"] { try? FileManager.default.removeItem(at: d.appendingPathComponent(old)) }
                    try? data.write(to: d.appendingPathComponent("\(to).jpg")); return true
                }
            }
            return false
        }
        let a = await art([appid])[appid]
        func getURL(_ u: URL?, _ to: String) async -> Bool {
            guard let u, let (data, r) = try? await URLSession.shared.data(from: u),
                  (r as? HTTPURLResponse)?.statusCode == 200, NSImage(data: data) != nil else { return false }
            for old in ["\(to).png", "\(to).jpg"] { try? FileManager.default.removeItem(at: d.appendingPathComponent(old)) }
            try? data.write(to: d.appendingPathComponent("\(to).jpg")); return true
        }
        var ok = await getURL(a?.cover, "cover")
        if !ok { ok = await get(["library_600x900_2x.jpg", "library_600x900.jpg"], "cover") }
        if !(await getURL(a?.hero, "hero")) { _ = await get(["library_hero.jpg", "header.jpg"], "hero") }
        return ok
    }

    /// Похоже ли найденное название на наше (чтобы не поставить чужую обложку)
    nonisolated static func similar(_ a: String, _ b: String) -> Bool {
        func norm(_ s: String) -> [String] {
            s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
                .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 1 || Int($0) != nil }
        }
        let x = norm(a), y = norm(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        if x.joined() == y.joined() { return true }
        let common = Set(x).intersection(y).count
        return Double(common) / Double(max(x.count, 1)) >= 0.75 && Double(common) / Double(y.count) >= 0.5
    }

    /// Автоматически: Steam-игра — по appid; своя — поиск по названию; плюс значок из .exe
    static func auto(_ g: Game) async {
        let d = folder(g)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        if let exe = g.exe, icon(g) == nil, let img = PEIcon.extract(exe), let png = img.pngData() {
            try? png.write(to: d.appendingPathComponent("icon.png"))
        }
        guard cover(g) == nil else { return }
        switch g.kind {
        case .steam(let appid): await download(appid: appid, into: d)
        case .custom:
            let hits = await search(g.name)
            if let h = hits.prefix(5).first(where: { similar(g.name, $0.name) }) { await download(appid: h.id, into: d) }
        }
    }

    /// Своя картинка: кладём как обложку (и как шапку, если шапки нет)
    static func setCustom(_ img: URL, for g: Game) -> Bool {
        guard let i = NSImage(contentsOf: img), let png = i.pngData() else { return false }
        let d = folder(g)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        for old in ["cover.jpg", "cover.png"] { try? FileManager.default.removeItem(at: d.appendingPathComponent(old)) }
        try? png.write(to: d.appendingPathComponent("cover.png"))
        return true
    }

    static func clear(_ g: Game) {
        for f in ["cover.jpg", "cover.png", "hero.jpg", "hero.png"] { try? FileManager.default.removeItem(at: folder(g).appendingPathComponent(f)) }
    }
}

extension NSImage {
    func pngData() -> Data? {
        guard let t = tiffRepresentation, let r = NSBitmapImageRep(data: t) else { return nil }
        return r.representation(using: .png, properties: [:])
    }
    /// Средний цвет картинки — для фона собранной обложки
    var averageColor: NSColor? {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let a = CGFloat(px[3]) / 255
        guard a > 0.05 else { return nil }
        return NSColor(red: CGFloat(px[0]) / 255 / a, green: CGFloat(px[1]) / 255 / a, blue: CGFloat(px[2]) / 255 / a, alpha: 1)
    }
}

/// Значок программы из Windows .exe (ресурсы PE: RT_GROUP_ICON → самый крупный RT_ICON)
enum PEIcon {
    static func extract(_ url: URL) -> NSImage? {
        guard let d = try? Data(contentsOf: url, options: .alwaysMapped), d.count > 0x40 else { return nil }
        func u16(_ o: Int) -> Int { o + 2 <= d.count ? Int(d[o]) | Int(d[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> Int { o + 4 <= d.count ? u16(o) | u16(o + 2) << 16 : 0 }
        let pe = u32(0x3C)
        guard pe > 0, pe + 24 < d.count, d[pe] == 0x50, d[pe + 1] == 0x45 else { return nil }
        let nSec = u16(pe + 6), optSize = u16(pe + 20), opt = pe + 24
        let magic = u16(opt)
        let ddir = opt + (magic == 0x20b ? 112 : 96)
        let resRVA = u32(ddir + 2 * 8)
        guard resRVA > 0 else { return nil }
        let secs = opt + optSize
        func off(_ rva: Int) -> Int? {
            for i in 0..<nSec {
                let s = secs + i * 40
                let va = u32(s + 12), vs = max(u32(s + 8), u32(s + 16)), raw = u32(s + 20)
                if rva >= va && rva < va + vs { return rva - va + raw }
            }
            return nil
        }
        guard let root = off(resRVA) else { return nil }
        // записи каталога: (id, смещение, это подкаталог)
        func entries(_ dirOff: Int) -> [(Int, Int, Bool)] {
            let o = root + dirOff
            let n = u16(o + 12) + u16(o + 14)
            guard n < 4096 else { return [] }
            return (0..<n).map { i in
                let e = o + 16 + i * 8
                let name = u32(e), to = u32(e + 4)
                return (name & 0x8000_0000 != 0 ? -1 : name, to & 0x7FFF_FFFF, to & 0x8000_0000 != 0)
            }
        }
        // данные первого языка ресурса
        func leaf(_ sub: Int) -> Data? {
            var cur = sub
            for _ in 0..<3 {
                guard let first = entries(cur).first else { return nil }
                if !first.2 {
                    let e = root + first.1
                    guard let o = off(u32(e)) else { return nil }
                    let size = u32(e + 4)
                    guard o + size <= d.count, size > 0 else { return nil }
                    return d.subdata(in: o..<(o + size))
                }
                cur = first.1
            }
            return nil
        }
        let types = entries(0)
        guard let grpDir = types.first(where: { $0.0 == 14 }), let iconDir = types.first(where: { $0.0 == 3 }) else { return nil }
        guard let grpEntry = entries(grpDir.1).first, let grp = leaf(grpEntry.1), grp.count >= 6 else { return nil }
        let g = [UInt8](grp)
        let count = Int(g[4]) | Int(g[5]) << 8
        var best: (w: Int, bits: Int, id: Int, e: [UInt8])? = nil
        for i in 0..<count {
            let o = 6 + i * 14
            guard o + 14 <= g.count else { break }
            let w = g[o] == 0 ? 256 : Int(g[o])
            let bits = Int(g[o + 6]) | Int(g[o + 7]) << 8
            let id = Int(g[o + 12]) | Int(g[o + 13]) << 8
            if best == nil || w > best!.w || (w == best!.w && bits > best!.bits) { best = (w, bits, id, Array(g[o..<(o + 12)])) }
        }
        guard let b = best, let ic = entries(iconDir.1).first(where: { $0.0 == b.id }), let img = leaf(ic.1) else { return nil }
        if img.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return NSImage(data: img) }
        // собрать .ico из одной картинки
        var ico = Data([0, 0, 1, 0, 1, 0])
        ico.append(contentsOf: b.e[0..<8])
        var size = UInt32(img.count).littleEndian, at = UInt32(22).littleEndian
        ico.append(Data(bytes: &size, count: 4)); ico.append(Data(bytes: &at, count: 4))
        ico.append(img)
        return NSImage(data: ico)
    }
}

/// Собранная обложка, когда картинки нет: фон в цвет значка, значок, название
struct GeneratedCover: View {
    var name: String
    var icon: NSImage?
    var showName = true
    var body: some View {
        let base: Color = icon?.averageColor.map { Color(nsColor: $0) } ?? Color(hue: Double(abs(name.hashValue % 360)) / 360, saturation: 0.5, brightness: 0.5)
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: [base.opacity(0.95), base.opacity(0.45), Color(red: 0.055, green: 0.059, blue: 0.075)], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Color.white.opacity(0.18), .clear], center: .init(x: 0.5, y: 0.32), startRadius: 4, endRadius: geo.size.width * 0.7)
                VStack(spacing: geo.size.width * 0.07) {
                    Spacer(minLength: 0)
                    Group {
                        if let icon { Image(nsImage: icon).resizable().interpolation(.high).aspectRatio(contentMode: .fit) }
                        else { Image(systemName: "gamecontroller.fill").resizable().aspectRatio(contentMode: .fit).foregroundStyle(.white.opacity(0.9)) }
                    }
                    .frame(width: geo.size.width * 0.46, height: geo.size.width * 0.46)
                    .shadow(color: .black.opacity(0.45), radius: 14, y: 8)
                    if showName {
                        Text(name).font(.system(size: max(12, geo.size.width * 0.095), weight: .heavy)).foregroundStyle(.white)
                            .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6)
                            .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
                            .padding(.horizontal, geo.size.width * 0.08)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

