import MudletCore
import SwiftUI

/// The sheet that asks the name a copy or an import is added under, which is never one a profile has, offering one
/// that is free: Android's copy and import dialogs.
struct ProfileNameSheet<Extra: View>: View {
    let title: Text
    let explanation: Text
    let details: Text?
    /// The button's word, and the bar's title
    let confirm: Text
    let taken: [String]
    let onConfirm: (String) -> Void
    let onCancel: () -> Void
    @ViewBuilder let extra: () -> Extra

    @State private var name: String

    init(
        title: Text, explanation: Text, details: Text? = nil, confirm: Text, initialName: String, taken: [String],
        onConfirm: @escaping (String) -> Void, onCancel: @escaping () -> Void,
        @ViewBuilder extra: @escaping () -> Extra = { EmptyView() }
    ) {
        self.title = title
        self.explanation = explanation
        self.details = details
        self.confirm = confirm
        self.taken = taken
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        self.extra = extra
        _name = State(initialValue: initialName)
    }

    private var problem: ProfileFiles.NameProblem? { ProfileFiles.nameProblem(name, among: taken) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // Here, where it wraps: the bar holds one line, which a game's name outruns
                    title
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    explanation
                    if let details {
                        details
                    }
                }
                Section {
                    LabeledContent {
                        TextField(text: $name) { Text(.editorName) }
                            .accessibilityLabel(Text(.editorName))
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit { if problem == nil { onConfirm(name) } }
                    } label: {
                        Text(.editorName)
                    }
                    extra()
                } footer: {
                    switch problem {
                    case .taken(let other): Text(.profileNameTaken(other)).sectionFooter()
                    case .unusable: Text(.profileNameRules).sectionFooter()
                    case nil: EmptyView()
                    }
                }
            }
            .barTitle(confirm)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: onCancel) { Text(.cancel) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        onConfirm(name)
                    } label: {
                        confirm
                    }
                    .disabled(problem != nil)
                }
            }
        }
    }
}
