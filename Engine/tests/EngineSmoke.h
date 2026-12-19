#pragma once

#include <functional>
#include <string>

// Starts the engine on its own thread (EngineThread), opens a profile against the fake game at host:port, checks the
// game's coloured banner arrives as lines with their colours, on Qt's thread, sends "echo smoke" and waits for the game's
// answer, has the game send a looped Ogg Vorbis sound from host:soundPort and checks it plays through to its end;
// then opens a second profile over TLS to host:tlsPort, whose certificate is self-signed, and checks the engine
// refuses it with Mudlet's reasons; then stops the engine. Blocks the calling thread, which must not be the engine's,
// throughout. configDir is where the engine keeps its profiles and session. Returns 0 when every check passed, else 1;
// says each on report.
int runEngineSmoke(const std::string& host, int port, int tlsPort, int soundPort, const std::string& configDir,
                   const std::function<void(const std::string&)>& report);
