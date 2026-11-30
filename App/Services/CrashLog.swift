import Foundation
import MetricKit
import UIKit

// MARK: - Build 10: our own free crash log (owner-approved, no paid service)
//
// iOS hands the app its crash / hang / disk-write diagnostics through MetricKit (usually on the next launch).
// Each payload goes to the relay's /crash endpoint with the anonymous device id, app version and iOS version,
// nothing else. A payload that cannot be sent waits on disk and is retried on the next launch.

final class CrashLog: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashLog()
    private let pendingDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("crash-pending", isDirectory: true)

    func start() {
        try? FileManager.default.createDirectory(at: pendingDir, withIntermediateDirectories: true)
        MXMetricManager.shared.add(self)
        Task.detached(priority: .background) { await self.flush() }
    }

    /// Build 16: daily MetricKit metrics (hitch rate, CPU, hang time, launch) go to the perf recorder (TestFlight only).
    func didReceive(_ payloads: [MXMetricPayload]) {
        for p in payloads { PerfRecorder.shared.metricKit("mx", p.jsonRepresentation()) }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for p in payloads {
            // Build 16: hang / CPU / disk diagnostics (with their call-stack trees) also feed the speed report.
            PerfRecorder.shared.metricKit("mxdiag", p.jsonRepresentation())
            let kind = !(p.crashDiagnostics ?? []).isEmpty ? "crash" : !(p.hangDiagnostics ?? []).isEmpty ? "hang" : "diagnostic"
            let rec: [String: Any] = ["kind": kind, "payload": (try? JSONSerialization.jsonObject(with: p.jsonRepresentation())) ?? [:]]
            if let d = try? JSONSerialization.data(withJSONObject: rec) {
                try? d.write(to: pendingDir.appendingPathComponent(UUID().uuidString + ".json"), options: .atomic)
            }
        }
        Task.detached(priority: .background) { await self.flush() }
    }

    private func flush() async {
        guard let files = try? FileManager.default.contentsOfDirectory(at: pendingDir, includingPropertiesForKeys: nil) else { return }
        let info = Bundle.main.infoDictionary
        let app = info?["CFBundleShortVersionString"] as? String ?? "", build = info?["CFBundleVersion"] as? String ?? ""
        let os = await MainActor.run { UIDevice.current.systemVersion }
        let device = await MainActor.run { RelayClient.shared.deviceId }
        for f in files.prefix(10) {
            guard let d = try? Data(contentsOf: f), d.count < 250_000, var rec = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else {
                try? FileManager.default.removeItem(at: f); continue
            }
            rec["device"] = device; rec["app"] = app; rec["build"] = build; rec["os"] = "iOS " + os
            let body = rec
            let ok = await RelayClient.shared.post("crash", body) != nil
            if ok { try? FileManager.default.removeItem(at: f) }
        }
    }
}
