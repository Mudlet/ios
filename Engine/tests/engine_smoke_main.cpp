#include "EngineSmoke.h"

#include <cstdio>
#include <cstdlib>
#include <string>

// usage: engine_smoke <host> <port> <config-dir>
int main(int argc, char* argv[])
{
    if (argc != 4) {
        std::fprintf(stderr, "usage: %s <host> <port> <config-dir>\n", argv[0]);
        return 2;
    }
    return runEngineSmoke(argv[1], std::atoi(argv[2]), argv[3], [](const std::string& line) {
        std::printf("%s\n", line.c_str());
        std::fflush(stdout);
    });
}
