import Combine
import MapKit
import UIKit

enum DemoRoute: String, CaseIterable, Identifiable {
    case rieti = "Rieti"
    case roma = "Roma"
    case londra = "Londra"

    var id: String { rawValue }

    var start: CLLocationCoordinate2D {
        switch self {
        case .rieti: return CLLocationCoordinate2D(latitude: 42.4040, longitude: 12.8605)
        case .roma: return CLLocationCoordinate2D(latitude: 41.9009, longitude: 12.5020)
        case .londra: return CLLocationCoordinate2D(latitude: 51.5054, longitude: -0.0235)
        }
    }

    var end: CLLocationCoordinate2D {
        switch self {
        case .rieti: return CLLocationCoordinate2D(latitude: 42.3930, longitude: 12.8800)
        case .roma: return CLLocationCoordinate2D(latitude: 41.8860, longitude: 12.5060)
        case .londra: return CLLocationCoordinate2D(latitude: 51.5130, longitude: -0.0890)
        }
    }
}

enum MapLook: String, CaseIterable, Identifiable {
    case standard = "Standard"
    case satellite = "Satellite"

    var id: String { rawValue }
}

struct PitchResult: Identifiable {
    let requestedDistance: Double
    let distance: Double
    let pitch: Double

    var id: Double { requestedDistance }
}

struct FieldOfView {
    let vertical: Double
    let horizontal: Double
}

@MainActor
final class GuideModel: NSObject, ObservableObject {
    // Comandi
    @Published var distance = 200.0
    @Published var pitch = 65.0
    @Published var arrowPosition = 72.0
    @Published var speed = 50.0
    @Published var playing = true
    @Published var night = false
    @Published var showRoute = true { didSet { updateRouteStyle() } }
    @Published var routeWidth = 8.0 { didSet { updateRouteStyle() } }
    @Published var elevation = true { didSet { applyLook() } }
    @Published var look = MapLook.standard { didSet { applyLook() } }
    @Published var demo = DemoRoute.rieti { didSet { loadRoute() } }

    // Valori letti da MapKit
    @Published private(set) var grantedPitch = 0.0
    @Published private(set) var grantedDistance = 0.0
    @Published private(set) var pitchResults: [PitchResult] = []
    @Published private(set) var fieldOfView: FieldOfView?
    @Published private(set) var measuring = false
    @Published private(set) var message: String?

    let container = UIView()
    private let mapView = MKMapView()
    private let arrow = ArrowView(frame: CGRect(x: 0, y: 0, width: 58, height: 66))
    private var displayLink: CADisplayLink?
    private var path: RoutePath?
    private var polyline: MKPolyline?
    private var travelled = 0.0
    private var course = 0.0
    private var lastTime: CFTimeInterval = 0
    private var lastRead: CFTimeInterval = 0
    private var loadTask: Task<Void, Never>?

    override init() {
        super.init()
        container.clipsToBounds = true
        mapView.frame = container.bounds
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mapView.delegate = self
        mapView.insetsLayoutMarginsFromSafeArea = false
        mapView.isScrollEnabled = false
        mapView.isZoomEnabled = false
        mapView.isRotateEnabled = false
        mapView.isPitchEnabled = true
        mapView.showsCompass = false
        container.addSubview(mapView)
        arrow.isUserInteractionEnabled = false
        container.addSubview(arrow)
        applyLook()
        loadRoute()
    }

    func start() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func restart() {
        travelled = 0
        course = path?.heading(at: 0) ?? 0
    }

    // MARK: - Percorso

