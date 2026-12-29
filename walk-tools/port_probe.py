
f='App/Sources/MudletApp.swift'; s=open(f).read()
a='''        _background = State(initialValue: background)
'''
assert s.count(a)==1
s=s.replace(a,a+'''        #if DEBUG
            let port = UserDefaults.standard.integer(forKey: "walkPort")
            if port > 0 {
                Task { @MainActor in
                    while !engine.running { try? await Task.sleep(for: .milliseconds(200)) }
                    try? engine.save(Profile(name: "Evening", host: "127.0.0.1", port: port), password: nil)
                }
            }
        #endif
''')
open(f,'w').write(s)
