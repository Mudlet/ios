import SwiftUI

struct RootView: View {
    var body: some View {
        NavigationStack {
            // Not ContentUnavailableView: it limits its title's lines, which cuts a long translation
            ScrollView {
                VStack(spacing: 12) {
                    Image(systemName: "books.vertical")
                        .font(.largeTitle)
                        .accessibilityHidden(true)
                    Text(.profilesEmptyTitle)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(.profilesEmptyDescription)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding()
            }
            .navigationTitle(Text(.profilesTitle))
        }
    }
}

#Preview {
    RootView()
}
