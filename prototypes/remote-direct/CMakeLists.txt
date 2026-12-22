# A prototype kept for docs/remote-direct.md, never to be merged. libdatachannel 0.25.0's source, with its submodules
# plog, usrsctp and libjuice, in LIBDATACHANNEL_SOURCE_DIR:
#   cmake -S . -B build -G Ninja -DLIBDATACHANNEL_SOURCE_DIR=<source> && ninja -C build direct
#   openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout key.pem -out cert.pem -subj /CN=pc -days 2
cmake_minimum_required(VERSION 3.25)
project(remote_direct C CXX)
set(CMAKE_CXX_STANDARD 20)
find_package(OpenSSL 3 REQUIRED)
set(BUILD_SHARED_LIBS OFF)
set(NO_MEDIA ON)
set(NO_WEBSOCKET ON)
set(NO_EXAMPLES ON)
set(NO_TESTS ON)
add_subdirectory(${LIBDATACHANNEL_SOURCE_DIR} libdatachannel EXCLUDE_FROM_ALL)
add_executable(direct direct.cpp)
target_link_libraries(direct LibDataChannel::LibDataChannelStatic OpenSSL::Crypto)
