import Network
import Observation

/// Whether the current connection costs the person money or is asked to be light (cellular, hotspot, Low Data Mode).
/// It only watches the connection's kind. Nothing is sent.
@Observable @MainActor
final class NetworkCost {
    static let shared = NetworkCost()

    /// Until the first report arrives, assume the costly case so a video never starts on cellular by mistake.
    private(set) var isExpensive = true
    private(set) var isConstrained = false
    /// There is a connection. Assumed until the first report.
    private(set) var isOnline = true

    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let expensive = path.isExpensive
            let constrained = path.isConstrained
            let online = path.status == .satisfied
            Task { @MainActor in
                self?.isExpensive = expensive
                self?.isConstrained = constrained
                self?.isOnline = online
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.nicojan.makeroom.network-cost"))
    }

    /// Reads the live state with the person's own settings.
    func allowsAutoplay(systemAllows: Bool, onCellular: Bool) -> Bool {
        AutoplayPolicy.allows(
            systemAllows: systemAllows, expensive: isExpensive, constrained: isConstrained, onCellularSetting: onCellular)
    }
}

/// When a video may start playing by itself (always muted).
enum AutoplayPolicy {
    /// The system's "Auto-Play Video Previews" must be on. On an expensive or constrained connection it plays
    /// only when the person turned on autoplay for cellular.
    static func allows(systemAllows: Bool, expensive: Bool, constrained: Bool, onCellularSetting: Bool) -> Bool {
        guard systemAllows else { return false }
        return (!expensive && !constrained) || onCellularSetting
    }
}
