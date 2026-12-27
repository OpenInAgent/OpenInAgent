//
//  ContentView.swift
//  OpenInAgent
//

import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingAddCommand = false
    @State private var showNotInstalled = false

    var body: some View {
        Form {
            setupSection
            menuSection
            optionsSection
            ForEach(Tool.Category.allCases, id: \.self) { category in
                availableSection(category)
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showingAddCommand) {
            AddCommandSheet { name, command in
                model.addCustomCommand(name: name, command: command)
            }
        }
        .alert("OpenInAgent",
               isPresented: Binding(get: { model.lastError != nil }, set: { if !$0 { model.lastError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.lastError ?? "")
        }
    }

    // MARK: Setup

    private var setupSection: some View {
        Section("Setup") {
            statusRow(ok: model.extensionEnabled,
                      okText: "Finder extension is on",
                      badText: "Finder extension is off") {
                Button("Turn On…") { model.openExtensionSettings() }
            }
            statusRow(ok: model.scriptOK,
                      okText: model.scriptStatus,
                      badText: model.scriptStatus) {
                Button("Reinstall") { model.installScript() }
            }
            if !model.settingsShared {
                Label("Finder can't see these settings: OpenInAgent couldn't save them where the Finder extension reads them. Click Reinstall, or reopen the app.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            HStack {
                Button("Get the One-Click Toolbar Button") { model.revealToolbarApp() }
                Spacer()
                Button("Restart Finder") { model.relaunchFinder() }
            }
            Text("The toolbar button is a small app. ⌘-drag “Open in Agent” from the Finder window that opens into the Finder toolbar. Click it to open the folder in your default tool; ⌥-click to choose.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func statusRow<Accessory: View>(ok: Bool, okText: String, badText: String,
                                            @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(ok ? .green : .red)
            Text(ok ? okText : badText)
            Spacer()
            if !ok { accessory() }
        }
    }

    // MARK: In the menu

    private var menuSection: some View {
        Section {
            if model.enabledRows.isEmpty {
                Text("No tools in the menu yet. Turn some on below.")
                    .foregroundStyle(.secondary)
            }
            // Up/down buttons instead of drag-to-reorder: a List nested in a
            // grouped Form scrolls on its own and .onMove is unreliable there.
            ForEach(Array(model.enabledRows.enumerated()), id: \.element.id) { index, row in
                HStack(spacing: 4) {
                    ToolRowView(row: row, isOn: true) { model.setEnabled($0, for: row.id) }
                    Button { model.moveEnabled(from: IndexSet(integer: index), to: index - 1) } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(.borderless)
                    .disabled(index == 0)
                    Button { model.moveEnabled(from: IndexSet(integer: index), to: index + 2) } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(.borderless)
                    .disabled(index == model.enabledRows.count - 1)
                }
            }
        } header: {
            Text("In the Finder menu")
        }
    }

    private var optionsSection: some View {
        Section("Options") {
            Picker("Toolbar button opens", selection: $model.defaultToolID) {
                ForEach(model.enabledRows) { row in
                    Text(row.tool.name).tag(row.id)
                }
            }
            Picker("Run AI agents and commands in", selection: $model.terminalHost) {
                ForEach(TerminalHost.allCases) { host in
                    Text(host.title).tag(host)
                }
            }
            Toggle("Group items under an “Open In” submenu", isOn: $model.useSubmenu)
            HStack {
                Button("Add App…") { model.addCustomApp() }
                Button("Add Terminal Command…") { showingAddCommand = true }
                Button("Check for Agents Again") { model.recheckAgents() }
                    .help("Looks again for terminal agents' commands in your shell's PATH")
                Spacer()
                Toggle("Show tools that are not installed", isOn: $showNotInstalled)
                    .toggleStyle(.checkbox)
            }
        }
    }

    // MARK: Available

    @ViewBuilder
    private func availableSection(_ category: Tool.Category) -> some View {
        let rows = model.availableRows(in: category).filter { showNotInstalled || $0.isInstalled }
        if !rows.isEmpty {
            Section(category.title) {
                ForEach(rows) { row in
                    ToolRowView(row: row, isOn: false) { model.setEnabled($0, for: row.id) }
                        .contextMenu {
                            if row.isCustom {
                                Button("Remove", role: .destructive) { model.removeCustom(row.id) }
                            }
                        }
                }
            }
        }
    }
}

struct ToolRowView: View {
    let row: ToolRow
    let isOn: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            icon
                .resizable()
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.tool.name)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle("", isOn: Binding(get: { isOn }, set: onChange))
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }

    private var icon: Image {
        if row.tool.kind == .app, let url = row.location {
            return Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
        }
        return Image(systemName: row.tool.kind == .cli ? "terminal" : "app.dashed")
    }

    private var detail: String? {
        switch row.tool.kind {
        case .cli:
            let command = row.tool.command ?? ""
            return row.isInstalled
                ? "Runs “\(command)” in a terminal"
                : "Not installed: “\(row.tool.commandExecutable ?? command)” isn't in your shell's PATH, so Finder hides it"
        case .app:
            if !row.isInstalled { return "Not installed" }
            return row.tool.note
        }
    }
}

struct AddCommandSheet: View {
    var onAdd: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var command = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a Terminal Command").font(.headline)
            TextField("Menu name, e.g. Claude Code (resume)", text: $name)
            TextField("Command, e.g. claude --continue", text: $command)
            Text("The command runs in a new terminal window after changing to the folder. Only add commands you trust.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Add") {
                    onAdd(name, command)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty
                          || command.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
