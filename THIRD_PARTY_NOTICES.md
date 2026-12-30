# Third-Party Notices

## Project artwork

The project owner confirms ownership or permission to redistribute the Check-in BMW silhouette app icon, studio vehicle illustration, and original 3D coupe mesh (`Sources/CheckIn/Media/Coupe.usdz`). Screenshots use synthetic garage data.

## Swift Package dependencies

Dependencies are pinned in [Package.resolved](Package.resolved):

- **[dadg-brand](https://github.com/dadg-tech/dadg-brand)** — DADG shared brand palette and design tokens.
- **[dadg-id-swift](https://github.com/dadg-tech/dadg-id-swift)** — Native OIDC + PKCE sign-in client for DADG ID.
- **[jwt-kit](https://github.com/vapor/jwt-kit)** (MIT) and transitive SwiftCrypto / SwiftNIO / SwiftLog packages — JWT verification for DADG ID tokens.
- **[CoreXLSX](https://github.com/CoreOffice/CoreXLSX)** (Apache-2.0) with transitive **[XMLCoder](https://github.com/maxdesiatov/XMLCoder)** (MIT) and **[ZIPFoundation](https://github.com/weichsel/ZIPFoundation)** (MIT) — Excel `.xlsx` archive and worksheet parsing.
- **[SwiftCSV](https://github.com/swiftcsv/SwiftCSV)** (MIT) — RFC-style CSV parsing for expense and migration imports.
- **[KeychainAccess](https://github.com/kishikawakatsumi/KeychainAccess)** (MIT) — Swift wrapper around the macOS/iOS Keychain Services API.
- **[Defaults](https://github.com/sindresorhus/Defaults)** (MIT) — Type-safe, observable wrapper around `UserDefaults`.
- **[Sparkle](https://github.com/sparkle-project/Sparkle)** (MIT) — macOS auto-update framework for out-of-band application updates. Bundles BSD-licensed `bsdiff` components for binary patching.
- **[swift-openapi-generator](https://github.com/apple/swift-openapi-generator)** (Apache-2.0) — Swift OpenAPI Generator build plugin producing client types and request/response wiring from `openapi.yaml`.
- **[swift-openapi-runtime](https://github.com/apple/swift-openapi-runtime)** (Apache-2.0) — Runtime support types, middleware, and transport abstractions for generated OpenAPI clients.
- **[swift-openapi-urlsession](https://github.com/apple/swift-openapi-urlsession)** (Apache-2.0) — `URLSession` transport for Swift OpenAPI Generator clients.
- **[swift-http-types](https://github.com/apple/swift-http-types)** (Apache-2.0) — HTTP request, response, and header field types used by the OpenAPI client stack.

Consult the license file inside each pinned package when distributing compiled binaries.
