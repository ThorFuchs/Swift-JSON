// SPDX-License-Identifier: Apache-2.0
import JSON

extension JSONHTMLRenderer {
    package func nativeBytes(_ value: JSON, options: JSONWritingOptions, meter: inout JSONWorkMeter) throws -> [UInt8] {
        let bytes = try JSONWriter(options: options).write(value, meter: &meter, admitted: true)
        try meter.work(UInt64(bytes.count))
        return bytes
    }
    /// Writes `value` with syntax spans: one `<span class="kind">` per run of bytes of
    /// the same token kind. The writer's bytes are classified after writing, which
    /// gives the same runs as the cursor's per-byte token kinds.
    package func highlighted(_ value: JSON, options: JSONWritingOptions, output: inout JSONHTMLDocumentBuffer, meter: inout JSONWorkMeter) throws {
        let bytes = try JSONBufferWriter(options: options, countsOutput: false).write(value, meter: &meter)
        try meter.work(UInt64(bytes.count))
        var active: JSONWritingTokenKind?
        func emit(_ kind: JSONWritingTokenKind, _ run: Range<Int>, _ output: inout JSONHTMLDocumentBuffer, _ meter: inout JSONWorkMeter) throws {
            if kind != active {
                if let active, active != .whitespace { try output.append("</span>", meter: &meter) }
                try output.addDOM(4, meter: &meter)
                if kind != .whitespace {
                    try output.append("<span class=\"", meter: &meter)
                    try output.append(kind.rawValue, meter: &meter)
                    try output.append("\">", meter: &meter)
                }
                active = kind
            }
            try output.escaped(contentsOf: bytes[run], meter: &meter)
        }
        // Containers open: true for objects. A key is expected after `{` and after `,` in an object.
        var objects: [Bool] = [], expectsKey = false
        var index = 0
        while index < bytes.count {
            let start = index, kind: JSONWritingTokenKind
            switch bytes[index] {
            case 32, 9, 10, 13:
                repeat { index += 1 } while index < bytes.count && (bytes[index] == 32 || bytes[index] == 9 || bytes[index] == 10 || bytes[index] == 13)
                kind = .whitespace
            case 123: objects.append(true); expectsKey = true; index += 1; kind = .punctuation
            case 91: objects.append(false); expectsKey = false; index += 1; kind = .punctuation
            case 125, 93: objects.removeLast(); expectsKey = false; index += 1; kind = .punctuation
            case 44: expectsKey = objects.last == true; index += 1; kind = .punctuation
            case 58: expectsKey = false; index += 1; kind = .punctuation
            case 34:
                index += 1
                while bytes[index] != 34 { index += bytes[index] == 92 ? 2 : 1 }
                index += 1
                kind = expectsKey ? .key : .string
                expectsKey = false
            case 116, 102:
                repeat { index += 1 } while index < bytes.count && bytes[index] >= 97 && bytes[index] <= 122
                kind = .boolean
            case 110:
                index += 4; kind = .null
            default:
                repeat { index += 1 } while index < bytes.count && Self.isNumberByte(bytes[index])
                kind = .number
            }
            try emit(kind, start..<index, &output, &meter)
        }
        if let active, active != .whitespace { try output.append("</span>", meter: &meter) }
        try meter.release(UInt64(bytes.count))
    }
    private static func isNumberByte(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || byte == 45 || byte == 43 || byte == 46 || byte == 101 || byte == 69
    }
    package func label(_ component: JSONLocationComponent?, output: inout JSONHTMLDocumentBuffer, meter: inout JSONWorkMeter, searchable: Bool) throws {
        switch component {
        case .key(let key):
            try output.append(searchable ? "<code class=\"key-label key\" data-search>" : "<code class=\"key\">", meter: &meter)
            let quoted = try JSONBufferWriter(options: .init(numberStyle: .preserved), countsOutput: false)
                .write(.string(key.string), meter: &meter)
            try output.escaped(contentsOf: quoted, meter: &meter)
            try meter.release(UInt64(quoted.count))
            try output.append("</code>", meter: &meter)
        case .index(let index):
            try output.append("[", meter: &meter); try output.decimal(UInt64(index), meter: &meter); try output.append("]", meter: &meter)
        case nil: try output.append("Root", meter: &meter)
        }
    }
    package func pointerBytes(_ path: [JSONLocationComponent], meter: inout JSONWorkMeter) throws -> [UInt8] {
        try meter.require(.pointerTokens, UInt64(path.count))
        var result: [UInt8] = []
        func emit(_ byte: UInt8, meter: inout JSONWorkMeter) throws {
            try meter.work(); try meter.require(.pointerBytes, UInt64(result.count) + 1)
            try meter.charge(.outputBytes); try meter.retain(1); result.append(byte)
        }
        for component in path {
            try emit(47, meter: &meter)
            let token: String
            switch component {
            case .key(let key): token = key.string
            case .index(let index): try meter.retain(20); try meter.work(20); token = String(index)
            }
            for byte in token.utf8 {
                try meter.work()
                if byte == 126 || byte == 47 { try emit(126, meter: &meter); try emit(byte == 126 ? 48 : 49, meter: &meter) }
                else { try emit(byte, meter: &meter) }
            }
            if case .index = component { try meter.release(20) }
        }
        return result
    }
}

extension JSONHTMLDocumentBuffer {
    // Reserve the complete fixed decimal scratch before any owned formatting.
    package mutating func decimal(_ value: UInt64, meter: inout JSONWorkMeter) throws {
        try meter.retain(20)
        var digits = 1, scale: UInt64 = 1
        while value / scale >= 10 { digits += 1; scale *= 10 }
        try meter.work(UInt64(digits))
        try appendDigits(value, scale: scale, meter: &meter)
        try meter.release(20)
    }
    package mutating func base64(_ bytes: [UInt8], meter: inout JSONWorkMeter) throws {
        let table = JSONHTMLInteractiveAssets.base64Alphabet
        // Charge before building: the work per input group and per output byte and
        // the scratch bytes; the metadata and document budgets follow in bulk.
        let groups = (bytes.count + 2) / 3, count = groups * 4
        try meter.work(UInt64(groups + count))
        try meter.retain(UInt64(count))
        var encoded: [UInt8] = []
        encoded.reserveCapacity(count)
        var index = 0
        while index < bytes.count {
            let a = bytes[index], b = index + 1 < bytes.count ? bytes[index + 1] : 0, c = index + 2 < bytes.count ? bytes[index + 2] : 0
            encoded.append(table[Int(a >> 2)])
            encoded.append(table[Int((a & 3) << 4 | b >> 4)])
            encoded.append(index + 1 < bytes.count ? table[Int((b & 15) << 2 | c >> 6)] : 61)
            encoded.append(index + 2 < bytes.count ? table[Int(c & 63)] : 61)
            index += min(3, bytes.count - index)
        }
        try addMetadata(UInt64(encoded.count), meter: &meter)
        try append(contentsOf: encoded, meter: &meter)
        try meter.release(UInt64(count))
    }
}
