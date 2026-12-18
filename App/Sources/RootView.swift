import SwiftUI

struct RootView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label {
                    Text(.profilesEmptyTitle)
                } icon: {
                    Image(systemName: "books.vertical")
                }
            } description: {
                Text(.profilesEmptyDescription)
                    .foregroundStyle(.primary)
            }
            .navigationTitle(Text(.profilesTitle))
        }
    }
}

#Preview {
    RootView()
}
