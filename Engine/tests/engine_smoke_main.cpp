#include "EngineSmoke.h"

#include <cstdio>
#include <cstdlib>
#include <string>

// usage: engine_smoke <host> <port> <config-dir> <tls-port>
int main(int argc, char* argv[])
{
    if (argc != 5) {
        std::fprintf(stderr, "usage: %s <host> <port> <config-dir> <tls-port>\n", argv[0]);
        return 2;
    }
    return runEngineSmoke(argv[1], std::atoi(argv[2]), std::atoi(argv[4]), argv[3], [](const std::string& line) {
        std::printf("%s\n", line.c_str());
        std::fflush(stdout);
    });
}
