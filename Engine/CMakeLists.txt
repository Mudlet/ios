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
    host/ProfileStore.cpp host/ProfileStore.h
    host/SessionStore.cpp host/SessionStore.h)
target_include_directories(mudlet_enginehost PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/host)
target_link_libraries(mudlet_enginehost PUBLIC engine_api libmudlet::headless Qt6::Core Qt6::Gui Qt6::Network ZLIB::ZLIB)
if(IOS)
    # EngineThread's Q_IMPORT_PLUGIN names it; nothing else of Qt's platforms is linked (mudlet_engine_target below)
    target_link_libraries(mudlet_enginehost PUBLIC Qt6::QOffscreenIntegrationPlugin)
endif()

# A program linking the engine. On iOS, Qt's CMake would link its iOS platform, which takes the program's main()
# for UIApplicationMain (Qt6::EntryPointPrivate's -e _qt_main_wrapper), and its other default plugins: the engine
# uses the offscreen platform alone, and the program keeps its own main().
function(mudlet_engine_target target)
    target_link_libraries(${target} PRIVATE mudlet_enginehost)
    if(IOS)
        set_target_properties(${target} PROPERTIES qt_no_entrypoint ON QT_DEFAULT_PLUGINS 0)
    elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        # As Mudlet links its runner: a distribution's qt6keychain needs Qt6DBus but has no search path; unlike a
        # RUNPATH, an RPATH finds it beside our Qt
        target_link_options(${target} PRIVATE "LINKER:--disable-new-dtags")
    endif()
endfunction()

option(MUDLET_ENGINE_TESTS "Build the engine's tests" ON)
if(MUDLET_ENGINE_TESTS)
    add_subdirectory(tests)
endif()
