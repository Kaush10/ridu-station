import SwiftUI

/// The one control a Top Drawer holds: a jump to a place. The drawer names the place; the page decides how to get
/// there, so nothing in a drawer can change data or start work.
struct TopDrawerJump<Place, Label: View>: View {
    let place: Place
    let go: (Place) -> Void
    @ViewBuilder let label: Label

    init(to place: Place, go: @escaping (Place) -> Void, @ViewBuilder label: () -> Label) {
        self.place = place
        self.go = go
        self.label = label()
    }

    var body: some View {
        Button { go(place) } label: { label }
    }
}
