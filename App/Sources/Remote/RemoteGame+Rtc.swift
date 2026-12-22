#if DEBUG
    import MudletCore
    import MudletRtc

    // Debug builds only: in a release one MudletRtc is empty, and OpenSSL with it (docs/release.md, "Export compliance")
    extension RemoteGame {
        /// Over WebRTC, through the introducing server the pairing names.
        convenience init(passwords: PasswordStore, settings: AppSettings, ready: @escaping () -> Bool) {
            let play = RemotePlay(passwords: passwords) {
                IntroducedWayIn(pairing: $0, introducer: WebSocketIntroducer())
            }
            self.init(play: play, settings: settings, ready: ready)
        }
    }
#endif
