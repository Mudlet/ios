cmake_minimum_required(VERSION 3.22)
project(mudlet_ios_engine LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Network)
find_package(ZLIB REQUIRED)
qt_standard_project_setup()

# The folder scripts/build-libmudlet.sh staged libmudlet in for iOS, or, on Linux, a Mudlet build tree that Mudlet/android's
# scripts/build-libmudlet-desktop.sh made: either has libmudlet.cmake, which defines libmudlet::headless
set(LIBMUDLET_DIR "" CACHE PATH "Folder with libmudlet.cmake")
if(NOT EXISTS "${LIBMUDLET_DIR}/libmudlet.cmake")
    message(FATAL_ERROR "Set LIBMUDLET_DIR to a folder with libmudlet.cmake (scripts/build-libmudlet.sh's <out>)")
endif()
include("${LIBMUDLET_DIR}/libmudlet.cmake")

# IEngine, IFrontend, IEngineControl and IEngineHost: what the engine host and the app say to each other, as on Android
add_library(engine_api INTERFACE)
target_include_directories(engine_api INTERFACE ${CMAKE_CURRENT_SOURCE_DIR}/api)

# libmudlet behind those, on a thread of its own
qt_add_library(mudlet_enginehost STATIC
    host/EngineThread.cpp host/EngineThread.h
    host/MapPng.cpp host/MapPng.h
    host/MudletEngine.cpp host/MudletEngine.h
    host/MudletProfile.cpp host/MudletProfile.h
    host/NullFrontend.h
    host/ProfileStore.cpp host/ProfileStore.h
    host/SessionStore.cpp host/SessionStore.h)
target_include_directories(mudlet_enginehost PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/host)
target_link_libraries(mudlet_enginehost PUBLIC engine_api libmudlet::headless Qt6::Core Qt6::Gui Qt6::Network ZLIB::ZLIB)
if(IOS)
    # The plugins EngineThread's Q_IMPORT_PLUGINs name; nothing else of Qt's platforms is linked (mudlet_engine_target
    # below)
    find_package(Qt6 REQUIRED COMPONENTS Multimedia TextToSpeech Svg)
    target_link_libraries(mudlet_enginehost PUBLIC Qt6::QOffscreenIntegrationPlugin Qt6::QSecureTransportBackendPlugin
        Qt6::QDarwinMediaPlugin Qt6::QTextToSpeechDarwinPlugin Qt6::QJpegPlugin Qt6::QGifPlugin Qt6::QSvgPlugin)
endif()

# The engine as the Swift app reaches it (bridge/MudletBridge.h): its public face is that header alone, so what links
# it sees neither Qt's headers nor the engine host's, and a Qt type in the header fails the build of what includes it
add_library(mudlet_bridge STATIC bridge/MudletBridge.cpp bridge/MudletBridge.h)
target_include_directories(mudlet_bridge PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/bridge)
target_link_libraries(mudlet_bridge PRIVATE mudlet_enginehost)

# A program linking the engine. On iOS, Qt's CMake would link its iOS platform, which takes the program's main()
# for UIApplicationMain (Qt6::EntryPointPrivate's -e _qt_main_wrapper), and its other default plugins: the engine
# uses the offscreen platform alone, and the program keeps its own main().
function(mudlet_engine_target target)
    target_link_libraries(${target} PRIVATE mudlet_bridge)
    if(IOS)
        set_target_properties(${target} PROPERTIES qt_no_entrypoint ON QT_DEFAULT_PLUGINS 0)
    elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        # As Mudlet links its runner: a distribution's qt6keychain needs Qt6DBus but has no search path; unlike a
        # RUNPATH, an RPATH finds it beside our Qt
        target_link_options(${target} PRIVATE "LINKER:--disable-new-dtags")
    endif()
endfunction()

# The Swift side of the bridge (Swift/Sources/MudletEngine: LiveEngineControl, MudletCore's IEngineControl over the
# engine) and its smoke test, with MudletCore's sources built here too: on Linux this is the quick way to run the
# Swift app's engine; Xcode builds it for the app
option(MUDLET_ENGINE_SWIFT "Build the Swift side of the bridge and its test" OFF)
if(MUDLET_ENGINE_SWIFT)
    enable_language(Swift)
    set(CMAKE_Swift_LANGUAGE_VERSION 6)
    set(core_sources_dir ${CMAKE_CURRENT_SOURCE_DIR}/../Packages/MudletCore/Sources)
    foreach(module MudletCore MudletCoreTesting)
        file(GLOB_RECURSE sources CONFIGURE_DEPENDS ${core_sources_dir}/${module}/*.swift)
        add_library(${module} STATIC ${sources})
        set_target_properties(${module} PROPERTIES Swift_MODULE_NAME ${module} AUTOMOC OFF)
        target_include_directories(${module} INTERFACE ${CMAKE_CURRENT_BINARY_DIR})
    endforeach()
    target_link_libraries(MudletCoreTesting PUBLIC MudletCore)

    file(GLOB engine_swift_sources CONFIGURE_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/Swift/Sources/MudletEngine/*.swift)
    add_library(MudletEngine STATIC ${engine_swift_sources})
    set_target_properties(MudletEngine PROPERTIES Swift_MODULE_NAME MudletEngine AUTOMOC OFF)
    # bridge/ has the module map that makes MudletBridge.h the Swift module MudletBridge. PUBLIC: what imports
    # MudletEngine needs C++ interoperability too, as its module records the C++ modules it was built with, though it
    # imports them internally
    target_compile_options(MudletEngine PUBLIC "$<$<COMPILE_LANGUAGE:Swift>:-cxx-interoperability-mode=default>")
    target_include_directories(MudletEngine PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/bridge ${CMAKE_CURRENT_BINARY_DIR})
    target_link_libraries(MudletEngine PUBLIC MudletCore mudlet_bridge)

    add_executable(LiveEngineSmoke Swift/Tests/LiveEngineSmoke/main.swift
        Swift/Tests/MudletEngineTests/LiveEngineSmoke.swift)
    set_target_properties(LiveEngineSmoke PROPERTIES AUTOMOC OFF)
    target_link_libraries(LiveEngineSmoke PRIVATE MudletEngine MudletCoreTesting)
    mudlet_engine_target(LiveEngineSmoke)
endif()

option(MUDLET_ENGINE_TESTS "Build the engine's tests" ON)
if(MUDLET_ENGINE_TESTS)
    add_subdirectory(tests)
endif()
