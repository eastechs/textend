import SwiftUI

struct SnippetEditorView: View {
  @Binding var draft: SnippetRecord
  @Bindable var state: AppState
  @State private var insertion: PlaceholderInsertion?
  @State private var placeholderSource: PlaceholderSource = .clipboard
  @State private var showingPlaceholder = false
  @State private var didAutofocusName = false
  @FocusState private var nameFocused: Bool

  private var names: [String] { (try? TemplateParser.parse(draft.template).names) ?? [] }
  private var hasCursor: Bool { (try? TemplateParser.parse(draft.template).hasCursor) == true }

  var body: some View {
    editor
      .controlSize(.regular)
      .task {
        guard state.isNewDraft, !didAutofocusName else { return }
        // Let the new editor attach after the menu or unsaved-changes sheet closes.
        await Task.yield()
        guard !Task.isCancelled, state.isNewDraft, state.draft?.id == draft.id else { return }
        didAutofocusName = true
        nameFocused = true
      }
      .sheet(isPresented: $showingPlaceholder) {
        PlaceholderSheet(source: placeholderSource) { name, source in
          draft.setPlaceholderSource(source, for: name)
          insertion = PlaceholderInsertion(text: "{\(name)}")
        }
      }
  }

  private var editor: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        if state.remoteDraftDeleted {
          VStack(alignment: .leading, spacing: 8) {
            Label(
              "Deleted on another Mac. Your unsaved draft is still here.",
              systemImage: "icloud.slash")
            HStack {
              Button("Save as New", action: state.saveDeletedDraftAsNew)
              Button("Discard Draft", action: state.discardDraft)
            }
          }
        } else if state.remoteDraftChanged {
          Label(
            "Changed on another Mac. Saving keeps your edits and the remote changes to fields you haven’t edited.",
            systemImage: "icloud"
          )
          .font(.callout).foregroundStyle(.secondary)
        }
        if let saved = state.store.items.first(where: { $0.id == draft.id }),
          let issue = state.store.expansionIssue(for: saved)
        {
          Label(issue, systemImage: "exclamationmark.triangle")
            .font(.callout).foregroundStyle(.orange).textSelection(.enabled)
        }
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 12) {
          GridRow {
            Text("Name").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            TextField("Snippet name", text: $draft.name)
              .textFieldStyle(SnippetInputStyle(focus: $nameFocused))
              .accessibilityLabel("Snippet name")
          }
          GridRow {
            Text("Keyword").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 7) {
              TextField("Optional keyword", text: $draft.keyword)
                .font(.system(.body, design: .monospaced)).frame(maxWidth: 260)
                .accessibilityLabel("Keyword")
              Text(keywordHelp).font(.caption).foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
            }
          }
          GridRow {
            Text("Collection").foregroundStyle(.secondary)
            Picker("Collection", selection: $draft.collectionID) {
              Text("None").tag(UUID?.none)
              if let id = draft.collectionID,
                !state.store.collections.contains(where: { $0.id == id })
              {
                Text("Collection unavailable").tag(Optional(id))
              }
              ForEach(state.store.collections) { Text($0.name).tag(Optional($0.id)) }
            }
            .labelsHidden().frame(maxWidth: 220).fixedSize()
            .frame(width: 220, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
          }
          GridRow {
            Text("Expansion").foregroundStyle(.secondary)
            Toggle("Enable expansion", isOn: $draft.isEnabled)
              .toggleStyle(.switch)
              .labelsHidden()
              .help("Enable expansion for this snippet")
          }
        }
        .textFieldStyle(SnippetInputStyle())

        Text(
          "Available in: "
            + ApplicationLabel.availability(draft, in: state.store.libraryForDraft(draft))
        )
        .font(.caption).foregroundStyle(.secondary)
        if draft.isComposition {
          CompositionBlocksView(draft: $draft, state: state)
        } else {
          VStack(alignment: .leading, spacing: 10) {
            Text("Template").font(.headline)
            TemplateTextView(text: $draft.template, insertion: insertion)
              .frame(minHeight: 240)
              .snippetInputSurface()
            VStack(alignment: .leading, spacing: 8) {
              placeholderMenu
              braceHint
              if hasCursor && draft.placeholders.contains(where: { $0.name == "cursor" }) {
                Button("Remove existing cursor mapping") {
                  draft.placeholders.removeAll { $0.name == "cursor" }
                }
                .help(
                  "Use {cursor} for caret placement instead of its previous clipboard or date source."
                )
              }
            }
          }

          if !names.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
              Divider().padding(.bottom, 4)
              Text("Placeholders").font(.headline)
              ForEach(names, id: \.self) { name in PlaceholderRow(name: name, draft: $draft) }
            }
          }
        }
        if let error = state.draftError {
          Label(error, systemImage: "exclamationmark.circle")
            .font(.callout).foregroundStyle(.orange).textSelection(.enabled)
        }
        if let message = state.engine.lastMessage {
          Text(message).font(.caption).foregroundStyle(.secondary)
        }
      }
      .padding(24)
      .frame(maxWidth: 760, alignment: .leading)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var placeholderMenu: some View {
    Menu {
      Button("Clipboard") {
        placeholderSource = .clipboard
        showingPlaceholder = true
      }
      Button("Date & Time") {
        placeholderSource = .dateTime
        showingPlaceholder = true
      }
      Divider()
      Button("Cursor Position") { insertion = PlaceholderInsertion(text: "{cursor}") }
        .disabled(hasCursor)
    } label: {
      Label("Insert Placeholder", systemImage: "plus")
    }
    .fixedSize()
  }

  private var braceHint: some View {
    Text("{{ and }} insert literal braces").font(.caption).foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
  }

  private var keywordHelp: String {
    if !draft.keyword.isEmpty
      && state.store.items.contains(where: {
        $0.id != draft.id && $0.isEnabled && !$0.keyword.isEmpty
          && ($0.keyword.hasPrefix(draft.keyword) || draft.keyword.hasPrefix($0.keyword))
      })
    {
      return "Overlapping keywords use the delay in Settings → General."
    }
    return "Expands as you type. Leave empty to copy manually."
  }
}

