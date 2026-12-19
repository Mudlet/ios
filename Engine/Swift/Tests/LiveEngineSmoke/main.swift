// LiveEngineSmoke as a program, for Linux, where Engine/CMakeLists.txt builds it with MUDLET_ENGINE_SWIFT:
// usage: LiveEngineSmoke <host> <port> <config-dir> [<tls-port> <sound-port>]; Engine/tests/run_engine_smoke.py runs
// it, passing the TLS and sound ports EngineSmoke takes, which this leaves alone.

import Foundation

let arguments = CommandLine.arguments
guard [4, 5, 6].contains(arguments.count), let port = Int(arguments[2]) else {
    print("usage: LiveEngineSmoke <host> <port> <config-dir> [<tls-port> <sound-port>]")
    exit(2)
}

let failures = MainActor.assumeIsolated {
    runLiveEngineSmoke(host: arguments[1], port: port, configDir: arguments[3]) { line in
        // Flushed at each line, as a pipe would otherwise hold the report until the end
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }
}
print(failures == 0 ? "engine smoke test passed" : "engine smoke test FAILED")
exit(failures == 0 ? 0 : 1)
