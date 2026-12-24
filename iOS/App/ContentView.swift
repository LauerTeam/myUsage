import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: UsageStore
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            Group {
                if store.baseURLString.isEmpty && store.snapshot == nil {
                    emptySetup
                } else {
                    quotaList
                }
            }
            .navigationTitle("myUsage")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await store.refresh() }
                    } label: {
                        if store.isRefreshing {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(store.isRefreshing)
                    .accessibilityLabel("Aktualisieren")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Einstellungen")
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
                    .environmentObject(store)
            }
            .refreshable { await store.refresh() }
        }
    }

    private var emptySetup: some View {
        VStack(spacing: 16) {
            Image(systemName: "gauge.with.dots.needle.67percent")
                .font(.system(size: 42, weight: .medium))
                .foregroundStyle(.secondary)
            Text("Noch keine Datenquelle")
                .font(.title3.weight(.semibold))
            Text("Trage die HTTPS-Adresse des Macs im Tailnet ein, zum Beispiel https://macmini.tailnet.ts.net.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Button("Einstellungen öffnen") { showSettings = true }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    private var quotaList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                statusBanner
                providerPicker
                if store.visibleQuotas.isEmpty {
                    Text(store.lastError ?? "Keine Kontingente vorhanden.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.top, 24)
                        .frame(maxWidth: .infinity)
                } else {
                    ForEach(store.visibleQuotas) { quota in
                        QuotaCardView(quota: quota, now: store.now)
                    }
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
    }

    private var statusBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(bannerColor)
                    .frame(width: 8, height: 8)
                Text(bannerTitle)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let fetched = store.snapshot?.fetchedAt {
                    Text("Stand \(TimeFormat.clock(fetched))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let error = store.lastError {
                Text(store.isOffline ? "Offline · letzte Werte bleiben sichtbar. \(error)" : error)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let generated = store.snapshot?.payload.generatedAt {
                Text("Export \(TimeFormat.relativeAgo(generated, now: store.now))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private var bannerColor: Color {
        if store.snapshot == nil { return .red }
        if store.isOffline { return .orange }
        if let generated = store.snapshot?.payload.generatedAt,
           store.now.timeIntervalSince(generated) > QuotaFreshness.staleAfter {
            return .orange
        }
        return UsageTheme.green
    }

    private var bannerTitle: String {
        if store.snapshot == nil { return "Keine Daten" }
        if store.isOffline { return "Zwischenspeicher" }
        if let generated = store.snapshot?.payload.generatedAt,
           store.now.timeIntervalSince(generated) > QuotaFreshness.staleAfter {
            return "Daten veraltet"
        }
        return "Aktuell"
    }

    @ViewBuilder
    private var providerPicker: some View {
        if store.providers.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    providerChip(title: "Alle", selected: store.selectedProvider == nil) {
                        store.setProvider(nil)
                    }
                    ForEach(store.providers, id: \.self) { name in
                        providerChip(title: name, selected: store.selectedProvider == name) {
                            store.setProvider(name)
                        }
                    }
                }
            }
        }
    }

    private func providerChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if title != "Alle" {
                    Image(systemName: UsageTheme.symbol(for: title))
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                Capsule().fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
            )
            .overlay(
                Capsule().strokeBorder(selected ? Color.accentColor.opacity(0.5) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
