import Foundation
import CoreLocation

struct WorkshopApplicationLocationError: LocalizedError {
    let code: String
    let message: String
    var errorDescription: String? { message }
    static func unavailable(_ message: String) -> Self { .init(code: "location_unavailable", message: message) }
}

/// A weather/location-service result, not an address or a precise track.
struct WorkshopApplicationLocationFix {
    let latitude: Double
    let longitude: Double
    let accuracy: Double
    let timestamp: Date

    func json(now: Date = Date()) throws -> WorkshopJSON {
        let age = now.timeIntervalSince(timestamp)
        guard latitude.isFinite, longitude.isFinite, (-90...90).contains(latitude), (-180...180).contains(longitude),
              accuracy.isFinite, accuracy >= 0, accuracy <= 50_000, age.isFinite, (-30...300).contains(age) else {
            throw WorkshopApplicationLocationError.unavailable("暂时没有足够新且可用的位置，请重试或搜索城市。")
        }
        return .object(["latitude": .number((latitude * 100).rounded() / 100),
            "longitude": .number((longitude * 100).rounded() / 100),
            "accuracyMeters": .number(max(accuracy, 1000)), "timestamp": .number(timestamp.timeIntervalSince1970 * 1000),
            "coarse": .bool(true), "city": .null, "region": .null, "country": .null,
            "countryCode": .null, "timezone": .null])
    }
}

@MainActor protocol WorkshopApplicationLocationProvider: AnyObject {
    var completion: ((Result<WorkshopApplicationLocationFix, Error>) -> Void)? { get set }
    func request()
    func cancel()
}

/// OS services are constructed only after an authorized foreground bridge call.
/// The factory is injectable so tests never construct CLLocationManager.
@MainActor final class WorkshopApplicationLocation {
    private let makeProvider: @MainActor () -> any WorkshopApplicationLocationProvider
    private let timeout: Duration
    private var provider: (any WorkshopApplicationLocationProvider)?
    private var continuation: CheckedContinuation<WorkshopJSON, Error>?
    private var token: UUID?
    private var deadline: Task<Void, Never>?
    private var cached: (Date, WorkshopApplicationLocationFix)?

    init(providerFactory: @escaping @MainActor () -> any WorkshopApplicationLocationProvider = { WorkshopCoreLocationProvider() }, timeout: Duration = .seconds(20)) {
        makeProvider = providerFactory; self.timeout = timeout
    }
    func current() async throws -> WorkshopJSON {
        try Task.checkCancellation()
        guard continuation == nil else { throw WorkshopApplicationLocationError.unavailable("正在获取位置，请稍候。") }
        if let cached, Date().timeIntervalSince(cached.0) < 30, let value = try? cached.1.json() { return value }
        let id = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { next in
                guard !Task.isCancelled else { next.resume(throwing: CancellationError()); return }
                continuation = next; token = id
                let source = makeProvider(); provider = source
                source.completion = { [weak self] result in self?.finish(result, id: id) }
                deadline = Task { @MainActor [weak self] in
                    do { try await Task.sleep(for: self?.timeout ?? .seconds(20)); try Task.checkCancellation() } catch { return }
                    self?.finish(.failure(WorkshopApplicationLocationError(code: "location_timeout", message: "定位超时，可重试或搜索城市。")), id: id)
                }
                source.request()
            }
        } onCancel: { Task { @MainActor [weak self] in self?.cancel(id: id) } }
    }
    func cancel() {
        cached = nil
        if let token { cancel(id: token) }
    }
    private func cancel(id: UUID) { finish(.failure(CancellationError()), id: id) }
    private func finish(_ result: Result<WorkshopApplicationLocationFix, Error>, id: UUID) {
        guard token == id, let next = continuation else { return }
        continuation = nil; token = nil
        deadline?.cancel(); deadline = nil
        provider?.completion = nil; provider?.cancel(); provider = nil
        do {
            let fix = try result.get(), json = try fix.json()
            cached = (Date(), fix); next.resume(returning: json)
        } catch { next.resume(throwing: error) }
    }
}

@MainActor private final class WorkshopCoreLocationProvider: NSObject, @preconcurrency CLLocationManagerDelegate, WorkshopApplicationLocationProvider {
    var completion: ((Result<WorkshopApplicationLocationFix, Error>) -> Void)?
    private var manager: CLLocationManager?
    private var requestedFix = false
    func request() {
        let manager = CLLocationManager()
        self.manager = manager; manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        proceed(manager)
    }
    func cancel() {
        manager?.stopUpdatingLocation(); manager?.delegate = nil; manager = nil
        requestedFix = false
    }
    private func proceed(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            guard !requestedFix else { return }; requestedFix = true; manager.requestLocation()
        case .denied, .restricted:
            completion?(.failure(WorkshopApplicationLocationError(code: "location_denied", message: "定位未获允许。你可以在系统设置的隐私与安全性中开启定位，或直接搜索城市。")))
        @unknown default:
            completion?(.failure(WorkshopApplicationLocationError.unavailable("此系统暂不支持定位，请搜索城市。")))
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard self.manager === manager else { return }; proceed(manager)
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard self.manager === manager else { return }
        guard let location = locations.filter({ $0.horizontalAccuracy >= 0 }).max(by: { $0.timestamp < $1.timestamp }) else {
            completion?(.failure(WorkshopApplicationLocationError.unavailable("暂时无法取得位置，请搜索城市。"))); return
        }
        completion?(.success(.init(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
            accuracy: location.horizontalAccuracy, timestamp: location.timestamp)))
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard self.manager === manager else { return }
        let denied = (error as? CLError)?.code == .denied
        completion?(.failure(WorkshopApplicationLocationError(code: denied ? "location_denied" : "location_unavailable",
            message: denied ? "系统定位服务已关闭或权限被拒绝，请开启定位或搜索城市。" : "暂时无法定位，请重试或搜索城市。")))
    }
}
