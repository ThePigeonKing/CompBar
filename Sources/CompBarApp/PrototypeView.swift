import AppKit
import SwiftUI

struct PrototypeView: View {
    let model: PrototypeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Значки строки меню").font(.title2.weight(.semibold))
                    Text(model.recoveryShortcutAvailable
                         ? "\(GlobalShortcut.displayName) — показать все значки и открыть CompBar"
                         : "Чтобы вернуть управление, откройте CompBar.app из Finder.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if model.isHidingEnabled || model.isBusy {
                    Button("Показать всё", action: model.showAll)
                        .disabled(!model.hasHiddenItems && !model.isBusy)
                } else {
                    Button("Возобновить скрытие", action: model.resumeHiding)
                        .disabled(!model.isTrusted || model.unavailableReason != nil || model.layoutReadError != nil)
                }
            }

            if model.isTrusted {
                itemList
            } else {
                ContentUnavailableView {
                    Label("Нужен универсальный доступ", systemImage: "accessibility")
                } description: {
                    Text("Разрешите CompBar доступ, чтобы найти значки и открыть их меню. В macOS 27.2 этот раздел называется Device Control and Data Access.")
                } actions: {
                    HStack {
                        Button("Разрешить доступ", action: model.requestAccess)
                            .buttonStyle(.borderedProminent)
                        Button("Открыть настройки", action: model.openAccessibilitySettings)
                    }
                }
            }

            if let reason = model.unavailableReason {
                Label(reason, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
            if let notice = model.notice {
                Label(notice, systemImage: model.noticeIsError ? "exclamationmark.circle" : "info.circle")
                    .foregroundStyle(model.noticeIsError ? Color.orange : Color.secondary)
            }
            if let error = model.layoutReadError {
                Label(error, systemImage: "exclamationmark.circle").foregroundStyle(Color.orange)
            }
        }
        .padding(20)
        .frame(minWidth: 530, minHeight: 380)
    }

    private var itemList: some View {
        TabView(selection: Binding(
            get: { model.isShowingSystemItems },
            set: { model.isShowingSystemItems = $0 }
        )) {
            Tab(value: false) { applicationItemList } label: { Text("Приложения") }
            Tab(value: true) { systemItemList } label: { Text("Системные") }
        }
    }

    private var applicationItemList: some View {
        let results = model.searchResults
        let hidden = results.filter { model.hiddenBundleIDs.contains($0.bundleID) }
        let visible = results.filter { !model.hiddenBundleIDs.contains($0.bundleID) }
        let hasQuery = !model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let selectedID = model.selectedSearchItemID
        return VStack(alignment: .leading, spacing: 8) {
            MenuSearchField(model: model)
                .frame(height: 28)

            GroupBox {
                if results.isEmpty {
                    emptyApplicationResults(hasQuery: hasQuery)
                } else {
                    ScrollViewReader { reader in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 10) {
                                applicationSection(model.isHidingEnabled ? "Скрытые" : "Скрытые в раскладке", items: hidden, selectedID: selectedID)
                                applicationSection("Видимые", items: visible, selectedID: selectedID)
                            }
                        }
                        .onChange(of: selectedID) { _, selectedID in
                            if let selectedID { reader.scrollTo(selectedID) }
                        }
                    }
                }
            }

            HStack {
                if model.isScanning {
                    ProgressView().controlSize(.small)
                } else if model.scanWasIncomplete {
                    Text("Некоторые приложения не ответили.").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Обновить список", action: model.refresh)
                    .disabled(model.isScanning || model.isBusy)
            }
        }
    }

    private func emptyApplicationResults(hasQuery: Bool) -> some View {
        VStack {
            if model.isScanning {
                ProgressView()
                Text("Ищем значки…")
            } else {
                Text(hasQuery ? "По этому запросу ничего не найдено." : "Значки приложений не найдены.")
            }
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func applicationSection(_ title: String, items: [MenuBarItem], selectedID: String?) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 3)
                    .accessibilityAddTraits(.isHeader)
                ForEach(items) { item in
                    itemRow(item, selected: selectedID == item.id)
                        .id(item.id)
                    if item.id != items.last?.id { Divider() }
                }
            }
        }
    }

    private var systemItemList: some View {
        GroupBox {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(SystemMenuItem.allCases) { item in
                        systemItemRow(item)
                        if item != SystemMenuItem.allCases.last { Divider() }
                    }
                }
            }
        }
    }

    private func itemRow(_ item: MenuBarItem, selected: Bool) -> some View {
        HStack(spacing: 10) {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 26, height: 26)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).fontWeight(.medium)
                if item.pid == 0 {
                    Text("Не запущено")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if item.itemCount > 1 {
                    Text("Значков в группе: \(item.itemCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                model.openApplication(for: item)
            } label: {
                Image(systemName: "arrow.up.right.square")
            }
            .help("Открыть приложение «\(item.name)»")
            .accessibilityLabel("Открыть приложение «\(item.name)»")
            Button("Открыть меню") { model.openMenu(for: item) }
                .disabled(model.isBusy || item.pid == 0)
            visibilityButton(name: item.name, hidden: model.hiddenBundleIDs.contains(item.bundleID)) {
                model.toggleVisibility(of: item)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 7)
        .background(selected ? Color.accentColor.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func systemItemRow(_ item: SystemMenuItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.symbolName)
                .frame(width: 26, height: 26)
                .accessibilityHidden(true)
            Text(item.title).fontWeight(.medium)
            Spacer()
            visibilityButton(name: item.title, hidden: model.hiddenSystemItems.contains(item)) {
                model.toggleVisibility(of: item)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 7)
    }

    private func visibilityButton(name: String, hidden: Bool, action: @escaping () -> Void) -> some View {
        let title = model.isHidingEnabled ? (hidden ? "Вернуть" : "Скрыть") : (hidden ? "Не скрывать" : "Скрывать")
        let busy = model.isBusy || model.revealedBundleID != nil
        return Button(title, action: action)
            .accessibilityLabel("\(title) «\(name)»")
            .disabled(busy || model.layoutReadError != nil || (model.isHidingEnabled && model.unavailableReason != nil))
    }
}
