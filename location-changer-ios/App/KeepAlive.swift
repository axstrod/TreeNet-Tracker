import AVFoundation
import CoreLocation
import UserNotifications

/// Keeps the app running in the background while a spot is held. iOS would otherwise pause it within seconds,
/// and the phone's real location would come back.
@MainActor
final class KeepAlive: NSObject, CLLocationManagerDelegate {
    private let location = CLLocationManager()
    private var player: AVAudioPlayer?
    private var isOn = false

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        location.pausesLocationUpdatesAutomatically = false
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
    }

    func start() {
        guard !isOn else { return }
        isOn = true
        if location.authorizationStatus == .notDetermined { location.requestWhenInUseAuthorization() }
        update()
        #if DEBUG
        if Demo.current != nil { return }  // the question would cover the screenshots
        #endif
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func stop() {
        isOn = false
        location.stopUpdatingLocation()
        stopSilence()
    }

    func notify(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "location", content: content, trigger: nil))
    }

    /// Location updates keep the app awake by themselves. Silent sound does it too but uses more battery, so it only
    /// plays without location access.
    private func update() {
        guard isOn else { return }
        if [.authorizedAlways, .authorizedWhenInUse].contains(location.authorizationStatus) {
            location.allowsBackgroundLocationUpdates = true
            location.startUpdatingLocation()
            stopSilence()
        } else {
            playSilence()
        }
    }

    private func stopSilence() {
        guard player != nil else { return }
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Mixes with other apps' sound.
    private func playSilence() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        if player == nil {
            player = try? AVAudioPlayer(data: Self.silence)
            player?.numberOfLoops = -1
        }
        player?.play()
    }

    /// One second of silence as a WAV file.
    private static let silence: Data = {
        let rate: UInt32 = 8000
        let samples = Data(count: Int(rate) * 2)
        func bytes<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        var wav = Data("RIFF".utf8) + bytes(UInt32(36 + samples.count)) + Data("WAVEfmt ".utf8)
        wav += bytes(UInt32(16)) + bytes(UInt16(1)) + bytes(UInt16(1)) + bytes(rate) + bytes(rate * 2)
        wav += bytes(UInt16(2)) + bytes(UInt16(16)) + Data("data".utf8) + bytes(UInt32(samples.count))
        return wav + samples
    }()

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { update() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
