import Foundation
import KibitzIPC

let defaultSocketPath = NSHomeDirectory() + "/.kibitz/run/kibitz.sock"
let socketPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : defaultSocketPath

func connectWithRetry(path: String, maxAttempts: Int = 20) -> NDJSONConnection {
    var attempt = 0
    while true {
        attempt += 1
        if let connection = try? Client.connect(path: path) {
            return connection
        }
        if attempt >= maxAttempts {
            print("kibitz-shell: could not reach Brain at \(path) after \(maxAttempts) attempts")
            exit(1)
        }
        Thread.sleep(forTimeInterval: 0.25)
    }
}

print("kibitz-shell: connecting to \(socketPath)")
let connection = connectWithRetry(path: socketPath)

do {
    try connection.send(["type": "ping"])
    let reply = try connection.receive()
    print("kibitz-shell: received \(reply)")
} catch is ConnectionClosed {
    print("kibitz-shell: Brain disconnected before replying")
    exit(1)
} catch {
    print("kibitz-shell: communication with Brain failed: \(error)")
    exit(1)
}
