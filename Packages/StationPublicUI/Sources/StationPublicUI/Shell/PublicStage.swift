import SwiftUI

/// A stage above the whole app: over the navigation bar, the top drawer and the sidebar. A page puts one scene on it
/// for a moment that must sit above everything, such as the daily pass claim, and takes it down when it ends.
@MainActor @Observable public final class PublicStage {
    struct Scene {
        let id: UUID
        let view: AnyView
    }

    private(set) var scene: Scene?

    public init() {}

    /// Shows `view` above the app, replacing any scene already up, and returns the id that takes it down.
    func present(_ view: some View) -> UUID {
        let id = UUID()
        scene = Scene(id: id, view: AnyView(view))
        return id
    }

    /// Takes the scene down, unless a newer one has replaced it.
    func dismiss(_ id: UUID) {
        if scene?.id == id { scene = nil }
    }
}

/// Draws the stage's scene over the app, edge to edge. With nothing on stage it draws and catches nothing.
public struct PublicStageHost: View {
    private let stage: PublicStage

    public init(stage: PublicStage) {
        self.stage = stage
    }

    public var body: some View {
        ZStack {
            if let scene = stage.scene {
                scene.view.id(scene.id)
            }
        }
        .ignoresSafeArea()
    }
}

public extension EnvironmentValues {
    /// The app's stage. Nil where no host draws one, such as previews and labs; pages then skip their stage moments.
    @Entry var publicStage: PublicStage?
}
