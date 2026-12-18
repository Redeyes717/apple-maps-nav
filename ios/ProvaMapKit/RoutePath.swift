import CoreLocation
import MapKit

/// Percorso con distanze progressive, per sapere dove si è dopo tot metri.
struct RoutePath {
    let points: [MKMapPoint]
    let cumulative: [CLLocationDistance]

    var length: CLLocationDistance { cumulative.last ?? 0 }

    init?(polyline: MKPolyline) {
        guard polyline.pointCount > 1 else { return nil }
        let raw = polyline.points()
        var points: [MKMapPoint] = []
        var cumulative: [CLLocationDistance] = []
        for index in 0..<polyline.pointCount {
            let point = raw[index]
            if let previous = points.last, let total = cumulative.last {
                cumulative.append(total + previous.distance(to: point))
            } else {
                cumulative.append(0)
            }
            points.append(point)
        }
        guard let total = cumulative.last, total > 0 else { return nil }
        self.points = points
        self.cumulative = cumulative
    }

    func point(at distance: CLLocationDistance) -> MKMapPoint {
        let target = min(max(distance, 0), length)
        var low = 1
        var high = points.count - 1
        while low < high {
            let middle = (low + high) / 2
            if cumulative[middle] < target { low = middle + 1 } else { high = middle }
        }
        let start = points[low - 1]
        let end = points[low]
        let segment = cumulative[low] - cumulative[low - 1]
        let t = segment > 0 ? (target - cumulative[low - 1]) / segment : 0
        return MKMapPoint(x: start.x + (end.x - start.x) * t,
                          y: start.y + (end.y - start.y) * t)
    }

    /// Direzione in gradi dal nord, calcolata un po' avanti per anticipare le curve.
    func heading(at distance: CLLocationDistance) -> CLLocationDirection {
        let base = min(distance, max(length - 25, 0))
        let from = point(at: base - 4)
        let to = point(at: base + 20)
        return atan2(to.x - from.x, -(to.y - from.y)) * 180 / .pi
    }
}
