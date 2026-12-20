# Sourced by the engine's build scripts: the iOS SDK, architecture and deployment target for IOS_PLATFORM, which is
# "device" (the default) or "simulator", and for the simulator IOS_SIMULATOR_ARCH, x86_64 (the default) or arm64.
#
# Qt for iOS 6.12.0 is built for arm64 devices and the x86_64 simulator only: an arm64 simulator build needs QT_IOS to
# be a Qt built from source by scripts/build-qt-ios-simulator.sh. Its objects are built for iOS 18.0 (their
# LC_BUILD_VERSION minos), so nothing linking them can deploy lower.
# shellcheck shell=bash

ios_platform=${IOS_PLATFORM:-device}
ios_deployment_target=18.0
case $ios_platform in
    device)
        ios_sdk=iphoneos
        ios_arch=arm64
        ;;
    simulator)
        ios_sdk=iphonesimulator
        ios_arch=${IOS_SIMULATOR_ARCH:-x86_64}
        case $ios_arch in
            x86_64 | arm64) ;;
            *)
                echo "IOS_SIMULATOR_ARCH must be x86_64 or arm64, not $ios_arch" >&2
                exit 2
                ;;
        esac
        ;;
    *)
        echo "IOS_PLATFORM must be device or simulator, not $ios_platform" >&2
        exit 2
        ;;
esac
# shellcheck disable=SC2034 # read by the scripts that source this
ios_cmake_args=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$ios_sdk" -DCMAKE_OSX_ARCHITECTURES="$ios_arch"
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$ios_deployment_target")
