import Foundation
import KibitzIPC

let socketPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : Client.defaultSocketPath

print("kibitz-shell: connecting to \(socketPath)")
guard let connection = Client.connectWithRetry(path: socketPath) else {
    print("kibitz-shell: could not reach Brain at \(socketPath)")
    exit(1)
}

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
