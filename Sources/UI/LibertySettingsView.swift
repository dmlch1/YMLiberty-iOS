import SwiftUI
import UIKit

/// Экран настроек твика YMLiberty (открывается по нажатию на плавающий значок).
public struct LibertySettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var isEnabled = LibertyConfig.shared.isEnabled
    @State private var useYMLibertyDB = LibertyConfig.shared.useYMLibertyDB
    @State private var useFckCensorDB = LibertyConfig.shared.useFckCensorDB
    @State private var useAdditionalDB = LibertyConfig.shared.useAdditionalDB
    @State private var enableDebugLogging = LibertyConfig.shared.enableDebugLogging
    @State private var stats = LibertyDatabase.shared.stats()
    @State private var currentTrack = LibertyDatabase.shared.currentTrackInfo()
    @State private var reportStatusMessage: String?
    @State private var isSendingReport = false
    @State private var showManualURLAlert = false
    @State private var manualURLInput = ""

    public let onResetPosition: () -> Void
    public let onHideButton: () -> Void

    public init(onResetPosition: @escaping () -> Void, onHideButton: @escaping () -> Void) {
        self.onResetPosition = onResetPosition
        self.onHideButton = onHideButton
    }

    public var body: some View {
        NavigationView {
            Form {
                // MARK: - Главный переключатель
                Section {
                    Toggle(isOn: $isEnabled) {
                        Label("Обход цензуры", systemImage: "bolt.shield.fill")
                            .font(.headline)
                    }
                    .tint(.yellow)
                    .onChange(of: isEnabled) { newValue in
                        LibertyConfig.shared.isEnabled = newValue
                    }
                }

                // MARK: - Текущий трек, авто-репорт и исключения
                Section("Текущий трек") {
                    HStack {
                        Text("Track ID")
                        Spacer()
                        Text(currentTrack.trackID ?? "—")
                            .font(.system(.body, design: .monospaced))
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Text("Статус")
                        Spacer()
                        Text(currentTrack.statusLabel)
                            .fontWeight(.medium)
                            .foregroundColor(currentTrack.isReplaced ? .green : .secondary)
                    }

                    if let lastRepID = currentTrack.lastReplacedTrackID {
                        HStack {
                            Text("Последняя подмена")
                            Spacer()
                            Text("\(lastRepID)")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(.green)
                        }
                    }

                    if let trackID = currentTrack.trackID {
                        Button {
                            manualURLInput = LibertyConfig.shared.manualOverrideURL(for: trackID) ?? ""
                            showManualURLAlert = true
                        } label: {
                            Label(
                                currentTrack.hasManualOverride ? "Изменить свою ссылку (MP3)" : "Подменить вручную (свой URL)",
                                systemImage: "link.badge.plus"
                            )
                        }

                        Button {
                            sendReport(for: trackID)
                        } label: {
                            HStack {
                                if isSendingReport {
                                    ProgressView().padding(.trailing, 6)
                                    Text("Отправляем репорт...")
                                } else {
                                    Label("Сообщить о цензуре (авто)", systemImage: "exclamationmark.bubble.fill")
                                }
                            }
                        }
                        .disabled(isSendingReport)

                        Button {
                            LibertyConfig.shared.toggleTrackExclusion(trackID)
                            currentTrack = LibertyDatabase.shared.currentTrackInfo()
                        } label: {
                            Label(
                                currentTrack.isExcluded ? "Убрать трек из исключений" : "Исключить трек (играть оригинал)",
                                systemImage: currentTrack.isExcluded ? "checkmark.circle" : "nosign"
                            )
                        }
                    }

                    if let reportStatusMessage {
                        Text(reportStatusMessage)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                // MARK: - Базы данных
                Section("Источники баз") {
                    Toggle(isOn: $useYMLibertyDB) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("YM Liberty DB")
                            Text("Hugging Face MP3 • \(stats.ymLibertyCount) треков")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .tint(.yellow)
                    .onChange(of: useYMLibertyDB) { newValue in
                        LibertyConfig.shared.useYMLibertyDB = newValue
                    }

                    Toggle(isOn: $useFckCensorDB) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("FckCensorData (Hazzz895)")
                            Text("GitHub Raw • \(stats.fckCensorCount) треков")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .tint(.yellow)
                    .onChange(of: useFckCensorDB) { newValue in
                        LibertyConfig.shared.useFckCensorDB = newValue
                    }

                    Toggle(isOn: $useAdditionalDB) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("FckCensorDataAdditional")
                            Text("Доп. база • \(stats.additionalCount) треков")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .tint(.yellow)
                    .onChange(of: useAdditionalDB) { newValue in
                        LibertyConfig.shared.useAdditionalDB = newValue
                    }

                    HStack {
                        Text("Всего уникальных треков")
                        Spacer()
                        Text("\(stats.totalUniqueCount)")
                            .fontWeight(.semibold)
                    }

                    if let updated = stats.lastUpdatedAt {
                        HStack {
                            Text("Обновлено")
                            Spacer()
                            Text(updated, style: .relative)
                                .foregroundColor(.secondary)
                        }
                    }

                    Button {
                        LibertyDatabase.shared.refreshNow()
                    } label: {
                        HStack {
                            if stats.isRefreshing {
                                ProgressView().padding(.trailing, 6)
                                Text("Обновляем базы...")
                            } else {
                                Label("Обновить базы сейчас", systemImage: "arrow.clockwise")
                            }
                        }
                    }
                    .disabled(stats.isRefreshing)

                    Button(role: .destructive) {
                        LibertyDatabase.shared.clearCacheAndRefresh()
                    } label: {
                        Label("Очистить кэш баз и перекачать", systemImage: "trash")
                    }
                    .disabled(stats.isRefreshing)
                }

                // MARK: - Логи и управление значком
                Section("Диагностика и интерфейс") {
                    NavigationLink {
                        LibertyLogsView()
                    } label: {
                        Label("Логи работы", systemImage: "terminal")
                    }

                    Toggle("Писать логи в системную консоль", isOn: $enableDebugLogging)
                        .tint(.yellow)
                        .onChange(of: enableDebugLogging) { newValue in
                            LibertyConfig.shared.enableDebugLogging = newValue
                        }

                    Button {
                        onResetPosition()
                    } label: {
                        Label("Сбросить позицию значка", systemImage: "arrow.uturn.backward.circle")
                    }

                    Button(role: .destructive) {
                        onHideButton()
                        dismiss()
                    } label: {
                        Label("Скрыть значок до перезапуска", systemImage: "eye.slash")
                    }
                }
            }
            .navigationTitle("YMLiberty")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: LibertyDatabase.didUpdateNotification)) { _ in
            stats = LibertyDatabase.shared.stats()
            currentTrack = LibertyDatabase.shared.currentTrackInfo()
        }
        .alert("Ручная подмена трека", isPresented: $showManualURLAlert) {
            TextField("https://.../track.mp3", text: $manualURLInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Сохранить") {
                if let tid = currentTrack.trackID {
                    LibertyConfig.shared.setManualOverride(trackID: tid, urlString: manualURLInput)
                    currentTrack = LibertyDatabase.shared.currentTrackInfo()
                    stats = LibertyDatabase.shared.stats()
                }
            }
            if currentTrack.hasManualOverride {
                Button("Удалить", role: .destructive) {
                    if let tid = currentTrack.trackID {
                        LibertyConfig.shared.setManualOverride(trackID: tid, urlString: "")
                        currentTrack = LibertyDatabase.shared.currentTrackInfo()
                        stats = LibertyDatabase.shared.stats()
                    }
                }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Вставьте прямую ссылку на MP3 для Track ID \(currentTrack.trackID ?? ""). Оставьте пустым, чтобы сбросить.")
        }
    }

    private func sendReport(for trackID: String) {
        isSendingReport = true
        reportStatusMessage = nil
        LibertyDatabase.shared.sendCensorshipReport(trackID: trackID) { result in
            isSendingReport = false
            switch result {
            case .success(let msg):
                reportStatusMessage = msg
            case .failure(let error):
                reportStatusMessage = "Ошибка: \(error.localizedDescription)"
            }
        }
    }
}

/// Встроенный экран просмотра и копирования логов прямо на iPhone.
public struct LibertyLogsView: View {
    @State private var logs = LibertyDatabase.shared.getLogs()
    @State private var copied = false

    public var body: some View {
        VStack(spacing: 0) {
            if logs.isEmpty {
                Text("Логов пока нет")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(logs.reversed().enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                    }
                    .padding()
                }
            }
        }
        .navigationTitle("Логи YMLiberty")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button(copied ? "Скопировано" : "Копировать") {
                    UIPasteboard.general.string = logs.joined(separator: "\n")
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copied = false
                    }
                }
                .disabled(logs.isEmpty)

                Button("Очистить") {
                    LibertyDatabase.shared.clearLogs()
                    logs = []
                }
                .disabled(logs.isEmpty)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: LibertyDatabase.didUpdateNotification)) { _ in
            logs = LibertyDatabase.shared.getLogs()
        }
    }
}
