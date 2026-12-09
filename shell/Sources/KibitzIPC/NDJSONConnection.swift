import Foundation

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public final class NDJSONConnection {
    private let fd: Int32
    private var buffer: [UInt8] = []

    public init(fileDescriptor: Int32) {
        self.fd = fileDescriptor
    }

    public func send(_ object: [String: Any]) throws {
        var line = try JSONSerialization.data(withJSONObject: object)
        line.append(0x0A)
        try line.withUnsafeBytes { raw in
            var remaining = raw.count
            var ptr = raw.baseAddress!
            while remaining > 0 {
                let written = write(fd, ptr, remaining)
                if written <= 0 {
                    throw ConnectionClosed()
                }
                ptr += written
                remaining -= written
            }
        }
    }

    public func receive() throws -> [String: Any] {
        while true {
            if let newlineIndex = buffer.firstIndex(of: 0x0A) {
                let lineBytes = Array(buffer[..<newlineIndex])
                buffer.removeSubrange(...newlineIndex)
                let data = Data(lineBytes)
                let object = try JSONSerialization.jsonObject(with: data)
                guard let dict = object as? [String: Any] else {
                    throw ConnectionClosed()
                }
                return dict
            }
            var chunk = [UInt8](repeating: 0, count: 4096)
            let n = read(fd, &chunk, chunk.count)
            if n <= 0 {
                throw ConnectionClosed()
            }
            buffer.append(contentsOf: chunk[0..<n])
        }
    }
}
