import Foundation

enum ZipReader {
    struct Entry {
        var name: String
        var data: Data
    }

    static func entries(in zip: Data) throws -> [Entry] {
        if let central = try? entriesFromCentralDirectory(zip), !central.isEmpty {
            return central
        }
        return try entriesFromLocalHeaders(zip)
    }

    private static func entriesFromCentralDirectory(_ zip: Data) throws -> [Entry] {
        guard let eocd = findEOCD(zip) else {
            throw AppError.message(L10n.t("压缩包不完整", "The archive is incomplete"))
        }
        let count = Int(readUInt16(zip, eocd + 10))
        var offset = Int(readUInt32(zip, eocd + 16))
        var entries: [Entry] = []
        for _ in 0..<count {
            guard offset + 46 <= zip.count, readUInt32(zip, offset) == 0x02014b50 else {
                throw AppError.message(L10n.t("压缩包目录无法读取", "Couldn't read the archive directory"))
            }
            let method = readUInt16(zip, offset + 10)
            let compressedSize = Int(readUInt32(zip, offset + 20))
            let uncompressedSize = Int(readUInt32(zip, offset + 24))
            let nameLength = Int(readUInt16(zip, offset + 28))
            let extraLength = Int(readUInt16(zip, offset + 30))
            let commentLength = Int(readUInt16(zip, offset + 32))
            let localOffset = Int(readUInt32(zip, offset + 42))
            let nameStart = offset + 46
            guard nameStart + nameLength <= zip.count else {
                throw AppError.message(L10n.t("压缩包不完整", "The archive is incomplete"))
            }
            let name = String(data: zip.subdata(in: nameStart..<(nameStart + nameLength)), encoding: .utf8) ?? ""
            if !name.hasSuffix("/") {
                entries.append(try inflateEntry(zip, localOffset: localOffset, method: method, compressedSize: compressedSize, uncompressedSize: uncompressedSize, name: name))
            }
            offset = nameStart + nameLength + extraLength + commentLength
        }
        return entries
    }

    private static func entriesFromLocalHeaders(_ zip: Data) throws -> [Entry] {
        var entries: [Entry] = []
        var offset = 0
        while offset + 30 <= zip.count {
            let signature = readUInt32(zip, offset)
            if signature != 0x04034b50 { break }
            let method = readUInt16(zip, offset + 8)
            let compressedSize = Int(readUInt32(zip, offset + 18))
            let uncompressedSize = Int(readUInt32(zip, offset + 22))
            let nameLength = Int(readUInt16(zip, offset + 26))
            let extraLength = Int(readUInt16(zip, offset + 28))
            let nameStart = offset + 30
            let dataStart = nameStart + nameLength + extraLength
            guard dataStart + compressedSize <= zip.count else {
                throw AppError.message(L10n.t("压缩包不完整", "The archive is incomplete"))
            }
            let name = String(data: zip.subdata(in: nameStart..<(nameStart + nameLength)), encoding: .utf8) ?? ""
            let payload = zip.subdata(in: dataStart..<(dataStart + compressedSize))
            if !name.hasSuffix("/") {
                entries.append(Entry(name: name, data: try decodePayload(payload, method: method, uncompressedSize: uncompressedSize)))
            }
            offset = dataStart + compressedSize
        }
        return entries
    }

    private static func inflateEntry(
        _ zip: Data,
        localOffset: Int,
        method: UInt16,
        compressedSize: Int,
        uncompressedSize: Int,
        name: String
    ) throws -> Entry {
        guard localOffset + 30 <= zip.count, readUInt32(zip, localOffset) == 0x04034b50 else {
            throw AppError.message(L10n.t("压缩包不完整", "The archive is incomplete"))
        }
        let nameLength = Int(readUInt16(zip, localOffset + 26))
        let extraLength = Int(readUInt16(zip, localOffset + 28))
        let dataStart = localOffset + 30 + nameLength + extraLength
        guard dataStart + compressedSize <= zip.count else {
            throw AppError.message(L10n.t("压缩包不完整", "The archive is incomplete"))
        }
        let payload = zip.subdata(in: dataStart..<(dataStart + compressedSize))
        return Entry(name: name, data: try decodePayload(payload, method: method, uncompressedSize: uncompressedSize))
    }

    private static func decodePayload(_ payload: Data, method: UInt16, uncompressedSize: Int) throws -> Data {
        if method == 0 { return payload }
        if method == 8 { return try inflateRaw(payload, expected: uncompressedSize) }
        throw AppError.message(L10n.t("不支持的压缩方式", "Unsupported compression"))
    }

