# The engine, through the bridge the Swift app uses, against Mudlet/android's fake game server (fake_telnet.py), started
# by run_engine_smoke.py: a program on Linux, and on iOS an app whose UIKit keeps the main thread while the engine runs
# on its own (EngineSmoke.h)
set(smoke_sources EngineSmoke.cpp EngineSmoke.h)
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

# The engine's restore of the session after a kill, and none after an orderly stop, through the bridge
# (run_engine_restore.py runs it three times): a program of this machine, as the simulator's runner launches an app
# once
if(NOT IOS)
    add_executable(engine_restore engine_restore_main.cpp)
    mudlet_engine_target(engine_restore)
endif()

# Probe, not for merging
if(NOT IOS)
    add_executable(engine_load_probe engine_load_probe_main.cpp)
    mudlet_engine_target(engine_load_probe)
endif()
