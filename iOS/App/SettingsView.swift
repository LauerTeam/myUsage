import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: UsageStore
    @Environment(\.dismiss) private var dismiss
    @State private var draftURL = ""
    @State private var urlError: String?
    @State private var savedHint = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://macmini.tailnet.ts.net", text: $draftURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    if let urlError {
                        Text(urlError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    Button("Adresse speichern und laden") {
                        saveAndRefresh()
                    }
                    if savedHint {
                        Text("Gespeichert.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Tailscale Serve")
                } footer: {
                    Text("Nur HTTPS-Adressen auf .ts.net. Die App lädt danach /usage.json und folgt keinen Weiterleitungen. Tailscale muss auf dem iPhone verbunden sein.")
                }

                Section {
                    if let quotas = store.payload?.quotas, !quotas.isEmpty {
                        ForEach(quotas) { quota in
                            Toggle(isOn: Binding(
                                get: { store.isQuotaSelected(quota.id) },
                                set: { on in
                                    store.setQuotaSelected(quota.id, enabled: on, allIDs: quotas.map(\.id))
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(quota.provider) \(quota.label)")
                                    Text(TimeFormat.freshnessLine(for: quota, now: store.now))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    } else {
                        Text("Sobald Daten geladen sind, kannst du Kontingente für die Widgets wählen.")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Widgets")
                } footer: {
                    Text("Das kleine Widget zeigt das erste gewählte Kontingent. Das mittlere Widget zeigt die gewählten Kontingente in dieser Reihenfolge.")
                }

                Section("Daten") {
                    LabeledContent("App-Gruppe", value: AppGroup.identifier)
                    if let fetched = store.snapshot?.fetchedAt {
                        LabeledContent("Letzter Abruf", value: TimeFormat.relativeAgo(fetched, now: store.now))
                    }
                    Button("Jetzt aktualisieren") {
                        Task { await store.refresh() }
                    }
                    .disabled(store.isRefreshing)
                }

                Section("Über") {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")
                    Text("Zeigt die T3-Nutzungslimits vom Mac. Gestaltung nach der macOS-App myUsage und Claude Usage Tracker (MIT).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .onAppear {
                draftURL = store.baseURLString
            }
        }
    }

    private func saveAndRefresh() {
        do {
            try store.saveBaseURL(draftURL)
            draftURL = store.baseURLString
            urlError = nil
            savedHint = true
            Task { await store.refresh() }
        } catch {
            urlError = error.localizedDescription
            savedHint = false
        }
    }
}
