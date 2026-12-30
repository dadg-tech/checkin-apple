import Foundation
import SwiftCSV

enum CSVSupport {
    static func rows(
        _ text: String,
        separator: Character,
        maxRows: Int,
        errorMessage: String
    ) throws -> [[String]] {
        let invalid = GarageError(errorMessage)
        try validate(text, separator: separator, maxRows: maxRows, invalid: invalid)

        let source = text.hasSuffix("\n") ? text : text + "\n"
        let parsed: CSV<Enumerated>
        do {
            parsed = try CSV<Enumerated>(
                string: source,
                delimiter: CSVDelimiter.character(separator),
                loadColumns: false
            )
        } catch {
            throw invalid
        }

        var rows = [[String]]()
        do {
            try parsed.enumerateAsArray(startAt: 0, rowLimit: nil) { row in
                rows.append(row)
            }
        } catch {
            throw invalid
        }

        var kept = [[String]]()
        for row in rows {
            guard row.count <= 128 else { throw invalid }
            if row.count == 1 && row[0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                continue
            }
            kept.append(row)
            guard kept.count <= maxRows else { throw invalid }
        }
        return kept
    }

    /// Single O(N) time / O(1) memory pass that enforces strict RFC 4180 quoting and
    /// bounded row/column counts before SwiftCSV allocates any memory.
    private static func validate(
        _ text: String,
        separator: Character,
        maxRows: Int,
        invalid: GarageError
    ) throws {
        let quote: UInt8 = 0x22
        let cr: UInt8 = 0x0D
        let lf: UInt8 = 0x0A
        let separatorBytes = Array(separator.utf8)
        guard separatorBytes.count == 1, let delimiter = separatorBytes.first else { return }

        var totalRows = 0

        func finishRow() throws {
            totalRows += 1
            if totalRows > maxRows { throw invalid }
        }

        var iterator = text.utf8.makeIterator()
        var nextByte = iterator.next()
        var inQuotes = false
        var closedQuote = false
        var fieldStarted = false
        var columns = 1
        var hasPendingRow = false
        var pendingLF = false

        while let byte = nextByte {
            nextByte = iterator.next()

            if pendingLF {
                pendingLF = false
                if byte == lf { continue }
            }

            if inQuotes {
                if byte == quote {
                    if nextByte == quote {
                        nextByte = iterator.next()
                    } else {
                        inQuotes = false
                        closedQuote = true
                    }
                }
                continue
            }

            if closedQuote {
                if byte == delimiter {
                    closedQuote = false
                    fieldStarted = false
                    columns += 1
                    if columns > 128 { throw invalid }
                } else if byte == cr || byte == lf {
                    closedQuote = false
                    try finishRow()
                    columns = 1
                    hasPendingRow = false
                    fieldStarted = false
                    if byte == cr { pendingLF = true }
                } else {
                    throw invalid
                }
                continue
            }

            if byte == quote {
                if fieldStarted { throw invalid }
                fieldStarted = true
                inQuotes = true
                hasPendingRow = true
            } else if byte == delimiter {
                fieldStarted = false
                hasPendingRow = true
                columns += 1
                if columns > 128 { throw invalid }
            } else if byte == cr || byte == lf {
                try finishRow()
                columns = 1
                hasPendingRow = false
                fieldStarted = false
                if byte == cr { pendingLF = true }
            } else {
                fieldStarted = true
                hasPendingRow = true
            }
        }

        if inQuotes { throw invalid }
        if hasPendingRow { try finishRow() }
    }
}
