import SwiftUI

struct LaunchAtLoginSetting: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Toggle("Klarzeile beim Anmelden starten", isOn: launchAtLoginBinding)

            Text("Startet unauffällig in der Menüleiste und bereitet deine ausgewählten Modelle vor.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if model.launchAtLoginStatus == .requiresApproval {
                HStack {
                    Label("Freigabe in den Systemeinstellungen erforderlich", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Button("Anmeldeobjekte öffnen", action: model.openLoginItemSettings)
                        .buttonStyle(.link)
                }
            } else if model.launchAtLoginStatus == .unavailable {
                Text("Die Startoption ist für diese App-Installation nicht verfügbar.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            if let error = model.lastLaunchAtLoginError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                model.refreshLaunchAtLoginStatus()
            }
        }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { model.launchAtLoginEnabled },
            set: { isEnabled in
                model.setLaunchAtLoginEnabled(isEnabled)
            }
        )
    }
}
