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

@Test func concurrentSendsFromMultipleThreadsNeverInterleaveIntoACorruptFrame() throws {
    var fds: [Int32] = [0, 0]
    let result = socketpair(AF_UNIX, SOCK_STREAM, 0, &fds)
    #expect(result == 0)
    defer { close(fds[0]); close(fds[1]) }

    let writer = NDJSONConnection(fileDescriptor: fds[0])
    let reader = NDJSONConnection(fileDescriptor: fds[1])

    // Each payload is large (~300 KB, roughly a real glance image's size --
    // see `kibitz_brain.ipc`'s "image_bytes=213786" log line) so `send`'s
    // `write()` loop is forced to split a single message across multiple
    // syscalls (a socket's send buffer is far smaller than this). That's
    // the real-world condition `send` needs locking for: mirrors the
    // unified Shell app's actual shape (ticket #16) of a `GlanceScheduler`
    // sending large glance images from the main actor concurrently with a
    // `VoiceSession` sending small transcripts from its own serial queue,
    // both over one shared `NDJSONConnection`. Reading is deliberately
    // deferred until after every send is dispatched, so the socket's
    // buffer backs up and the race window is as wide as possible.
    let messagesPerThread = 3
    let messageCount = messagesPerThread * 2
    let largeValue = String(repeating: "x", count: 300_000)

    // The reader must drain concurrently with the writers (not after
    // `group.wait()`), or a 300 KB message would fill the socket's send
    // buffer and deadlock both writer threads against nothing ever
    // reading. A dedicated reader thread, collecting into a lock-guarded
    // array, lets both sides run at once.
    let receivedLock = NSLock()
    var received: [[String: Any]] = []
    let readerGroup = DispatchGroup()
    readerGroup.enter()
    DispatchQueue.global().async {
        for _ in 0..<messageCount {
            // swiftlint:disable:next force_try
            let message = try! reader.receive()
            receivedLock.lock()
            received.append(message)
            receivedLock.unlock()
        }
        readerGroup.leave()
    }

    let writerGroup = DispatchGroup()
    for threadIndex in 0..<2 {
        DispatchQueue.global().async(group: writerGroup) {
            for messageIndex in 0..<messagesPerThread {
                // swiftlint:disable:next force_try
                try! writer.send(["thread": threadIndex, "n": messageIndex, "payload": largeValue])
            }
        }
    }
    writerGroup.wait()
    readerGroup.wait()

    // Every received frame must be a complete, correctly-parsed JSON
    // object with all three expected keys and the full-length payload --
    // concurrent, unsynchronized writes to the same file descriptor could
    // otherwise interleave two frames' bytes into one corrupt line that
    // either fails to parse at all or parses into a truncated/merged
    // dictionary, rather than throwing.
    #expect(received.count == messageCount)
    for message in received {
        #expect(message["thread"] != nil)
        #expect(message["n"] != nil)
        #expect((message["payload"] as? String)?.count == largeValue.count)
    }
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
