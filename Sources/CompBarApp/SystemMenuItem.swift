enum SystemMenuItem: String, CaseIterable, Identifiable, Codable {
    case wifi
    case sound
    case bluetooth
    case battery
    case displays
    case screenMirroring

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wifi: "Wi-Fi"
        case .sound: "Громкость"
        case .bluetooth: "Bluetooth"
        case .battery: "Аккумулятор"
        case .displays: "Дисплей"
        case .screenMirroring: "Повтор экрана"
        }
    }

    var symbolName: String {
        switch self {
        case .wifi: "wifi"
        case .sound: "speaker.wave.2"
        case .bluetooth: "bluetooth"
        case .battery: "battery.100percent"
        case .displays: "display"
        case .screenMirroring: "rectangle.on.rectangle"
        }
    }

    // MBSystemItemIdentifier values in MenuBarClientCore on macOS 27.
    var visibilityIdentifier: Int {
        switch self {
        case .battery: 0
        case .bluetooth: 1
        case .displays: 3
        case .sound: 5
        case .wifi: 6
        case .screenMirroring: 7
        }
    }
}
