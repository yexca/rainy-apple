import Foundation
import RainyAPI
import Testing

struct ServerAddressTests {
    @Test(arguments: [
        // A domain name is encrypted; an address on the user's own network is not and has Rainy's port.
        ("music.example.com", "https://music.example.com"),
        ("192.168.1.5", "http://192.168.1.5:7650"),
        ("localhost", "http://localhost:7650"),
        ("nas.local", "http://nas.local:7650"),
        ("nas", "http://nas:7650"),
        ("fd00::1", "http://[fd00::1]:7650"),
        ("[fd00::1]:8080", "http://[fd00::1]:8080"),
        // A port or a scheme that was typed counts.
        ("192.168.1.5:8080", "http://192.168.1.5:8080"),
        ("music.example.com:8443", "https://music.example.com:8443"),
        ("http://192.168.1.5", "http://192.168.1.5"),
        ("https://nas.local", "https://nas.local"),
        ("http://music.example.com", "http://music.example.com"),
        // The same server is always written the same way.
        (" HTTPS://Music.Example.COM:443/ ", "https://music.example.com"),
        ("http://music.example.com:80", "http://music.example.com"),
        ("音乐.example", "https://xn--fjq180p.example"),
    ])
    func typedAddresses(text: String, url: String) throws {
        let address = try ServerAddress(text)
        #expect(address.url.absoluteString == url)
        #expect(address.isEncrypted == url.hasPrefix("https:"))
    }

    @Test(arguments: [
        "music.example.com/rainy", "https://music.example.com/#/albums", "https://music.example.com/?a=1",
        "http://192.168.1.5:7650//",
    ])
    func pathsAreRefused(text: String) {
        #expect(throws: ServerAddressError.hasPath) { try ServerAddress(text) }
    }

    @Test(arguments: [
        "", "  ", "https://", "ftp://music.example.com", "my server", "user:secret@music.example.com",
        "music.example.com:99999", "music.example.com:0", "music.example.com:port",
    ])
    func whatIsNoAddress(text: String) {
        #expect(throws: ServerAddressError.invalid) { try ServerAddress(text) }
    }

    @Test func storedAddressReadsBackTheSame() throws {
        let address = try ServerAddress("nas")
        #expect(try JSONDecoder().decode(ServerAddress.self, from: JSONEncoder().encode(address)) == address)
    }
}