private struct PlaceholderRow: View {
  var name: String
  @Binding var draft: SnippetRecord

  private var definition: PlaceholderDefinition? { draft.placeholders.first { $0.name == name } }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 18) {
        Text(name).font(.system(.body, design: .monospaced))
          .lineLimit(2).truncationMode(.middle).help(name).frame(
            maxWidth: .infinity, alignment: .leading)
        Picker(
          "Source for \(name)",
          selection: Binding<PlaceholderSource?>(
            get: { definition?.source }, set: { draft.setPlaceholderSource($0, for: name) })
        ) {
          Text("Choose source…").tag(PlaceholderSource?.none)
          ForEach(PlaceholderSource.allCases) { Text($0.title).tag(Optional($0)) }
        }
        .labelsHidden().fixedSize()
        .frame(width: 180, alignment: .trailing)
      }
      if definition?.source == .dateTime {
        HStack {
          Text("Format").foregroundStyle(.secondary)
          TextField(
            "Date format",
            text: Binding(
              get: { definition?.dateFormat ?? "yyyy-MM-dd" },
              set: { value in
                if let index = draft.placeholders.firstIndex(where: { $0.name == name }) {
                  draft.placeholders[index].dateFormat = value
                }
              })
          ).textFieldStyle(SnippetInputStyle()).frame(width: 140).accessibilityLabel(
            "Date format for \(name)")
          Text(dateExample).font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  private var dateExample: String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = definition?.dateFormat ?? "yyyy-MM-dd"
    return formatter.string(from: Date())
  }
}

private struct PlaceholderSheet: View {
  var source: PlaceholderSource
  var insert: (String, PlaceholderSource) -> Void
  @State private var name = ""
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Insert \(source.title) Placeholder").font(.headline)
      TextField("Placeholder name", text: $name).onSubmit(add)
      Text("Use letters, numbers, and underscores. You can reuse an existing name.")
        .font(.caption).foregroundStyle(.secondary)
      if name == "cursor" {
        Text("cursor is reserved. Choose Cursor Position from Insert Placeholder instead.")
          .font(.caption).foregroundStyle(.secondary)
      }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Insert", action: add).keyboardShortcut(.defaultAction).disabled(
          !TemplateParser.isValidName(name) || name == "cursor")
      }
    }
    .textFieldStyle(SnippetInputStyle())
    .padding(24).frame(width: 390)
    .onAppear { name = source == .clipboard ? "clipboard" : "today" }
  }
  private func add() {
    guard TemplateParser.isValidName(name), name != "cursor" else { return }
    insert(name, source)
    dismiss()
  }
}
