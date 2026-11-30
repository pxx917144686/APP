import SwiftUI
import UIKit

struct MetricDiagnosticsView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var records: [MetricDiagnosticRecord] = []
    @State private var shareFile: ShareFile?

    var body: some View {
        ZStack {
            LiquidGlassBackdrop(animated: false)
                .environmentObject(themeManager)
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("perf_diagnostics_hint".localized)
                        .font(.app(size: 12))
                        .foregroundStyle(themeManager.textSecondary)
                        .padding(.horizontal, 16)

                    if records.isEmpty {
                        Text("perf_diagnostics_empty".localized)
                            .font(.app(size: 14))
                            .foregroundStyle(themeManager.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 60)
                    } else {
                        ForEach(records) { record in
                            recordCard(record)
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            shareFile = ShareFile(url: MetricKitMonitor.exportFileURL())
                        } label: {
                            Label("perf_diagnostics_export".localized, systemImage: "square.and.arrow.up")
                        }

                        Button(role: .destructive) {
                            MetricKitMonitor.clear()
                            records = []
                        } label: {
                            Label("perf_diagnostics_clear".localized, systemImage: "trash")
                        }
                    }
                    .font(.app(size: 14))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
                .padding(.top, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .navigationTitle("perf_diagnostics_title".localized)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { records = MetricKitMonitor.loadRecords() }
        .sheet(item: $shareFile) { file in
            ActivityView(items: [file.url])
        }
    }

    private func recordCard(_ record: MetricDiagnosticRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(record.kind.uppercased())
                    .font(.app(size: 12, weight: .semibold))
                    .foregroundStyle(themeManager.accentColor)

                Spacer()

                Text(Self.timeFormatter.string(from: Date(timeIntervalSince1970: record.timestamp)))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(themeManager.textTertiary)
            }

            if let value = record.durationMs {
                metricLine("perf_diagnostics_duration".localized, String(format: "%.1f ms", value))
            }
            if let value = record.cpuMs {
                metricLine("perf_diagnostics_cpu".localized, String(format: "%.1f ms", value))
            }
            if let value = record.sampledMs {
                metricLine("perf_diagnostics_sampled".localized, String(format: "%.1f ms", value))
            }

            ForEach(record.frames, id: \.self) { frame in
                Text(frame)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(themeManager.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(14)
        .liquidGlassSurface(cornerRadius: AppCorner.r(16), solid: true, showsRim: !themeManager.isDarkMode)
        .fluentCardOutline(cornerRadius: AppCorner.r(16), accent: themeManager.accentColor)
        .padding(.horizontal, 16)
    }

    private func metricLine(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.app(size: 12))
                .foregroundStyle(themeManager.textSecondary)

            Spacer()

            Text(value)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(themeManager.textPrimary)
        }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .medium
        return formatter
    }()
}
