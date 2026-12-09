import Foundation
import Testing

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

@testable import KibitzIPC

@Test func sendWritesASingleNewlineDelimitedJSONFrame() throws {
    var fds: [Int32] = [0, 0]
    let result = socketpair(AF_UNIX, SOCK_STREAM, 0, &fds)
    #expect(result == 0)
    defer { close(fds[0]); close(fds[1]) }

    let conn = NDJSONConnection(fileDescriptor: fds[0])
    try conn.send(["type": "ping"])

    var buf = [UInt8](repeating: 0, count: 4096)
    let n = read(fds[1], &buf, buf.count)
    let raw = String(decoding: buf[0..<n], as: UTF8.self)

    #expect(raw.hasSuffix("\n"))
    #expect(raw.filter { $0 == "\n" }.count == 1)

    let data = raw.data(using: .utf8)!
    let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    #expect(obj["type"] as? String == "ping")
}

@Test func receiveParsesOneNDJSONFrameIntoADictionary() throws {
    var fds: [Int32] = [0, 0]
    let result = socketpair(AF_UNIX, SOCK_STREAM, 0, &fds)
    #expect(result == 0)
    defer { close(fds[0]); close(fds[1]) }

    let conn = NDJSONConnection(fileDescriptor: fds[0])
    let line = "{\"type\": \"pong\"}\n"
    _ = line.withCString { write(fds[1], $0, strlen($0)) }

    let obj = try conn.receive()
    #expect(obj["type"] as? String == "pong")
}

@Test func receiveThrowsConnectionClosedWhenPeerCloses() throws {
    var fds: [Int32] = [0, 0]
    let result = socketpair(AF_UNIX, SOCK_STREAM, 0, &fds)
    #expect(result == 0)
    defer { close(fds[0]) }

    close(fds[1]) // peer closes its end
    let conn = NDJSONConnection(fileDescriptor: fds[0])

    #expect(throws: ConnectionClosed.self) {
        try conn.receive()
    }
}
