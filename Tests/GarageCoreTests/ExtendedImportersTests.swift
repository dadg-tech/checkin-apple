import Foundation
import Testing
@testable import GarageCore

@Suite("Extended Importers & Owner Journal Transfer")
struct ExtendedImportersTests {
    @Test func importsFuelioMultiSectionCSVWithImperialUnits() throws {
        let fuelio = """
        "## Vehicle"
        "Name","Description"
        "BMW 330i","Sedan"
        "## Log"
        "Data","Odo (mi)","Fuel (US gallons)","Full","Price (optional)","l/100km (optional)","latitude (optional)","longitude (optional)","City (optional)","Notes (optional)","Missed"
        "2026-03-10","10000","10.0","1","45.50","","","","","Shell 93","0"
        "## CostCategories"
        "CostTypeID","Name"
        "1","Maintenance"
        "2","Car Wash"
        "## Costs"
        "CostTitle","Date","Odo","CostTypeID","Notes","Cost"
        "Oil change","2026-03-12","10100","1","5W-30","120.00"
        "Hand wash","2026-03-15","10200","2","","25.00"
        """
        let carID = UUID()
        let result = try FuelioImporter.importFile(
            Data(fuelio.utf8),
            carID: carID,
            existing: [],
            options: .init(dateOrder: .ymd, distanceUnit: .miles, volumeUnit: .usGallons, currency: .usd)
        )
        #expect(result.rows.count == 3)
        #expect(result.rows[0].kind == .fuel)
        #expect(result.rows[0].kopecks == 4550)
        #expect(result.rows[0].odometer == 16093)
        #expect(result.rows[0].milliliters == 37854)
        #expect(result.rows[1].kind == .service)
        #expect(result.rows[1].category == "service")
        #expect(result.rows[2].category == "wash")
    }

    @Test func importsLubeLoggerFuelAndServiceCSVs() throws {
        let fuelCSV = """
        Date,Odometer,FuelConsumed,Cost,IsFillToFull,MissedFuelUp,Notes
        2026-04-01,55000,45.2,3200.50,True,False,95-й бензин
        """
        let carID = UUID()
        let fuel = try LubeLoggerImporter.importFile(Data(fuelCSV.utf8), type: .fuel, carID: carID, existing: [])
        #expect(fuel.rows.count == 1)
        #expect(fuel.rows[0].kopecks == 320050)
        #expect(fuel.rows[0].milliliters == 45200)
        #expect(fuel.rows[0].fullTank == true)

        let serviceCSV = """
        Date,Odometer,Description,Notes,Cost
        2026-04-05,55300,Brake pads,Brembo front,14500
        """
        let svc = try LubeLoggerImporter.importFile(Data(serviceCSV.utf8), type: .service, carID: carID, existing: [])
        #expect(svc.rows.count == 1)
        #expect(svc.rows[0].kind == .service)
        #expect(svc.rows[0].kopecks == 1450000)
        #expect(svc.rows[0].note.contains("Brake pads"))
    }

    @Test func importsBankStatementAndFiltersAutoMCCAndSkipsRefunds() throws {
        let statement = """
        Дата операции;Сумма операции;Описание;Категория;MCC;Статус
        10.04.2026;-3500,00;АЗС ЛУКОЙЛ;Топливо;5541;OK
        10.04.2026;3500,00;АЗС ЛУКОЙЛ ВОЗВРАТ;Топливо;5541;OK
        11.04.2026;-850,00;Пятёрочка;Супермаркеты;5411;OK
        12.04.2026;-400,00;МОСПАРКИНГ;Транспорт;7523;OK
        """
        let carID = UUID()
        let result = try BankStatementImporter.importFile(Data(statement.utf8), carID: carID, existing: [], onlyAutoRelated: true)
        #expect(result.rows.count == 2)
        #expect(result.rows[0].category == "fuel")
        #expect(result.rows[0].kopecks == 350000)
        #expect(result.rows[1].category == "parking")
        #expect(result.rows[1].kopecks == 40000)
        #expect(result.warnings.contains { $0.contains("возвратов: 1") })
    }

    @Test func ownerJournalRoundTripsAndDetectsTampering() throws {
        let car = Car(name: "BMW G30", initialKM: 40000, currency: .eur)
        let entry = Entry(carID: car.id, date: Date(timeIntervalSince1970: 1_773_000_000),
                          kind: .fuel, category: "fuel", kopecks: 7500, odometer: 41200, milliliters: 48000,
                          note: "Shell V-Power", fullTank: true)
        let exported = try OwnerJournalTransfer.export(car: car, entries: [entry])

        let previewEmpty = try OwnerJournalTransfer.preview(exported, car: car, existing: [])
        #expect(previewEmpty.newEntries.count == 1)
        #expect(previewEmpty.exactDuplicates == 0)

        let previewDup = try OwnerJournalTransfer.preview(exported, car: car, existing: [entry])
        #expect(previewDup.newEntries.isEmpty)
        #expect(previewDup.exactDuplicates == 1)

        // Tamper payload -> checksum mismatch
        var tampered = String(decoding: exported, as: UTF8.self)
        tampered = tampered.replacingOccurrences(of: "Shell V-Power", with: "Shell Tampered")
        #expect(throws: Error.self) {
            _ = try OwnerJournalTransfer.preview(Data(tampered.utf8), car: car, existing: [])
        }

