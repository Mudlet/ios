import MudletCore
import SwiftUI

/// What reading the licence list gave.
enum LicenceListState {
    case loaded([Component])
    /// The bundle has no list: a build that left it out.
    case missing
    /// The list did not parse; MudletCore's error, in English: it names the JSON's own fields.
    case failed(String)

    var components: [Component] {
        if case .loaded(let components) = self { components } else { [] }
    }

    /// The list in the app's bundle, `Licences/notices.json`; Xcode puts the folder's files at the bundle's top.
    static func load(from bundle: Bundle = .main) -> Self {
        guard let url = bundle.url(forResource: "notices", withExtension: "json") else {
            return .missing
        }
        do {
            return .loaded(try Licences.parse(["notices.json": try String(contentsOf: url, encoding: .utf8)]))
        } catch {
            return .failed(String(describing: error))
        }
    }

    /// The text of the licence with that SPDX identifier, or nil if the bundle lacks it.
    static func text(_ id: String, from bundle: Bundle = .main) -> String? {
        bundle.url(forResource: id, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
}

/// One component's copyright, links and the full text of each of its licences, in paragraphs that wrap.
struct LicenceView: View {
    let component: Component
    @Environment(\.horizontalSizeClass) private var sizeClass
    // UIKit's readable content width at the default text size, grown with Dynamic Type as UIKit's does
    @ScaledMetric(relativeTo: .footnote) private var readableWidth: CGFloat = 672

    var body: some View {
        GeometryReader { geometry in
            licence
                .contentMargins(
                    .horizontal,
                    sizeClass == .regular ? Self.margin(width: geometry.size.width, readable: readableWidth) : nil,
                    for: .scrollContent)
        }
        .navigationTitle(Text(verbatim: component.name))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The margin on each side that leaves a column `readable` wide in the middle of `width`; nil, the list's own, where
    /// that would be narrower than the list's own, since any length replaces it.
    static func margin(width: CGFloat, readable: CGFloat) -> CGFloat? {
        let margin = (width - readable) / 2
        return margin > listMargin ? margin : nil
    }

    // An inset grouped list's side margin at regular width
    private static let listMargin: CGFloat = 20

    private var licence: some View {
        List {
            Section {
                if !component.copyright.isEmpty {
                    Text(verbatim: component.copyright)
                }
                if let url = URL(string: component.url), !component.url.isEmpty {
                    Link(destination: url) { Text(.aboutComponentWebsite) }
                }
                if let source = URL(string: component.source), !component.source.isEmpty {
                    Link(destination: source) { Text(.aboutComponentSource) }
                }
            }
            ForEach(component.texts, id: \.self) { id in
                Section {
                    if let text = LicenceListState.text(id) {
                        ForEach(Array(Licences.paragraphs(text).enumerated()), id: \.offset) { _, paragraph in
                            Text(verbatim: paragraph)
                                .font(.footnote)
                        }
                    } else {
                        Text(.aboutLicenceTextMissing(id))
                    }
                } header: {
                    Text(verbatim: id).sectionHeading()
                }
            }
        }
        .textSelection(.enabled)
    }
}
