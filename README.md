# stkclient-swift

A Swift library and CLI for Amazon's "Send to Kindle" service. Port of [stkclient](https://github.com/maxdjohnson/stkclient) (Python).

Bypasses the 10MB email attachment limit by using Amazon's direct STK API with OAuth2 authentication and RSA-signed requests.

## Upstream tracking

- Original port base: `0120fc1` (2023-02-10, no tag; functionally v0.1.1).
- Current upstream pin: `eef32e1adbe50e5f038170b51d25bc6cb9b9ce4c` (2026-12-06), latest release `v0.3.0` (`2bce043`, 2026-10-13).
- Backported since the original base: Kindle Docs API migration (`328dbdd`, #210) with PDF `forceConvert` (`50a4b27`, #201) — delivery now targets `https://kd.amazon.com` (`/import/kindle-doc/get-device-list`, `/import/upload-url`, `/import/kindle-doc/send-to-kindle`) — plus the `APIError` detail slice (`8c87f22`, #202) and XML DOCTYPE/entity rejection (`f44f56e`, #213). Swift-only divergences (retry/backoff, upload progress, logging, device cache, format auto-detection, sorted-keys signing) are preserved; see the audit report for details.
- Live `kd.amazon.com` acceptance is pending owner verification (a real device send); old `stkservice.amazon.com` endpoints are no longer used.

## Requirements

- macOS 13+ or Linux (with `libssl-dev`)
- Swift 5.9+

## Installation

```bash
git clone https://github.com/youruser/stkclient-swift.git
cd stkclient-swift
swift build -c release
# Binary is at .build/release/stk
```

On Linux, install OpenSSL development headers first:

```bash
sudo apt install libssl-dev  # Debian/Ubuntu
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
stk devices -v  # show device capabilities
```

### Send a File

```bash
stk send --title "My Book" --author "Author Name" -t DEVICE_SERIAL book.epub
```

Send to all devices (format auto-detected from file content or extension):

```bash
stk send -t all book.epub
```

Send multiple files concurrently:

```bash
stk send -t all book1.epub book2.pdf book3.mobi
```

Title defaults to the filename and author defaults to "Unknown" when omitted. Format is auto-detected via magic bytes (PDF, EPUB, MOBI) or file extension, and can be overridden with `--format`. PDFs keep their page layout by default; pass `--force-convert` to convert them to Kindle format instead.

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

// Send a file with progress tracking
let client = try Client.load(from: clientFileURL)
let devices = try await client.getOwnedDevices()
let sku = try await client.sendFile(
    fileURL,
    targetDeviceSerialNumbers: devices.map(\.deviceSerialNumber),
    author: "Author",
    title: "Title",
    format: "EPUB",
    onProgress: { sent, total in
        print("\(sent)/\(total) bytes")
    }
)

// The OAuth2 verifier can be persisted for multi-step flows (e.g. iOS apps)
let oauth = OAuth2()
let verifier = oauth.verifier  // save this
// ... later, restore it ...
let oauth = OAuth2(verifier: savedVerifier)
```

## Architecture

| Module | Description |
|---|---|
| `STKClient` | Library target with all API, auth, and signing logic |
| `stk` | CLI executable using swift-argument-parser |
| `COpenSSL` | System library target for OpenSSL on Linux |

### Key Files

- **Signer.swift** — RSA PKCS#1 v1.5 request signing (Security framework on macOS, OpenSSL on Linux)
- **API.swift** — HTTP endpoints with async/await, retry with exponential backoff
- **OAuth2.swift** — OAuth2 PKCE authentication flow with persistable verifier
- **Client.swift** — High-level client with file format detection, device caching, and progress tracking
- **Errors.swift** — Categorized errors (auth, server, decoding) with retry classification
- **Models.swift** — Codable data models for API requests/responses
- **XMLParsing.swift** — SAX parser for device registration XML responses

## Testing

```bash
swift test
```

34 tests covering:
- RSA signing verified against known Python output (exact byte match)
- Kindle Docs API request bodies/paths pinned via the builder seam (device list, upload URL, send-to-Kindle incl. `forceConvert`)
- `APIError` detail rendering (JSON re-serialization, quoted lossy fallback)
- JSON/XML model deserialization, including DOCTYPE/entity rejection
- OAuth2 URL generation and authorization code parsing
- File format detection (PDF, EPUB, MOBI magic bytes)

## License

MIT
