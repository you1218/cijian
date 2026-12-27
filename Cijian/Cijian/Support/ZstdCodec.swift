import Foundation

enum ZstdCodec {
    static func decompress(_ data: Data, expectedSize: Int?) throws -> Data {
        if data.isEmpty { return Data() }

        let frameSize: Int = data.withUnsafeBytes { src in
            let size = ZSTD_getFrameContentSize(src.baseAddress, data.count)
            if size == ZSTD_CONTENTSIZE_ERROR || size == ZSTD_CONTENTSIZE_UNKNOWN {
                return -1
            }
            return Int(size)
        }

        let capacity = expectedSize ?? (frameSize >= 0 ? frameSize : max(data.count * 8, 64 * 1024))
        if capacity == 0 { return Data() }

        var output = Data(count: capacity)
        let written: Int = data.withUnsafeBytes { src in
            output.withUnsafeMutableBytes { dst in
                let code = ZSTD_decompress(dst.baseAddress, capacity, src.baseAddress, data.count)
                return ZSTD_isError(code) == 0 ? Int(code) : -1
            }
        }
        if written >= 0 {
            output.count = written
            return output
        }

        // Frame size was unknown or the first buffer was too small; stream it.
        return try streamDecompress(data)
    }

    private static func streamDecompress(_ data: Data) throws -> Data {
        guard let stream = ZSTD_createDStream() else {
            throw AppError.message(L10n.t("无法创建解压器", "Couldn't create a decompressor"))
        }
        defer { ZSTD_freeDStream(stream) }
        ZSTD_initDStream(stream)

        var output = Data()
        var inputOffset = 0
        let chunk = Int(ZSTD_DStreamOutSize())
        var buffer = [UInt8](repeating: 0, count: chunk)

        while inputOffset < data.count {
            var produced = 0
            let consumed: Int = data.withUnsafeBytes { src in
                var inBuf = ZSTD_inBuffer(
                    src: src.baseAddress?.advanced(by: inputOffset),
                    size: data.count - inputOffset,
                    pos: 0
                )
                produced = buffer.withUnsafeMutableBytes { dst -> Int in
                    var outBuf = ZSTD_outBuffer(dst: dst.baseAddress, size: chunk, pos: 0)
                    let result = ZSTD_decompressStream(stream, &outBuf, &inBuf)
                    if ZSTD_isError(result) != 0 {
                        return -1
                    }
                    return Int(outBuf.pos)
                }
                if produced < 0 { return -1 }
                return Int(inBuf.pos)
            }
            if consumed < 0 {
                throw AppError.message(L10n.t("解压数据失败", "Couldn't decompress data"))
            }
            if produced > 0 {
                output.append(buffer, count: produced)
            }
            if consumed == 0 && produced == 0 {
                break
            }
            inputOffset += max(consumed, 0)
        }
        return output
    }
}
