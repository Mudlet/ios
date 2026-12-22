# libdatachannel as the app uses it, its data channels alone, for iOS and for the package's Linux tests, which play
# against the fake PC built here too. Scripts/build.sh fetches the sources and runs this.
cmake_minimum_required(VERSION 3.25)
project(mudletrtc LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

set(LIBDATACHANNEL_SOURCE_DIR "" CACHE PATH "libdatachannel's source, as Scripts/build.sh fetches it")
option(MUDLETRTC_FAKE_PC "Build the fake PC the tests connect to, and WebSockets, which it introduces the two over" OFF)

find_package(OpenSSL 3.0 REQUIRED)

# Normal variables in a block, so that libdatachannel's options stay its own
block(SCOPE_FOR VARIABLES)
  set(BUILD_SHARED_LIBS OFF)
  # Data channels only: no media, so no libsrtp
  set(NO_MEDIA ON)
  set(NO_EXAMPLES ON)
  set(NO_TESTS ON)
  if(NOT MUDLETRTC_FAKE_PC)
    # The app's WebSockets are URLSession's, which trusts the authorities iOS does
    set(NO_WEBSOCKET ON)
  endif()
  add_subdirectory(${LIBDATACHANNEL_SOURCE_DIR} libdatachannel EXCLUDE_FROM_ALL)
endblock()

if(MUDLETRTC_FAKE_PC)
  # Mudlet/android's native/rtc/tests/FakeRemotePc.cpp, copied unchanged
  add_executable(fake-remote-pc FakeRemotePc.cpp)
  target_link_libraries(fake-remote-pc PRIVATE LibDataChannel::LibDataChannelStatic OpenSSL::Crypto)
endif()
