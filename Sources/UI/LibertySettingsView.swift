import SwiftUI
import UIKit

private enum LiquidTheme {
    static let canvasTop = Color(red: 0.055, green: 0.058, blue: 0.082)
    static let canvasBottom = Color(red: 0.082, green: 0.068, blue: 0.115)
    static let gold = Color(red: 1.0, green: 0.84, blue: 0.14)
    static let amber = Color(red: 1.0, green: 0.52, blue: 0.08)
    static let violet = Color(red: 0.54, green: 0.36, blue: 0.96)
    static let emerald = Color(red: 0.22, green: 0.88, blue: 0.55)
    static let coral = Color(red: 1.0, green: 0.38, blue: 0.42)
    static let textSecondary = Color.white.opacity(0.68)

    static let accentGradient = LinearGradient(
        colors: [gold, amber],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let glassBorderGradient = LinearGradient(
        colors: [Color.white.opacity(0.24), Color.white.opacity(0.08), Color.white.opacity(0.04)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

private enum LibertyTab: String, CaseIterable {
    case overview = "Обзор"
    case bases = "Базы"
    case logs = "Логи"
}

/// Современный тёмный Liquid Glass интерфейс YMLiberty (iOS 16+).
public struct LibertySettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: LibertyTab = .overview
    @State private var isEnabled = LibertyConfig.shared.isEnabled
    @State private var useYMLibertyDB = LibertyConfig.shared.useYMLibertyDB
    @State private var useFckCensorDB = LibertyConfig.shared.useFckCensorDB
    @State private var useAdditionalDB = LibertyConfig.shared.useAdditionalDB
    @State private var enableDebugLogging = LibertyConfig.shared.enableDebugLogging
    @State private var stats = LibertyDatabase.shared.stats()
    @State private var currentTrack = LibertyDatabase.shared.currentTrackInfo()
    @State private var logs = LibertyDatabase.shared.getLogs()
    @State private var reportStatusMessage: String?
    @State private var isSendingReport = false
    @State private var showManualURLAlert = false
    @State private var manualURLInput = ""
    @State private var copiedLogs = false

    public let onResetPosition: () -> Void
    public let onHideButton: () -> Void

    public init(onResetPosition: @escaping () -> Void, onHideButton: @escaping () -> Void) {
        self.onResetPosition = onResetPosition
        self.onHideButton = onHideButton
    }

    public var body: some View {
        ZStack {
            ambientBackground

            VStack(spacing: 14) {
                topHeader
                    .padding(.horizontal, 16)
                    .padding(.top, 14)

                segmentedTabs
                    .padding(.horizontal, 16)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        switch selectedTab {
                        case .overview:
                            heroToggleCard
                            currentTrackCard
                            quickControlsCard
                        case .bases:
                            databasesCard
                            statsStripCard
                        case .logs:
                            logsCard
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 2)
                    .padding(.bottom, 28)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onReceive(NotificationCenter.default.publisher(for: LibertyDatabase.didUpdateNotification)) { _ in
            stats = LibertyDatabase.shared.stats()
            currentTrack = LibertyDatabase.shared.currentTrackInfo()
            logs = LibertyDatabase.shared.getLogs()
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

    // MARK: - Ambient Liquid Glass Background

    private var ambientBackground: some View {
        ZStack {
            LinearGradient(
                colors: [LiquidTheme.canvasTop, LiquidTheme.canvasBottom],
                startPoint: .top,
                endPoint: .bottom
            )

            Circle()
                .fill(LiquidTheme.gold.opacity(isEnabled ? 0.22 : 0.08))
                .frame(width: 240, height: 240)
                .blur(radius: 65)
                .offset(x: -110, y: -260)

            Circle()
                .fill(LiquidTheme.violet.opacity(0.24))
                .frame(width: 260, height: 260)
                .blur(radius: 75)
                .offset(x: 130, y: -140)

            Circle()
                .fill(LiquidTheme.amber.opacity(0.12))
                .frame(width: 220, height: 220)
                .blur(radius: 70)
                .offset(x: 80, y: 260)
        }
        .ignoresSafeArea()
    }

    // MARK: - Header & Tabs

    private var topHeader: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LiquidTheme.accentGradient)
                    .frame(width: 42, height: 42)
                    .shadow(color: LiquidTheme.amber.opacity(0.45), radius: 10, x: 0, y: 4)
                Image(systemName: "bolt.fill")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(.black)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("YMLiberty")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                HStack(spacing: 6) {
                    Circle()
                        .fill(isEnabled ? LiquidTheme.emerald : Color.gray)
                        .frame(width: 7, height: 7)
                    Text(isEnabled ? "Активен • \(stats.totalUniqueCount) треков" : "Пауза")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(LiquidTheme.textSecondary)
                }
            }

            Spacer()

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 32, height: 32)
                    .background(.ultraThinMaterial)
                    .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 1))
                    .clipShape(Circle())
            }
        }
    }

    private var segmentedTabs: some View {
        HStack(spacing: 4) {
            ForEach(LibertyTab.allCases, id: \.self) { tab in
                let active = selectedTab == tab
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 13, weight: active ? .bold : .medium))
                        .foregroundColor(active ? .black : .white.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            Group {
                                if active {
                                    LiquidTheme.accentGradient
                                } else {
                                    Color.clear
                                }
                            }
                        )
                        .clipShape(Capsule())
                }
            }
        }
        .padding(4)
        .background(.ultraThinMaterial)
        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
        .clipShape(Capsule())
    }

    // MARK: - Overview Tab

    private var heroToggleCard: some View {
        LiquidGlassCard {
            Toggle(isOn: $isEnabled) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Обход цензуры")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                    Text(isEnabled ? "Автоподмена на оригинальные треки" : "Играет стандартный поток Яндекса")
                        .font(.system(size: 12))
                        .foregroundColor(LiquidTheme.textSecondary)
                }
            }
            .tint(LiquidTheme.gold)
            .onChange(of: isEnabled) { newValue in
                LibertyConfig.shared.isEnabled = newValue
            }
        }
    }

    private var currentTrackCard: some View {
        LiquidGlassCard {
            cardHeader("ТЕКУЩИЙ ТРЕК", icon: "waveform")

            VStack(alignment: .leading, spacing: 8) {
                if let title = currentTrack.playingTitle {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 16.5, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(2)
                        if let artist = currentTrack.playingArtist {
                            Text(artist)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(LiquidTheme.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(alignment: .center, spacing: 8) {
                    Text(currentTrack.trackID.map { "ID \($0)" } ?? "Трек не определён")
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(currentTrack.playingTitle == nil ? .white : LiquidTheme.textSecondary)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    Text(currentTrack.statusLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(currentTrack.isReplaced ? LiquidTheme.emerald : .white.opacity(0.85))
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background((currentTrack.isReplaced ? LiquidTheme.emerald : Color.white).opacity(0.14))
                        .overlay(
                            Capsule()
                                .stroke((currentTrack.isReplaced ? LiquidTheme.emerald : Color.white).opacity(0.25), lineWidth: 1)
                        )
                        .clipShape(Capsule())
                }

                if let last = currentTrack.lastReplacedTrackID {
                    let suffix = currentTrack.lastReplacedSource.map { " • \($0)" } ?? ""
                    Text("Последняя подмена: \(last)\(suffix)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(LiquidTheme.emerald.opacity(0.95))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
            }

            if let trackID = currentTrack.trackID {
                HStack(spacing: 8) {
                    glassActionButton(
                        title: currentTrack.hasManualOverride ? "Изменить" : "Свой MP3",
                        icon: "link.badge.plus",
                        tint: LiquidTheme.gold
                    ) {
                        manualURLInput = LibertyConfig.shared.manualOverrideURL(for: trackID) ?? ""
                        showManualURLAlert = true
                    }

                    glassActionButton(
                        title: isSendingReport ? "Шлём..." : "Репорт",
                        icon: "exclamationmark.bubble.fill",
                        tint: Color(red: 0.48, green: 0.72, blue: 1.0)
                    ) {
                        sendReport(for: trackID)
                    }
                    .disabled(isSendingReport)

                    glassActionButton(
                        title: currentTrack.isExcluded ? "Вернуть" : "Скип",
                        icon: currentTrack.isExcluded ? "checkmark.circle" : "nosign",
                        tint: currentTrack.isExcluded ? LiquidTheme.emerald : LiquidTheme.coral
                    ) {
                        LibertyConfig.shared.toggleTrackExclusion(trackID)
                        currentTrack = LibertyDatabase.shared.currentTrackInfo()
                    }
                }
            }

            if let msg = reportStatusMessage {
                Text(msg)
                    .font(.system(size: 12))
                    .foregroundColor(LiquidTheme.textSecondary)
            }
        }
    }

    private var quickControlsCard: some View {
        LiquidGlassCard {
            cardHeader("ЗНАЧОК И СИСТЕМА", icon: "sparkles")

            Toggle(isOn: $enableDebugLogging) {
                Text("Логи в системную консоль")
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundColor(.white)
            }
            .tint(LiquidTheme.gold)
            .onChange(of: enableDebugLogging) { newValue in
                LibertyConfig.shared.enableDebugLogging = newValue
            }

            HStack(spacing: 8) {
                glassActionButton(title: "Сбросить позицию", icon: "arrow.uturn.backward.circle", tint: .white) {
                    onResetPosition()
                }
                glassActionButton(title: "Скрыть значок", icon: "eye.slash", tint: LiquidTheme.coral) {
                    onHideButton()
                    dismiss()
                }
            }
        }
    }

    // MARK: - Bases Tab

    private var statsStripCard: some View {
        LiquidGlassCard {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(stats.totalUniqueCount)")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Text("уникальных треков")
                        .font(.system(size: 12))
                        .foregroundColor(LiquidTheme.textSecondary)
                }
                Spacer()
                if let updated = stats.lastUpdatedAt {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Обновлено")
                            .font(.system(size: 11))
                            .foregroundColor(LiquidTheme.textSecondary)
                        Text(updated, style: .relative)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(LiquidTheme.gold)
                    }
                }
            }
        }
    }

    private var databasesCard: some View {
        LiquidGlassCard {
            cardHeader("ИСТОЧНИКИ БАЗ", icon: "externaldrive.connected.to.line.below")

            sourceRow(title: "YM Liberty DB", subtitle: "gagayhhad-tech", count: stats.ymLibertyCount, isOn: $useYMLibertyDB) {
                LibertyConfig.shared.useYMLibertyDB = $0
            }
            Divider().background(Color.white.opacity(0.08))
            sourceRow(title: "FckCensorData", subtitle: "Hazzz895", count: stats.fckCensorCount, isOn: $useFckCensorDB) {
                LibertyConfig.shared.useFckCensorDB = $0
            }
            Divider().background(Color.white.opacity(0.08))
            sourceRow(title: "YMCustomDB", subtitle: "dmlch1", count: stats.additionalCount, isOn: $useAdditionalDB) {
                LibertyConfig.shared.useAdditionalDB = $0
            }

            HStack(spacing: 8) {
                Button {
                    LibertyDatabase.shared.refreshNow()
                } label: {
                    HStack(spacing: 6) {
                        if stats.isRefreshing {
                            ProgressView().scaleEffect(0.8).tint(.black)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text(stats.isRefreshing ? "Обновление..." : "Обновить базы")
                            .font(.system(size: 13.5, weight: .bold))
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(LiquidTheme.accentGradient)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: LiquidTheme.amber.opacity(0.3), radius: 8, x: 0, y: 4)
                }
                .disabled(stats.isRefreshing)

                Button {
                    LibertyDatabase.shared.clearCacheAndRefresh()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(LiquidTheme.coral)
                        .frame(width: 46, height: 42)
                        .background(LiquidTheme.coral.opacity(0.16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(LiquidTheme.coral.opacity(0.3), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .disabled(stats.isRefreshing)
            }
            .padding(.top, 4)
        }
    }

    // MARK: - Logs Tab

    private var logsCard: some View {
        LiquidGlassCard {
            HStack {
                cardHeader("ТЕРМИНАЛ", icon: "terminal.fill")
                Spacer()
                Button(copiedLogs ? "Готово" : "Копировать") {
                    UIPasteboard.general.string = logs.joined(separator: "\n")
                    copiedLogs = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copiedLogs = false
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(LiquidTheme.gold)
                .disabled(logs.isEmpty)

                Button("Очистить") {
                    LibertyDatabase.shared.clearLogs()
                    logs = []
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(LiquidTheme.coral)
                .disabled(logs.isEmpty)
            }

            if logs.isEmpty {
                Text("Логов пока нет")
                    .font(.system(size: 13))
                    .foregroundColor(LiquidTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(logs.reversed().prefix(80).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(Color(red: 0.86, green: 0.91, blue: 0.98))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.black.opacity(0.28))
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    // MARK: - Reusable Pieces

    private func cardHeader(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(LiquidTheme.gold)
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .tracking(0.9)
                .foregroundColor(LiquidTheme.textSecondary)
        }
    }

    private func sourceRow(
        title: String,
        subtitle: String,
        count: Int,
        isOn: Binding<Bool>,
        onChange: @escaping (Bool) -> Void
    ) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(.white)
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundColor(LiquidTheme.textSecondary)
                }
                Spacer()
                Text("\(count)")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundColor(LiquidTheme.gold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(LiquidTheme.gold.opacity(0.15))
                    .clipShape(Capsule())
            }
        }
        .tint(LiquidTheme.gold)
        .padding(.vertical, 2)
        .onChange(of: isOn.wrappedValue, perform: onChange)
    }

    private func glassActionButton(title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundColor(tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(tint.opacity(0.12))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(tint.opacity(0.24), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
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

private struct LiquidGlassCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .opacity(0.86)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(LiquidTheme.glassBorderGradient, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.32), radius: 14, x: 0, y: 8)
    }
}
