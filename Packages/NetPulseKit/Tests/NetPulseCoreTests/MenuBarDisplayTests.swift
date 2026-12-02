import Testing
@testable import NetPulseCore

@Suite("メニューバーの表示内容")
struct MenuBarDisplayTests {
    private func make(
        _ mode: MenuBarDisplayMode = .twoLines,
        connected: Bool = true,
        status: StatusLevel? = .ok,
        v4: String? = "203.0.113.45",
        v6: String? = nil,
        local: String? = "192.168.1.23"
    ) -> MenuBarDisplay {
        MenuBarDisplay.make(mode: mode, isConnected: connected, status: status, globalIPv4: v4, globalIPv6: v6, localIP: local)
    }

    @Test("未接続なら No Network（丸なし）。色のみモードでは灰色の丸", arguments: MenuBarDisplayMode.allCases)
    func noNetwork(mode: MenuBarDisplayMode) {
        let display = make(mode, connected: false, status: .error)
        if mode == .colorOnly {
            #expect(display == MenuBarDisplay(content: .dotOnly, dot: .unknown))
        } else {
            #expect(display == MenuBarDisplay(content: .noNetwork, dot: nil))
        }
    }

    @Test("2段：上段グローバルIPv4、下段ローカルIP")
    func twoLines() {
        #expect(make(v6: "2001:db8::1") == MenuBarDisplay(content: .twoLines(top: "203.0.113.45", bottom: "192.168.1.23"), dot: .ok))
    }

    @Test("グローバルIPのみ・ローカルIPのみ")
    func singleLine() {
        #expect(make(.globalOnly, status: .warning) == MenuBarDisplay(content: .singleLine("203.0.113.45"), dot: .warning))
        #expect(make(.localOnly) == MenuBarDisplay(content: .singleLine("192.168.1.23"), dot: .ok))
    }

    @Test("色のみ：丸だけ。チェック前は灰色")
    func colorOnly() {
        #expect(make(.colorOnly, status: .error) == MenuBarDisplay(content: .dotOnly, dot: .error))
        #expect(make(.colorOnly, status: nil) == MenuBarDisplay(content: .dotOnly, dot: .unknown))
    }

    @Test("チェック前は丸を出さない（色のみ以外）")
    func noStatusYet() {
        #expect(make(status: nil).dot == nil)
        #expect(make(.globalOnly, status: nil).dot == nil)
    }

    @Test("取得できない値は —")
    func missingValues() {
        #expect(make(v4: nil).content == .twoLines(top: "—", bottom: "192.168.1.23"))
        #expect(make(v4: nil, local: nil).content == .twoLines(top: "—", bottom: "—"))
        #expect(make(.globalOnly, v4: nil).content == .singleLine("—"))
        #expect(make(.localOnly, local: nil).content == .singleLine("—"))
    }

    @Test("IPv6だけなら IPv6 を表示し、長ければ末尾を … で切る")
    func ipv6() {
        #expect(make(v4: nil, v6: "2001:db8::1").content == .twoLines(top: "2001:db8::1", bottom: "192.168.1.23"))
        #expect(make(.globalOnly, v4: nil, v6: "2001:db8:85a3:8d3:1319:8a2e:370:7348").content == .singleLine("2001:db8:85a3:…"))
    }

    @Test("切り詰めの境界", arguments: [
        ("123456789012345", "123456789012345"),
        ("1234567890123456", "12345678901234…"),
        ("", ""),
    ])
    func truncateBoundary(input: String, expected: String) {
        #expect(MenuBarDisplay.truncate(input) == expected)
    }

    @Test("初期設定は2段")
    func defaultMode() {
        #expect(MenuBarDisplayMode.defaultMode == .twoLines)
        #expect(MenuBarDisplayMode(rawValue: "colorOnly") == .colorOnly)
    }
}
