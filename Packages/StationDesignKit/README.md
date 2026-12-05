# StationDesignKit

StationDesignKit is a standalone SwiftUI kit for a hardware-style instrument
panel. It includes surfaces, CRT glass, keys, lights, meters, sheets, an
activity grid, and a three-detent drawer. It has no bundled assets or Swift
package dependencies.

`PublicHead` takes a `Binding<HeadDetent>` and a title view. The host owns the
requested detent and supplies its own title or artwork. `SystemTypography`
uses SF Pro and SF Pro Expanded. To use a different family, conform a
`Sendable` type to `StationTypography` and set
`.environment(\.stationTypography, typography)` on the host view.

Requires Swift 6.2 or later and macOS 26 or iOS 27. Run the tests from the
package directory:

```sh
swift test
```

Licensed under the GNU General Public License v3.0 only (GPL-3.0-only).
