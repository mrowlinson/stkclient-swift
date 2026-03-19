# stkclient-swift

A Swift library and CLI for Amazon's "Send to Kindle" service. Port of [stkclient](https://github.com/maxdjohnson/stkclient) (Python).

Bypasses the 10MB email attachment limit by using Amazon's direct STK API with OAuth2 authentication and RSA-signed requests.

## Requirements

- macOS 13+
- Swift 5.9+

## Installation

```bash
git clone https://github.com/youruser/stkclient-swift.git
cd stkclient-swift
swift build -c release
# Binary is at .build/release/stk
```

## CLI Usage

### Login

Authenticate with your Amazon account:

```bash
stk login
```

Opens the OAuth2 flow. Sign in via the printed URL, then paste the redirect URL back.

### List Devices

```bash
stk devices
```

### Send a File

```bash
stk send --title "My Book" --author "Author Name" --format mobi book.mobi DEVICE_SERIAL
```

Send to all devices:

```bash
stk send --title "My Book" --author "Author Name" --format mobi book.mobi all
```

### Logout

```bash
stk logout
```

### Custom Client Path

All commands accept `--client <path>` to use a non-default client file. Default: `~/.local/share/stkclient-swift/client.json`.

## Library Usage

```swift
import STKClient

// Authenticate
let oauth = OAuth2()
let url = oauth.getSigninURL()
// ... user completes OAuth flow ...
let client = try await oauth.createClient(redirectURL: redirectURL)
try client.save(to: clientFileURL)

// Send a file
let client = try Client.load(from: clientFileURL)
let devices = try await client.getOwnedDevices()
let sku = try await client.sendFile(
    fileURL,
    targetDeviceSerialNumbers: devices.map(\.deviceSerialNumber),
    author: "Author",
    title: "Title",
    format: "mobi"
)
```

## Architecture

| Module | Description |
|---|---|
| `STKClient` | Library target with all API, auth, and signing logic |
| `stk` | CLI executable using swift-argument-parser |

### Key Files

- **Signer.swift** — RSA PKCS#1 v1.5 request signing (custom padding matching Amazon's non-standard format)
- **API.swift** — HTTP endpoints using async/await URLSession
- **OAuth2.swift** — OAuth2 PKCE authentication flow
- **Client.swift** — High-level client with JSON serialization
- **Models.swift** — Codable data models for API requests/responses
- **XMLParsing.swift** — SAX parser for device registration XML responses

## Testing

```bash
swift test
```

15 tests covering:
- RSA signing verified against known Python output (exact byte match)
- JSON/XML model deserialization
- OAuth2 URL generation and authorization code parsing

## License

MIT
