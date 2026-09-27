import Foundation
import zlib

/// Reads the OOXML parts in memory; never extracts paths supplied by a workbook.
enum XLSXReader {
    struct Sheet { let name: String; let rows: [(number: Int, cells: [String: String])] }

    static func read(_ data: Data) throws -> [Sheet] {
        let archive = try ZIP(data)
        let workbook = try XML(archive.part("xl/workbook.xml"))
        let relationships = try XML(archive.part("xl/_rels/workbook.xml.rels"))
        let shared = try archive.optionalPart("xl/sharedStrings.xml").map { try XML($0).strings } ?? []
        return try workbook.sheets.map { sheet in
            guard let target = relationships.relationships[sheet.id], !target.contains(".."), !target.contains(":") else {
                throw SuishoujiError.message("文件中的工作表引用无效。")
            }
            let path = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
            let xml = try XML(archive.part(path), shared: shared)
            return Sheet(name: sheet.name, rows: xml.rows)
        }
    }

    private final class XML: NSObject, XMLParserDelegate {
        var sheets: [(name: String, id: String)] = []
        var relationships: [String: String] = [:]
        var strings: [String] = []
        var rows: [(number: Int, cells: [String: String])] = []
        var shared: [String]
        var cells: [String: String] = [:]
        var row = 0, reference = "", type = "", value = "", text = "", item = ""
        var inText = false, inValue = false, inItem = false, hasFormula = false
        var failure: String?
        init(_ data: Data, shared: [String] = []) throws {
            self.shared = shared
            super.init()
            let parser = XMLParser(data: data)
            parser.shouldResolveExternalEntities = false
            parser.delegate = self
            guard parser.parse(), failure == nil else { throw SuishoujiError.message(failure ?? "Excel 内容损坏，无法读取。") }
        }
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            switch name {
            case "sheet": sheets.append((a["name"] ?? "", a["r:id"] ?? ""))
            case "Relationship": if a["TargetMode"] != "External" { relationships[a["Id"] ?? ""] = a["Target"] }
            case "si": item = ""; inItem = true
            case "row": row = Int(a["r"] ?? "") ?? rows.count + 1; cells = [:]
            case "c": reference = a["r"] ?? ""; type = a["t"] ?? ""; value = ""; text = ""; hasFormula = false
            case "f": hasFormula = true
            case "v": inValue = true
            case "t": inText = true
            default: break
            }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inValue { value += string }
            if inText { if inItem { item += string } else { text += string } }
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch name {
            case "v": inValue = false
            case "t": inText = false
            case "si": strings.append(item); inItem = false
            case "c":
                let column = String(reference.prefix { $0.isLetter })
                if type == "s" {
                    guard let index = Int(value), shared.indices.contains(index) else { failure = "Excel 文本索引无效。"; parser.abortParsing(); return }
                    cells[column] = shared[index]
                } else { cells[column] = type == "inlineStr" ? text : value }
                if hasFormula || type == "e" { cells[column] = "#不支持公式或错误单元格#" }
            case "row": rows.append((row, cells))
            default: break
            }
        }
    }

    private struct ZIP {
        let bytes: [UInt8]
        var parts: [String: (offset: Int, compressed: Int, size: Int, method: Int, crc: UInt32)] = [:]
        init(_ data: Data) throws {
            guard data.count <= 30_000_000, data.count >= 22 else { throw SuishoujiError.message("请选择 30 MB 以内的随手记 .xlsx 文件。") }
            bytes = Array(data)
            guard let end = stride(from: bytes.count - 22, through: max(0, bytes.count - 65_557), by: -1).first(where: { u32($0) == 0x06054b50 }) else { throw SuishoujiError.message("不是有效的 .xlsx 文件，或文件已加密。") }
            guard u16(end + 4) == 0, u16(end + 6) == 0 else { throw SuishoujiError.message("不支持分卷 Excel 文件。") }
            var offset = Int(u32(end + 16)), total = 0
            for _ in 0..<u16(end + 10) {
                guard offset + 46 <= bytes.count, u32(offset) == 0x02014b50 else { throw SuishoujiError.message("Excel 压缩目录损坏。") }
                let compressed = Int(u32(offset + 20)), size = Int(u32(offset + 24))
                let nameLength = u16(offset + 28), extra = u16(offset + 30), comment = u16(offset + 32)
                guard offset + 46 + nameLength + extra + comment <= bytes.count,
                      u16(offset + 8) & 1 == 0, size <= 50_000_000 else { throw SuishoujiError.message("文件已加密或解压内容过大。") }
                total += size
                guard total <= 120_000_000 else { throw SuishoujiError.message("Excel 解压内容超过 120 MB。") }
                let name = String(decoding: bytes[(offset + 46)..<(offset + 46 + nameLength)], as: UTF8.self)
                guard parts[name] == nil else { throw SuishoujiError.message("Excel 包含重复的内部文件。") }
                parts[name] = (Int(u32(offset + 42)), compressed, size, u16(offset + 10), u32(offset + 16))
                offset += 46 + nameLength + extra + comment
            }
        }
        func u16(_ i: Int) -> Int { Int(bytes[i]) | Int(bytes[i + 1]) << 8 }
        func u32(_ i: Int) -> UInt32 { UInt32(bytes[i]) | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2]) << 16 | UInt32(bytes[i + 3]) << 24 }
        func optionalPart(_ name: String) throws -> Data? { parts[name] == nil ? nil : try part(name) }
        func part(_ name: String) throws -> Data {
            guard let p = parts[name], p.offset + 30 <= bytes.count, u32(p.offset) == 0x04034b50 else { throw SuishoujiError.message("Excel 缺少必要内容：\(name)") }
            let start = p.offset + 30 + u16(p.offset + 26) + u16(p.offset + 28)
            guard start + p.compressed <= bytes.count else { throw SuishoujiError.message("Excel 文件不完整。") }
            let input = Array(bytes[start..<(start + p.compressed)])
            var output = [UInt8](repeating: 0, count: max(p.size, 1))
            if p.method == 0 { output = input }
            else if p.method == 8 {
                var stream = z_stream()
                guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw SuishoujiError.message("无法初始化 Excel 解压。") }
                defer { inflateEnd(&stream) }
                let status = input.withUnsafeBytes { source in
                    output.withUnsafeMutableBytes { destination in
                        stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: Bytef.self).baseAddress)
                        stream.avail_in = uInt(input.count)
                        stream.next_out = destination.bindMemory(to: Bytef.self).baseAddress
                        stream.avail_out = uInt(destination.count)
                        return inflate(&stream, Z_FINISH)
                    }
                }
                guard status == Z_STREAM_END, stream.total_out == p.size else { throw SuishoujiError.message("Excel 解压失败。") }
                output = Array(output.prefix(p.size))
            } else { throw SuishoujiError.message("不支持此 Excel 压缩方式。") }
            let checksum = output.withUnsafeBytes { crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt($0.count)) }
            guard output.count == p.size, UInt32(checksum) == p.crc else { throw SuishoujiError.message("Excel 文件校验失败。") }
            return Data(output)
        }
    }
}
