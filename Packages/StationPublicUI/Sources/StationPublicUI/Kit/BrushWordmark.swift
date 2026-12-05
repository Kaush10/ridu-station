import SwiftUI

/// Paper `1AO7-1`.
public struct BrushWordmark: View {
    nonisolated public enum Name: String, CaseIterable, Hashable, Sendable {
        case today, events, endgame, agents, pulls

        var title: String {
            switch self {
            case .today: "Today"
            case .events: "Events"
            case .endgame: "Endgame"
            case .agents: "Agents"
            case .pulls: "Pulls"
            }
        }
    }

    public static let height: CGFloat = 31

    private let name: Name

    public init(_ name: Name) {
        self.name = name
    }

    public var body: some View {
        ZStack {
            if let image = Self.images[name] {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            }
        }
        .frame(height: Self.height)
        .accessibilityElement()
        .accessibilityLabel(name.title)
        .accessibilityAddTraits(.isHeader)
    }

    static let images: [Name: CGImage] = Name.allCases.reduce(into: [:]) { images, name in
        guard let url = Bundle.module.url(forResource: name.rawValue, withExtension: "png", subdirectory: "Bundled/Wordmarks"),
              let provider = CGDataProvider(url: url as CFURL),
              let image = CGImage(pngDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return }
        images[name] = image
    }
}
