import Foundation

/// Minimal protobuf reader/writer for the schema-18 collection blobs.
struct ProtobufReader {
    let data: Data
    private(set) var offset = 0

    init(_ data: Data) {
        self.data = data
    }

    var isAtEnd: Bool { offset >= data.count }

    mutating func nextField() -> (number: Int, wire: Int)? {
        guard !isAtEnd else { return nil }
        guard let key = readVarint() else { return nil }
        return (Int(key >> 3), Int(key & 0x7))
    }

    mutating func readVarint() -> UInt64? {
        var result: UInt64 = 0
        var shift = 0
        while offset < data.count {
            let byte = data[offset]
            offset += 1
            result |= UInt64(byte & 0x7f) << shift
            if byte & 0x80 == 0 { return result }
            shift += 7
            if shift > 63 { return nil }
        }
        return nil
    }

    mutating func readFixed32() -> UInt32? {
        guard offset + 4 <= data.count else { return nil }
        let value = data.subdata(in: offset..<(offset + 4)).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        offset += 4
        return UInt32(littleEndian: value)
    }

    mutating func readFixed64() -> UInt64? {
        guard offset + 8 <= data.count else { return nil }
        let value = data.subdata(in: offset..<(offset + 8)).withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }
        offset += 8
        return UInt64(littleEndian: value)
    }

    mutating func readBytes() -> Data? {
        guard let length = readVarint(), offset + Int(length) <= data.count else { return nil }
        let slice = data.subdata(in: offset..<(offset + Int(length)))
        offset += Int(length)
        return slice
    }

    mutating func readString() -> String? {
        guard let bytes = readBytes() else { return nil }
        return String(data: bytes, encoding: .utf8) ?? ""
    }

    mutating func skip(wire: Int) {
        switch wire {
        case 0: _ = readVarint()
        case 1: _ = readFixed64()
        case 2: _ = readBytes()
        case 5: _ = readFixed32()
        default: offset = data.count
        }
    }

    mutating func readFloat() -> Float? {
        guard let bits = readFixed32() else { return nil }
        return Float(bitPattern: bits)
    }
}

struct ProtobufWriter {
    private(set) var data = Data()

    mutating func writeVarint(_ value: UInt64) {
        var value = value
        while value >= 0x80 {
            data.append(UInt8(value & 0x7f) | 0x80)
            value >>= 7
        }
        data.append(UInt8(value))
    }

    mutating func writeKey(_ field: Int, _ wire: Int) {
        writeVarint(UInt64((field << 3) | wire))
    }

    mutating func writeUInt(_ field: Int, _ value: UInt64) {
        guard value != 0 else { return }
        writeKey(field, 0)
        writeVarint(value)
    }

    mutating func writeUIntAllowingZero(_ field: Int, _ value: UInt64) {
        writeKey(field, 0)
        writeVarint(value)
    }

    mutating func appendRaw(_ bytes: Data) {
        data.append(bytes)
    }

    mutating func writeInt64(_ field: Int, _ value: Int64) {
        guard value != 0 else { return }
        writeKey(field, 0)
        writeVarint(UInt64(bitPattern: value))
    }

    mutating func writeBool(_ field: Int, _ value: Bool) {
        guard value else { return }
        writeKey(field, 0)
        writeVarint(1)
    }

    mutating func writeString(_ field: Int, _ value: String) {
        guard !value.isEmpty else { return }
        writeBytes(field, Data(value.utf8))
    }

    mutating func writeBytes(_ field: Int, _ value: Data) {
        guard !value.isEmpty else { return }
        writeKey(field, 2)
        writeVarint(UInt64(value.count))
        data.append(value)
    }

    mutating func writeFloat(_ field: Int, _ value: Float) {
        guard value != 0 else { return }
        writeKey(field, 5)
        var bits = value.bitPattern.littleEndian
        withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
    }

    mutating func writePackedFloats(_ field: Int, _ values: [Float]) {
        guard !values.isEmpty else { return }
        var packed = Data()
        for value in values {
            var bits = value.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { packed.append(contentsOf: $0) }
        }
        writeBytes(field, packed)
    }

    mutating func writeMessage(_ field: Int, _ message: Data) {
        writeBytes(field, message)
    }
}
