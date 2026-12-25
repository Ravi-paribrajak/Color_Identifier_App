import AppKit

struct Swatch: Codable, Identifiable, Equatable {
    var id = UUID()
    var color: Pigment, name: String, date = Date(), confidence: Double, number: Int
}

/// Everything you have soaked up, kept in ~/Library/Application Support/Soak.
final class Library {
    private(set) var items: [Swatch] = []
    let folder: URL?, sharePalette: Bool
    static let home = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Soak")

    /// Pass nil to keep nothing on disk (demo and previews).
    init(folder: URL?) {
        self.folder = folder; sharePalette = folder != nil
        if let f = folder {
            try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
            if let d = try? Data(contentsOf: f.appendingPathComponent("colors.json")), let x = try? Self.decoder.decode([Swatch].self, from: d) { items = x }
        }
    }
    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e }()
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    @discardableResult func add(_ r: Reading) -> Swatch {
        let s = Swatch(color: r.color, name: Names.nearest(r.color), confidence: r.confidence, number: (items.map(\.number).max() ?? 0) + 1)
        items.append(s); save(); return s
    }
    func remove(_ id: UUID) { items.removeAll { $0.id == id }; save() }

    private func save() {
        guard let f = folder else { return }
        if let d = try? Self.encoder.encode(items) { try? d.write(to: f.appendingPathComponent("colors.json"), options: .atomic) }
        guard sharePalette else { return }
        // A "Soak" palette in the macOS colour picker, so the colours are there in every app.
        let list = NSColorList(name: "Soak")
        for s in items.reversed() { let c = Pigment.clamp01(s.color.p3); list.setColor(NSColor(displayP3Red: Pigment.encode(c.x), green: Pigment.encode(c.y), blue: Pigment.encode(c.z), alpha: 1), forKey: "\(s.name) \(s.number)") }
        try? list.write(to: nil)
    }

    var calibration: Calibration {
        get { folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent("calibration.json")) }.flatMap { try? Self.decoder.decode(Calibration.self, from: $0) } ?? Calibration() }
        set { if let f = folder, let d = try? Self.encoder.encode(newValue) { try? d.write(to: f.appendingPathComponent("calibration.json"), options: .atomic) } }
    }
    /// The raw numbers behind every reading, for tuning. Stays on this Mac.
    func log(_ r: Reading) {
        guard let f = folder else { return }
        struct Line: Encodable { var date = Date(); var hex: String; var confidence: Double; var calibrated: Bool; var response: Response }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = .sortedKeys
        guard var d = try? e.encode(Line(hex: r.color.hex, confidence: r.confidence, calibrated: r.calibrated, response: r.response)) else { return }
        d.append(10); let u = f.appendingPathComponent("readings.jsonl")
        if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(d); try? h.close() } else { try? d.write(to: u) }
    }

    /// Works out saved colours again from their raw readings, after the maths has improved. Keeps a backup.
    func recheck() -> [(old: Swatch, new: Swatch)] {
        struct Line: Decodable { var date: Date; var response: Response }
        guard let f = folder, let text = try? String(contentsOf: f.appendingPathComponent("readings.jsonl"), encoding: .utf8) else { return [] }
        let lines = text.split(separator: "\n").compactMap { try? Self.decoder.decode(Line.self, from: Data($0.utf8)) }, cal = calibration
        var changed: [(Swatch, Swatch)] = []
        for i in items.indices {
            // Only readings taken with the white that is set now can be redone.
            guard items[i].date >= cal.date, let l = lines.min(by: { abs($0.date.timeIntervalSince(items[i].date)) < abs($1.date.timeIntervalSince(items[i].date)) }), abs(l.date.timeIntervalSince(items[i].date)) < 2 else { continue }
            let r = Reader.solve(l.response, cal); guard r.color.hex != items[i].color.hex else { continue }
            let old = items[i]; items[i].color = r.color; items[i].name = Names.nearest(r.color); items[i].confidence = r.confidence
            changed.append((old, items[i]))
        }
        return changed
    }
    func saveRecheck() {
        guard let f = folder else { return }
        let s = f.appendingPathComponent("colors.json"), d = f.appendingPathComponent("colors-before-recheck.json")
        if !FileManager.default.fileExists(atPath: d.path) { try? FileManager.default.copyItem(at: s, to: d) }
        save()
    }

    // MARK: Export
    enum Kind: String, CaseIterable { case css, json, ase
        var label: String { ["css": "CSS variables", "json": "JSON", "ase": "Adobe swatches"][rawValue]! } }
    func export(_ k: Kind) -> Data {
        var seen: [String: Int] = [:]
        let named = items.map { s -> (String, Swatch) in
            let b = s.name.lowercased().replacingOccurrences(of: " ", with: "-"); seen[b, default: 0] += 1
            return (seen[b]! > 1 ? "\(b)-\(seen[b]!)" : b, s)
        }
        switch k {
        case .css: return Data((":root {\n" + named.map { "  --\($0.0): \($0.1.color.hex.lowercased());\n" }.joined() + "}\n").utf8)
        case .json:
            struct Out: Encodable { var name, hex, oklch, p3: String; var date: Date }
            return (try? Self.encoder.encode(named.map { Out(name: $0.1.name, hex: $0.1.color.hex, oklch: $0.1.color.text(.oklch), p3: $0.1.color.text(.p3), date: $0.1.date) })) ?? Data()
        case .ase:
            var d = Data("ASEF".utf8)
            func u16(_ x: Int) -> Data { Data([UInt8(x >> 8 & 255), UInt8(x & 255)]) }
            func u32(_ x: UInt32) -> Data { Data([UInt8(x >> 24), UInt8(x >> 16 & 255), UInt8(x >> 8 & 255), UInt8(x & 255)]) }
            d += u16(1) + u16(0) + u32(UInt32(items.count))
            for s in items {
                let n = Array(s.name.utf16) + [0]; var b = u16(n.count); n.forEach { b += u16(Int($0)) }
                b += Data("RGB ".utf8); let c = s.color.srgb
                for v in [c.x, c.y, c.z] { b += u32(Float(v).bitPattern) }
                b += u16(2); d += u16(1) + u32(UInt32(b.count)) + b
            }
            return d
        }
    }
}
