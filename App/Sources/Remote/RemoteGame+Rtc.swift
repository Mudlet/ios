#if REMOTE_PLAY
    import MudletCore
    import MudletRtc

    // In a release MudletRtc is empty, so that no OpenSSL is in it (docs/release.md, "Export compliance")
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