        // Verify exported JSON matches Check-in web format ("checkin-owner-expenses")
        let exportedText = String(decoding: exported, as: UTF8.self)
        #expect(exportedText.contains("\"format\":\"checkin-owner-expenses\""))
        #expect(exportedText.contains("\"amountKopecks\":7500"))
    }

    @Test func importsMinimalXLSXWorksheetWithSharedStrings() throws {
        let xlsx = StoredZIP.build([
            .init(name: "[Content_Types].xml", data: Data("""
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
            <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
            <Default Extension="xml" ContentType="application/xml"/>
            <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
            <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
            <Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>
            </Types>
            """.utf8)),
            .init(name: "_rels/.rels", data: Data("""
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
            <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
            </Relationships>
            """.utf8)),
            .init(name: "xl/workbook.xml", data: Data("""
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
            <sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets>
            </workbook>
            """.utf8)),
            .init(name: "xl/_rels/workbook.xml.rels", data: Data("""
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
            <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
            <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>
            </Relationships>
            """.utf8)),
            .init(name: "xl/sharedStrings.xml", data: Data("""
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="5" uniqueCount="5">
            <si><t>date</t></si>
            <si><t>category</t></si>
            <si><t>amount_rub</t></si>
            <si><t>2026-05-01</t></si>
            <si><t>fuel</t></si>
            </sst>
            """.utf8)),
            .init(name: "xl/worksheets/sheet1.xml", data: Data("""
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
            <sheetData>
            <row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>2</v></c></row>
            <row r="2"><c r="A2" t="s"><v>3</v></c><c r="B2" t="s"><v>4</v></c><c r="C2"><v>120.50</v></c></row>
            </sheetData>
            </worksheet>
            """.utf8)),
        ])
        let carID = UUID()
        let result = try XLSXImporter.importFile(xlsx, carID: carID, existing: [])
        #expect(result.rows.count == 1)
        #expect(result.rows[0].kind == .fuel)
        #expect(result.rows[0].category == "fuel")
        #expect(result.rows[0].kopecks == 12050)
    }

    @Test func rejectsMalformedBalancedQuotesInCSV() {
        #expect(throws: GarageError.self) {
            _ = try CSVSupport.rows("a,b\nfoo\"\"bar,x", separator: ",", maxRows: 100, errorMessage: "bad")
        }
        #expect(throws: GarageError.self) {
            _ = try CSVSupport.rows("a,b\n\"foo\"bar,x", separator: ",", maxRows: 100, errorMessage: "bad")
        }
    }

    @Test func preservesEmptyTrailingFieldOnFinalRowWithoutNewline() throws {
        let rows = try CSVSupport.rows(
            "h1,h2,h3\n2026-05-01,fuel,120.50\n2026-05-02,fuel,",
            separator: ",",
            maxRows: 100,
            errorMessage: "bad"
        )
        #expect(rows.count == 3)
        #expect(rows[2] == ["2026-05-02", "fuel", ""])
    }

    @Test func importsXLSXWithSparseFinalRowAndEmptyTrailingCell() throws {
        let xlsx = buildXLSX(sheetXML: """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <sheetData>
        <row r="1">
        <c r="A1" t="inlineStr"><is><t>date</t></is></c>
        <c r="B1" t="inlineStr"><is><t>category</t></is></c>
        <c r="C1" t="inlineStr"><is><t>amount_rub</t></is></c>
        <c r="D1" t="inlineStr"><is><t>comment</t></is></c>
        </row>
        <row r="2">
        <c r="A2" t="inlineStr"><is><t>2026-05-01</t></is></c>
        <c r="B2" t="inlineStr"><is><t>fuel</t></is></c>
        <c r="C2"><v>120.50</v></c>
        <c r="D2" t="inlineStr"><is><t>Shell</t></is></c>
        </row>
        <row r="3">
        <c r="A3" t="inlineStr"><is><t>2026-05-02</t></is></c>
        <c r="B3" t="inlineStr"><is><t>fuel</t></is></c>
        <c r="C3"><v>55</v></c>
        <c r="D3"/>
        </row>
        </sheetData>
        </worksheet>
        """)
        let carID = UUID()
        let result = try XLSXImporter.importFile(xlsx, carID: carID, existing: [])
        #expect(result.rows.count == 2)
        #expect(result.rows[1].kopecks == 5500)
    }

    @Test func rejectsXLSXWithOversizedColumnReference() {
        let xlsx = buildXLSX(sheetXML: """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <sheetData>
        <row r="1"><c r="AAAAAAAAAAAA1"><v>1</v></c></row>
        </sheetData>
        </worksheet>
        """)
        #expect(throws: GarageError.self) {
            _ = try XLSXImporter.importFile(xlsx, carID: UUID(), existing: [])
        }
    }

    @Test func rejectsCSVWithMoreBlankRowsThanMaxRows() {
        #expect(throws: GarageError.self) {
            _ = try CSVSupport.rows(String(repeating: "\n", count: 101), separator: ",", maxRows: 100, errorMessage: "bad")
        }
        #expect(throws: GarageError.self) {
            _ = try CSVSupport.rows(String(repeating: ",\n", count: 101), separator: ",", maxRows: 100, errorMessage: "bad")
        }
    }

    @Test func rejectsXLSXWithWhitespaceAroundOversizedColumnReference() {
        let xlsx = buildXLSX(sheetXML: """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <sheetData>
        <row r="1"><c r = "AAAAAAAAAAAA1"><v>1</v></c></row>
        </sheetData>
        </worksheet>
        """)
        #expect(throws: GarageError.self) {
            _ = try XLSXImporter.importFile(xlsx, carID: UUID(), existing: [])
        }
    }

    @Test func importsXLSXInlineRichTextWithCDATAAndSkipsPhoneticRuns() throws {
        let xlsx = buildXLSX(sheetXML: """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <sheetData>
        <row r="1">
        <c r="A1" t="inlineStr"><is><t>date</t></is></c>
        <c r="B1" t="inlineStr"><is><t>category</t></is></c>
        <c r="C1" t="inlineStr"><is><t>amount_rub</t></is></c>
        <c r="D1" t="inlineStr"><is><t>comment</t></is></c>
        </row>
        <row r="2">
        <c r="A2" t="inlineStr"><is><t>2026-05-01</t></is></c>
        <c r="B2" t="inlineStr"><is><t>fuel</t></is></c>
        <c r="C2"><v>120.50</v></c>
        <c r="D2" t="inlineStr"><is><r><t>Hello </t></r><r><t><![CDATA[World]]></t></r><rPh><t>phonetic</t></rPh></is></c>
        </row>
        </sheetData>
        </worksheet>
        """)
        let result = try XLSXImporter.importFile(xlsx, carID: UUID(), existing: [])
        #expect(result.rows.count == 1)
        #expect(result.rows[0].note == "Hello World")
    }

    private func buildXLSX(sheetXML: String) -> Data {
        StoredZIP.build([
            .init(name: "xl/worksheets/sheet1.xml", data: Data(sheetXML.utf8)),
        ])
    }
}

