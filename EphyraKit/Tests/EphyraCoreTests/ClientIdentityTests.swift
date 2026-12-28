import EphyraCore
import Testing

struct ClientIdentityTests {
    private let identity = ClientIdentity(
        client: "Ephyra", device: "iPhone", deviceID: "abc-123", version: "0.1.0"
    )

    @Test func omitsTokenBeforeSignIn() {
        #expect(
            identity.authorizationHeader()
                == #"MediaBrowser Client="Ephyra", Device="iPhone", DeviceId="abc-123", Version="0.1.0""#
        )
    }

    @Test func includesToken() {
        #expect(identity.authorizationHeader(token: "t0ken").hasSuffix(#", Token="t0ken""#))
    }

    @Test func encodesValuesThatWouldBreakTheHeader() {
        var identity = identity
        identity.device = #"Zoë's "iPad", 2"#
        #expect(
            identity.authorizationHeader()
                .contains(#"Device="Zo%C3%AB%27s%20%22iPad%22%2C%202", DeviceId="#)
        )
    }
}
