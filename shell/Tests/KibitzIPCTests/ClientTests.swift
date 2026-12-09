import Foundation
import Testing

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

@testable import KibitzIPC

private final class ReceivedLineBox {
    var line: String?
}

@Test func clientConnectsToAListeningUnixSocketAndSendsARealMessage() throws {
    let path = NSTemporaryDirectory() + "kibitz-test-\(UUID().uuidString).sock"
    defer { unlink(path) }

    // A raw POSIX listening socket standing in for the Brain's BrainServer.
    let serverFd = socket(AF_UNIX, SOCK_STREAM, 0)
    #expect(serverFd >= 0)
    defer { close(serverFd) }

    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
        ptr.withMemoryRebound(to: CChar.self, capacity: 104) { cptr in
            _ = path.withCString { strncpy(cptr, $0, 103) }
        }
    }
    let addrLen = socklen_t(MemoryLayout<sockaddr_un>.size)
    let bindResult = withUnsafePointer(to: &addr) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(serverFd, $0, addrLen) }
    }
    #expect(bindResult == 0)
    #expect(listen(serverFd, 1) == 0)

    let box = ReceivedLineBox()
    let semaphore = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
        let acceptedFd = accept(serverFd, nil, nil)
        var buf = [UInt8](repeating: 0, count: 4096)
        let n = read(acceptedFd, &buf, buf.count)
        box.line = String(decoding: buf[0..<max(n, 0)], as: UTF8.self)
        close(acceptedFd)
        semaphore.signal()
    }

    let connection = try Client.connect(path: path)
    try connection.send(["type": "ping"])

    semaphore.wait()
    let data = box.line!.data(using: .utf8)!
    let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    #expect(obj["type"] as? String == "ping")
}

@Test func connectThrowsRatherThanSilentlyTruncatingAnOverlongPath() throws {
    let overlongPath = "/tmp/" + String(repeating: "a", count: 200) + ".sock"

    #expect(throws: SocketPathTooLong.self) {
        try Client.connect(path: overlongPath)
    }
}
