# The engine against Mudlet/android's fake game server (fake_telnet.py), started by run_engine_smoke.py: a program on
# Linux, and on iOS an app whose UIKit keeps the main thread while the engine runs on its own (EngineSmoke.h)
set(smoke_sources EngineSmoke.cpp EngineSmoke.h NullFrontend.h)
if(IOS)
    enable_language(OBJCXX)
    add_executable(engine_smoke MACOSX_BUNDLE ${smoke_sources} ios/main.mm)
    set_target_properties(engine_smoke PROPERTIES
        OUTPUT_NAME EngineSmoke
        MACOSX_BUNDLE_INFO_PLIST ${CMAKE_CURRENT_SOURCE_DIR}/ios/Info.plist.in
        MACOSX_BUNDLE_GUI_IDENTIFIER org.mudlet.engine-smoke)
    set_source_files_properties(ios/main.mm PROPERTIES COMPILE_OPTIONS -fobjc-arc)
    target_link_libraries(engine_smoke PRIVATE "-framework UIKit" "-framework Foundation")
else()
    add_executable(engine_smoke ${smoke_sources} engine_smoke_main.cpp)
endif()
# ios/main.mm includes EngineSmoke.h from the folder above it
target_include_directories(engine_smoke PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
mudlet_engine_target(engine_smoke)