    private func loadRoute() {
        loadTask?.cancel()
        if let polyline { mapView.removeOverlay(polyline) }
        polyline = nil
        path = nil
        message = "Calcolo il percorso…"

        let selected = demo
        mapView.camera = MKMapCamera(lookingAtCenter: selected.start, fromDistance: distance,
                                     pitch: CGFloat(pitch), heading: 0)

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: selected.start))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: selected.end))
        request.transportType = .automobile

        loadTask = Task { [weak self] in
            do {
                let response = try await MKDirections(request: request).calculate()
                guard let self, !Task.isCancelled else { return }
                guard let route = response.routes.first, let path = RoutePath(polyline: route.polyline) else {
                    self.message = "Nessun percorso trovato per \(selected.rawValue)."
                    return
                }
                self.path = path
                self.polyline = route.polyline
                self.mapView.addOverlay(route.polyline, level: .aboveRoads)
                self.restart()
                self.message = nil
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.message = "Percorso non disponibile: \(error.localizedDescription)"
            }
        }
    }

    private func updateRouteStyle() {
        guard let polyline, let renderer = mapView.renderer(for: polyline) as? MKPolylineRenderer else { return }
        renderer.lineWidth = CGFloat(routeWidth)
        renderer.alpha = showRoute ? 1 : 0
        renderer.setNeedsDisplay()
    }

    private func applyLook() {
        switch look {
        case .standard:
            let configuration = MKStandardMapConfiguration(elevationStyle: elevation ? .realistic : .flat)
            configuration.pointOfInterestFilter = .excludingAll
            mapView.preferredConfiguration = configuration
        case .satellite:
            mapView.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: elevation ? .realistic : .flat)
        }
    }

    // MARK: - Camera

    @objc private func tick(_ link: CADisplayLink) {
        let delta = lastTime > 0 ? min(link.timestamp - lastTime, 0.1) : 0
        lastTime = link.timestamp
        guard !measuring, let path, container.bounds.height > 0 else { return }

        if playing {
            travelled += speed / 3.6 * delta
            if travelled >= path.length { restart() }
        }
        let difference = (path.heading(at: travelled) - course + 540)
            .truncatingRemainder(dividingBy: 360) - 180
        course += difference * (1 - exp(-delta * 3))
        let coordinate = path.point(at: travelled).coordinate

        setTopMargin(container.bounds.height * CGFloat(2 * arrowPosition / 100 - 1))
        mapView.camera = camera(at: coordinate, distance: distance, pitch: pitch, heading: course)

        // La freccia segue il punto vero sulla mappa, non una posizione supposta.
        let position = mapView.convert(coordinate, toPointTo: container)
        arrow.isHidden = false
        if position.x.isFinite, position.y.isFinite { arrow.center = position }

        if link.timestamp - lastRead > 0.3 {
            lastRead = link.timestamp
            readCamera()
            arrow.tilt(degrees: grantedPitch)
        }
    }

    private func camera(at center: CLLocationCoordinate2D, distance: Double,
                        pitch: Double, heading: Double) -> MKMapCamera {
        var normalized = heading.truncatingRemainder(dividingBy: 360)
        if normalized < 0 { normalized += 360 }
        return MKMapCamera(lookingAtCenter: center, fromDistance: distance,
                           pitch: CGFloat(pitch), heading: normalized)
    }

    private func setTopMargin(_ top: CGFloat) {
        if abs(mapView.layoutMargins.top - top) > 0.5 || mapView.layoutMargins.left != 0 {
            mapView.layoutMargins = UIEdgeInsets(top: top, left: 0, bottom: 0, right: 0)
        }
    }

    private func readCamera() {
        let current = mapView.camera
        let newPitch = Double(current.pitch)
        let newDistance = current.centerCoordinateDistance
        if abs(newPitch - grantedPitch) > 0.1 { grantedPitch = newPitch }
        if abs(newDistance - grantedDistance) > 1 { grantedDistance = newDistance }
    }

    // MARK: - Misure

    /// Chiede quasi 90° a varie distanze e registra quanto MapKit concede.
    /// Misura anche il field of view, guardando dall'alto da 1000 m.
    func measure() async {
        guard !measuring else { return }
        measuring = true
        defer { measuring = false }
        pitchResults = []
        fieldOfView = nil
        arrow.isHidden = true
        setTopMargin(0)
        let center = path?.point(at: travelled).coordinate ?? demo.start

        mapView.camera = camera(at: center, distance: 1000, pitch: 0, heading: 0)
        try? await Task.sleep(for: .seconds(1.5))
        fieldOfView = readFieldOfView()

        for requested in [100.0, 150, 200, 300, 400, 600, 800, 1000, 1500] {
            mapView.camera = camera(at: center, distance: requested, pitch: 0, heading: 0)
            try? await Task.sleep(for: .seconds(0.4))
            mapView.camera = camera(at: center, distance: requested, pitch: 89, heading: 0)
            try? await Task.sleep(for: .seconds(1))
            let current = mapView.camera
            pitchResults.append(PitchResult(requestedDistance: requested,
                                            distance: current.centerCoordinateDistance,
                                            pitch: Double(current.pitch)))
        }
    }

    private func readFieldOfView() -> FieldOfView? {
        let bounds = mapView.bounds
        let cameraDistance = mapView.camera.centerCoordinateDistance
        guard cameraDistance > 0, mapView.camera.pitch < 1, bounds.width > 0, bounds.height > 0 else { return nil }
        func metres(_ a: CGPoint, _ b: CGPoint) -> Double {
            MKMapPoint(mapView.convert(a, toCoordinateFrom: mapView))
                .distance(to: MKMapPoint(mapView.convert(b, toCoordinateFrom: mapView)))
        }
        func angle(_ size: Double) -> Double { 2 * atan(size / 2 / cameraDistance) * 180 / .pi }
        let height = metres(CGPoint(x: bounds.midX, y: bounds.minY), CGPoint(x: bounds.midX, y: bounds.maxY))
        let width = metres(CGPoint(x: bounds.minX, y: bounds.midY), CGPoint(x: bounds.maxX, y: bounds.midY))
        guard height.isFinite, width.isFinite else { return nil }
        return FieldOfView(vertical: angle(height), horizontal: angle(width))
    }
}

extension GuideModel: MKMapViewDelegate {
    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
        let renderer = MKPolylineRenderer(polyline: line)
        renderer.strokeColor = UIColor.systemBlue
        renderer.lineWidth = CGFloat(routeWidth)
        renderer.lineCap = .round
        renderer.lineJoin = .round
        renderer.alpha = showRoute ? 1 : 0
        return renderer
    }
}

/// Freccia di guida, inclinata come la mappa.
final class ArrowView: UIView {
    override class var layerClass: AnyClass { CAShapeLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        guard let shape = layer as? CAShapeLayer else { return }
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 29, y: 4))
        path.addLine(to: CGPoint(x: 54, y: 60))
        path.addLine(to: CGPoint(x: 29, y: 47))
        path.addLine(to: CGPoint(x: 4, y: 60))
        path.close()
        shape.path = path.cgPath
        shape.fillColor = UIColor.systemBlue.cgColor
        shape.strokeColor = UIColor.white.cgColor
        shape.lineWidth = 5
        shape.lineJoin = .round
        shape.shadowOpacity = 0.35
        shape.shadowRadius = 3
        shape.shadowOffset = CGSize(width: 0, height: 3)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non usato") }

    func tilt(degrees: Double) {
        var transform = CATransform3DIdentity
        transform.m34 = -1 / 260
        layer.transform = CATransform3DRotate(transform, CGFloat(min(degrees, 68) * .pi / 180), 1, 0, 0)
    }
}
