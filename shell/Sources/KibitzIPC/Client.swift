import Foundation

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public struct SocketPathTooLong: Error {
    public let path: String
}

public enum Client {
    /// `sun_path` is 104 bytes on Darwin/Linux; the last byte must stay 0 for
    /// null-termination, so the path (in UTF-8 bytes) must fit in 103.
    private static let maxSocketPathBytes = 103

    public static func connect(path: String) throws -> NDJSONConnection {
        guard path.utf8.count <= maxSocketPathBytes else {
            throw SocketPathTooLong(path: path)
        }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw ConnectionClosed()
        }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: 104) { cptr in
                _ = path.withCString { strncpy(cptr, $0, maxSocketPathBytes) }
            }
        }
        let addrLen = socklen_t(MemoryLayout<sockaddr_un>.size)
        let result = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPtr in
                #if canImport(Darwin)
                Darwin.connect(fd, sockaddrPtr, addrLen)
                #else
                Glibc.connect(fd, sockaddrPtr, addrLen)
                #endif
            }
        }
        guard result == 0 else {
            close(fd)
            throw ConnectionClosed()
        }

        return NDJSONConnection(fileDescriptor: fd)
    }
}