    private static func findEOCD(_ zip: Data) -> Int? {
        let minimum = 22
        guard zip.count >= minimum else { return nil }
        let start = max(0, zip.count - 22 - 65_535)
        var offset = zip.count - minimum
        while offset >= start {
            if readUInt32(zip, offset) == 0x06054b50 { return offset }
            offset -= 1
        }
        return nil
    }

    private static func inflateRaw(_ data: Data, expected: Int) throws -> Data {
        var stream = z_stream()
        var status = inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard status == Z_OK else { throw AppError.message(L10n.t("无法解压文件", "Couldn't decompress the file")) }
        defer { inflateEnd(&stream) }

        var output = Data(count: max(expected, data.count * 2, 1024))
        var result = Data()
        try data.withUnsafeBytes { src in
            stream.next_in = UnsafeMutablePointer(mutating: src.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(data.count)
            while true {
                let written: Int = output.withUnsafeMutableBytes { dst in
                    stream.next_out = dst.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(dst.count)
                    status = inflate(&stream, Z_NO_FLUSH)
                    return dst.count - Int(stream.avail_out)
                }
                if written > 0 {
                    result.append(output.prefix(written))
                }
                if status == Z_STREAM_END { break }
                if status != Z_OK {
                    throw AppError.message(L10n.t("文件解压失败", "File decompression failed"))
                }
            }
        }
        return result
    }

    fileprivate static func readUInt16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
    }

    fileprivate static func readUInt32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset])
            | UInt32(data[offset + 1]) << 8
            | UInt32(data[offset + 2]) << 16
            | UInt32(data[offset + 3]) << 24
    }
}

enum ZipWriter {
    static func archive(_ files: [(name: String, data: Data)]) -> Data {
        var local = Data()
        var central = Data()
        var offset = 0
        for file in files {
            let nameData = Data(file.name.utf8)
            let crc = crc32(file.data)
            var header = Data()
            appendUInt32(&header, 0x04034b50)
            appendUInt16(&header, 20)
            appendUInt16(&header, 0)
            appendUInt16(&header, 0)
            appendUInt16(&header, 0)
            appendUInt16(&header, 0)
            appendUInt32(&header, crc)
            appendUInt32(&header, UInt32(file.data.count))
            appendUInt32(&header, UInt32(file.data.count))
            appendUInt16(&header, UInt16(nameData.count))
            appendUInt16(&header, 0)
            header.append(nameData)
            header.append(file.data)
            local.append(header)

            var directory = Data()
            appendUInt32(&directory, 0x02014b50)
            appendUInt16(&directory, 20)
            appendUInt16(&directory, 20)
            appendUInt16(&directory, 0)
            appendUInt16(&directory, 0)
            appendUInt16(&directory, 0)
            appendUInt16(&directory, 0)
            appendUInt32(&directory, crc)
            appendUInt32(&directory, UInt32(file.data.count))
            appendUInt32(&directory, UInt32(file.data.count))
            appendUInt16(&directory, UInt16(nameData.count))
            appendUInt16(&directory, 0)
            appendUInt16(&directory, 0)
            appendUInt16(&directory, 0)
            appendUInt16(&directory, 0)
            appendUInt32(&directory, 0)
            appendUInt32(&directory, UInt32(offset))
            directory.append(nameData)
            central.append(directory)
            offset += header.count
        }
        var eocd = Data()
        appendUInt32(&eocd, 0x06054b50)
        appendUInt16(&eocd, 0)
        appendUInt16(&eocd, 0)
        appendUInt16(&eocd, UInt16(files.count))
        appendUInt16(&eocd, UInt16(files.count))
        appendUInt32(&eocd, UInt32(central.count))
        appendUInt32(&eocd, UInt32(local.count))
        appendUInt16(&eocd, 0)
        local.append(central)
        local.append(eocd)
        return local
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffffffff
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xedb88320 : crc >> 1
            }
        }
        return crc ^ 0xffffffff
    }

    private static func appendUInt16(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(value & 0xff))
        data.append(UInt8(value >> 8))
    }

    private static func appendUInt32(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xff))
        data.append(UInt8((value >> 8) & 0xff))
        data.append(UInt8((value >> 16) & 0xff))
        data.append(UInt8(value >> 24))
    }
}
