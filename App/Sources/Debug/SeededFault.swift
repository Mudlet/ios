#if DEBUG
    import SwiftUI

    /// Throwaway: a screen with one accessibility fault, or none, named by `-auditFault`, for the audit to be seen red
    struct SeededFault: View {
        private let fault = UserDefaults.standard.string(forKey: "auditFault") ?? "none"
        private func has(_ name: String) -> Bool { fault == name || fault == "all" }

        var body: some View {
            // The bar `launch` waits for
            NavigationStack { page.navigationTitle(Text(verbatim: "Seeded")).navigationBarTitleDisplayMode(.inline) }
        }

        private var page: some View {
            VStack(spacing: 40) {
                Text(verbatim: "Nothing wrong here")
                if has("contrast") { Text(verbatim: "Too faint").foregroundStyle(Color(white: 0.8)) }
                if has("elementDetection") { Text(verbatim: "Unseen by VoiceOver").accessibilityHidden(true) }
                if has("hitRegion") {
                    Button {
                    } label: {
                        Text(verbatim: "Tiny").frame(width: 12, height: 12).clipped()
                    }
                    .buttonStyle(.plain)
                }
                if has("description") {
                    Button {
                    } label: {
                        Rectangle().fill(.black).frame(width: 60, height: 60)
                    }
                    .buttonStyle(.plain)
                }
                if has("dynamicType") { Text(verbatim: "Never grows").font(.system(size: 17)) }
                if has("textClipped") {
                    Text(verbatim: "A sentence far too long for where it is").lineLimit(1).frame(width: 90)
                }
                if has("trait") {
                    Text(verbatim: "Both a button and a link").accessibilityAddTraits([.isButton, .isLink, .isImage])
                }
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white)
        }
    }
#endif
