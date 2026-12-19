import Foundation
import MudletCore
import Testing

@testable import Mudlet

struct ProxyFormTests {
    @Test func whatMudletHoldsFillsTheFormAndReadsBackTheSame() {
        let held = Proxy(use: true, host: "proxy.example", port: 1080, user: "ann")
        let form = ProxyForm(held)
        #expect(form.port == "1080")
        #expect(form.proxy == held)
        #expect(ProxyForm(Proxy()).port.isEmpty)
        #expect(ProxyForm(Proxy()).proxy == Proxy())
    }

    @Test func theHostAndUserAreTrimmed() {
        var form = ProxyForm()
        form.use = true
        form.host = " proxy.example "
        form.port = " 1080 "
        form.user = " ann "
        #expect(form.proxy == Proxy(use: true, host: "proxy.example", port: 1080, user: "ann"))
    }

    @Test func aProxySwitchedOnNeedsAHostAndAPort() {
        var form = ProxyForm()
        form.use = true
        #expect(form.hostMissing)
        #expect(form.portWrong)
        #expect(form.proxy == nil)
        form.host = "proxy.example"
        #expect(form.proxy == nil)
        form.port = "1080"
        #expect(form.proxy != nil)
    }

    @Test func aProxySwitchedOffMayHaveNoneButNoWrongPort() {
        var form = ProxyForm()
        #expect(!form.hostMissing)
        #expect(!form.portWrong)
        for wrong in ["0", "65536", "-1", "port"] {
            form.port = wrong
            #expect(form.portWrong, "\(wrong)")
            #expect(form.proxy == nil, "\(wrong)")
        }
    }

    @Test func aProxyMudletHoldsThatTheFormWouldRefuseIsNoEdit() {
        let held = Proxy(use: true, host: "", port: 0, user: "")
        var form = ProxyForm(held)
        #expect(form.proxy == nil)
        #expect(!form.differs(from: held))
        form.host = "proxy.example"
        #expect(form.differs(from: held))
    }

    @Test func aPortInTheLocalesDigitsIsRead() {
        let arabic = Locale(identifier: "ar-EG")
        #expect(ProxyForm.port("\u{0661}\u{0660}\u{0668}\u{0660}", locale: arabic) == 1080)
        #expect(ProxyForm.port("1080", locale: arabic) == 1080)
        #expect(ProxyForm.port("\u{0660}", locale: arabic) == nil)
    }
}
