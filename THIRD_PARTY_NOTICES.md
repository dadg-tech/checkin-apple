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

Consult the license file inside each pinned package when distributing compiled binaries.
