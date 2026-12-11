import Foundation
import zlib

enum SuishoujiFixture {
    static func workbook(invalid: Bool = false, addsSecondLunch: Bool = false) -> Data {
        let regular = ["交易类型", "日期", "一级分类", "二级分类", "支出账户", "账户币种", "金额", "成员", "备注"]
        let sheets: [(String, [[String]])] = [
            ("支出", [regular, ["支出", "2026-09-01 12:00:00", "食品酒水", "午餐  ", "测试现金", "CNY", invalid ? "不是金额" : "12.34", "家人", "午餐测试"]] + (addsSecondLunch ? [["支出", "2026-09-01 13:00:00", "专项开支", "午餐", "测试现金", "CNY", "1.00", "", "不同父级"]] : [])),
            ("收入", [["交易类型", "日期", "一级分类", "收入账户", "账户币种", "金额"], ["收入", "2026-09-01 09:00:00", "工资", "测试现金", "CNY", "100"]]),
            ("转账", [["交易类型", "日期", "转出账户", "转入账户", "账户币种", "金额"], ["转账", "2026-09-02 09:00:00", "测试现金", "测试储蓄", "CNY", "20"]]),
            ("退款", [["交易类型", "日期", "一级分类", "二级分类", "账户1", "账户币种", "金额"], ["退款", "2026-09-03 09:00:00", "食品酒水", "午餐", "测试现金", "CNY", "-2.34"]]),
            ("负债变更", [["交易类型", "日期", "账户1", "账户2", "账户币种", "金额"], ["负债变更", "2026-09-04 09:00:00", "测试储蓄", "", "CNY", "5"]]),
            ("债权变更", [["交易类型", "日期", "账户1", "账户2", "账户币种", "金额"], ["债权变更", "2026-09-05 09:00:00", "测试储蓄", "", "CNY", "10"]])
        ]
        var parts: [(String, String)] = []
        parts.append(("[Content_Types].xml", """
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/></Types>
        """))
        parts.append(("_rels/.rels", "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"))
        parts.append(("xl/workbook.xml", "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><sheets>" + sheets.enumerated().map { "<sheet name=\"\($0.element.0)\" sheetId=\"\($0.offset+1)\" r:id=\"rId\($0.offset+1)\"/>" }.joined() + "</sheets></workbook>"))
        parts.append(("xl/_rels/workbook.xml.rels", "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" + sheets.indices.map { "<Relationship Id=\"rId\($0+1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\($0+1).xml\"/>" }.joined() + "</Relationships>"))
        for (index, sheet) in sheets.enumerated() {
            let xml = sheet.1.enumerated().map { row in
                "<row r=\"\(row.offset+1)\">" + row.element.enumerated().map { cell in
                    "<c r=\"\(String(UnicodeScalar(65+cell.offset)!))\(row.offset+1)\" t=\"inlineStr\"><is><t>\(cell.element)</t></is></c>"
                }.joined() + "</row>"
            }.joined()
            parts.append(("xl/worksheets/sheet\(index+1).xml", "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData>" + xml + "</sheetData></worksheet>"))
        }
        return zip(parts)
    }

    static func zip(_ parts: [(String, String)]) -> Data {
        var output = Data(), central = Data()
        func integers(_ values: [(UInt32, Int)]) -> Data {
            Data(values.flatMap { value, size in (0..<size).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } })
        }
        for (name, text) in parts {
            let bytes = Data(text.utf8), filename = Data(name.utf8), offset = UInt32(output.count)
            let crc = bytes.withUnsafeBytes { UInt32(crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt($0.count))) }
            let size = UInt32(bytes.count), length = UInt32(filename.count)
            output += integers([(0x04034b50,4),(20,2),(0,2),(0,2),(0,2),(0,2),(crc,4),(size,4),(size,4),(length,2),(0,2)]) + filename + bytes
            central += integers([(0x02014b50,4),(20,2),(20,2),(0,2),(0,2),(0,2),(0,2),(crc,4),(size,4),(size,4),(length,2),(0,2),(0,2),(0,2),(0,2),(0,4),(offset,4)]) + filename
        }
        let start = UInt32(output.count)
        output += central
        output += integers([(0x06054b50,4),(0,2),(0,2),(UInt32(parts.count),2),(UInt32(parts.count),2),(UInt32(central.count),4),(start,4),(0,2)])
        return output
    }
}
