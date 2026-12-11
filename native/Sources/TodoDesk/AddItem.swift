import SwiftUI

/// The web page's "＋ 添加". A card already knows where the item goes. The menu bar, the desktop
/// sticker and a project ask which card, because an item still has to live on one.
struct AddItemRow: View {
    @ObservedObject var state: AppState
    var compact = false
    /// Set when the row sits on one card. Nil asks which card.
    var group: String? = nil
    /// Filed under this project. Nil leaves the item with no project.
    var project: String? = nil
    /// The today list starts on the card in a section called 今天.
    var preferToday = false
    /// A project starts with the fields out. Once an item is added, the row closes back to the link.
    var startsOpen = false
    /// The card to offer first, when the row is not already on one.
    var suggested: String? = nil

    @State private var opened: Bool
    @State private var title = ""
    @State private var picked = ""
    @FocusState private var focused: Bool

    private var choices: [(id: String, title: String)] { state.cardChoices }

    private var showing: Bool { opened }

    init(
        state: AppState,
        compact: Bool = false,
        group: String? = nil,
        project: String? = nil,
        preferToday: Bool = false,
        startsOpen: Bool = false,
        suggested: String? = nil
    ) {
        self.state = state
        self.compact = compact
        self.group = group
        self.project = project
        self.preferToday = preferToday
        self.startsOpen = startsOpen
        self.suggested = suggested
        _opened = State(initialValue: startsOpen)
    }

    private var available: Bool {
        if let group { return choices.contains { $0.id == group } }
        return !choices.isEmpty
    }

    /// The card this row will use. A choice the user made wins; otherwise the list's default.
    private var target: String {
        if let group, choices.contains(where: { $0.id == group }) { return group }
        if choices.contains(where: { $0.id == picked }) { return picked }
        return initialGroup()
    }

    private var canSend: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !target.isEmpty && !state.isAdding
    }

    var body: some View {
        if available {
            if showing {
                fields
            } else {
                Button(action: open) {
                    Text("＋ 添加")
                        .font(.system(size: compact ? 12 : 13))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, compact ? 2 : 8)
            }
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                TextField("要做的事", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: compact ? 12 : 13))
                    .focused($focused)
                    .onSubmit(submit)
                Button("添加", action: submit)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!canSend)
            }
            if group == nil {
                Picker("放在哪张卡片", selection: cardSelection) {
                    ForEach(choices, id: \.id) { choice in
                        Text(choice.title).tag(choice.id)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .font(.system(size: compact ? 11 : 12))
                .help("放在哪张卡片")
            }
        }
        .padding(.top, compact ? 2 : 8)
        .onAppear {
            if opened { focused = true }
        }
        .onChange(of: focused) { _, isFocused in
            closeIfLeftEmpty(isFocused)
        }
    }

    private var cardSelection: Binding<String> {
        Binding(
            get: { choices.contains { $0.id == picked } ? picked : initialGroup() },
            set: { picked = $0 }
        )
    }

    private func initialGroup() -> String {
        if let suggested, choices.contains(where: { $0.id == suggested }) { return suggested }
        if let board = state.board, let id = BoardLogic.defaultAddGroup(in: board, preferToday: preferToday) {
            return id
        }
        return choices.first?.id ?? ""
    }

    private func open() {
        picked = initialGroup()
        opened = true
    }

    /// A card's field closes when it is left empty, the way the web page's input does.
    /// The card picker is not closed by that: choosing a card takes the cursor out of the field.
    private func closeIfLeftEmpty(_ isFocused: Bool) {
        guard !isFocused, group != nil, !startsOpen else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            guard !focused, title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            opened = false
        }
    }

    private func submit() {
        let typed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let groupID = target
        guard !typed.isEmpty, !groupID.isEmpty, !state.isAdding else { return }
        let filed = project
        Task {
            let added = await state.addItem(group: groupID, title: typed, project: filed)
            guard added else { return }
            guard title.trimmingCharacters(in: .whitespacesAndNewlines) == typed else { return }
            title = ""
            picked = ""
            opened = false
        }
    }
}