private struct StoredZIP {
    struct Entry {
        let name: String
        let data: Data
    }

    static func build(_ entries: [Entry]) -> Data {
        var archive = Data()
        var central = Data()
        var count: UInt16 = 0
        for entry in entries {
            let name = Data(entry.name.utf8)
            let crc = crc32(entry.data)
            let size = UInt32(entry.data.count)
            let offset = UInt32(archive.count)

            archive.appendLE(UInt32(0x0403_4b50))
            archive.appendLE(UInt16(20))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(crc)
            archive.appendLE(size)
            archive.appendLE(size)
            archive.appendLE(UInt16(name.count))
            archive.appendLE(UInt16(0))
            archive.append(name)
            archive.append(entry.data)

            central.appendLE(UInt32(0x0201_4b50))
            central.appendLE(UInt16(20))
            central.appendLE(UInt16(20))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(crc)
            central.appendLE(size)
            central.appendLE(size)
            central.appendLE(UInt16(name.count))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt32(0))
            central.appendLE(offset)
            central.append(name)
            count += 1
        }
        let centralOffset = UInt32(archive.count)
        archive.append(central)
        archive.appendLE(UInt32(0x0605_4b50))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(0))
        archive.appendLE(count)
        archive.appendLE(count)
        archive.appendLE(UInt32(central.count))
        archive.appendLE(centralOffset)
        archive.appendLE(UInt16(0))
        return archive
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
        }
        return ~crc
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        append(UInt8(value & 0xff))
        append(UInt8(value >> 8))
    }

    mutating func appendLE(_ value: UInt32) {
        append(UInt8(value & 0xff))
        append(UInt8((value >> 8) & 0xff))
        append(UInt8((value >> 16) & 0xff))
        append(UInt8(value >> 24))
    }
}
