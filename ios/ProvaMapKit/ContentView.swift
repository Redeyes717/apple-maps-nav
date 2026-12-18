import SwiftUI

enum ScreenFormat: String, CaseIterable, Identifiable {
    case full = "Pieno"
    case carPlay = "800×480"
    case wide = "1920×720"

    var id: String { rawValue }

    var ratio: CGFloat? {
        switch self {
        case .full: return nil
        case .carPlay: return 800.0 / 480.0
        case .wide: return 1920.0 / 720.0
        }
    }
}

struct MapContainer: UIViewRepresentable {
    let guide: GuideModel

    func makeUIView(context: Context) -> UIView { guide.container }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct ContentView: View {
    @ObservedObject var guide: GuideModel
    @State private var format = ScreenFormat.full
    @State private var fullScreen = false

    var body: some View {
        GeometryReader { proxy in
            let sideBySide = proxy.size.width > proxy.size.height
            let layout = sideBySide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                stage
                if !fullScreen {
                    ControlsView(guide: guide, format: $format)
                        .frame(width: sideBySide ? min(360, proxy.size.width * 0.42) : nil,
                               height: sideBySide ? nil : proxy.size.height * 0.5)
                }
            }
        }
        .onAppear { guide.start() }
    }

    private var stage: some View {
        GeometryReader { proxy in
            let size = fitted(in: proxy.size)
            MapContainer(guide: guide)
                .frame(width: size.width, height: size.height)
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .background(Color.black)
        .overlay(alignment: .topLeading) { readout.padding(10) }
        .overlay(alignment: .topTrailing) {
            Button(fullScreen ? "Mostra controlli" : "Schermo intero") { fullScreen.toggle() }
                .buttonStyle(.borderedProminent)
                .padding(10)
        }
    }

    private func fitted(in available: CGSize) -> CGSize {
        guard let ratio = format.ratio else { return available }
        let width = min(available.width, available.height * ratio)
        return CGSize(width: width, height: width / ratio)
    }

    private var readout: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Tilt: chiesto \(Int(guide.pitch))°, concesso \(guide.grantedPitch, specifier: "%.1f")°")
                .foregroundStyle(guide.grantedPitch < guide.pitch - 1 ? Color.orange : Color.primary)
            Text("Distanza: \(Int(guide.grantedDistance)) m")
            if let message = guide.message { Text(message) }
            if guide.measuring { Text("Misura in corso…") }
        }
        .font(.footnote.monospacedDigit())
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct ControlsView: View {
    @ObservedObject var guide: GuideModel
    @Binding var format: ScreenFormat

    var body: some View {
        Form {
            Section("Camera") {
                slider("Distanza", value: $guide.distance, in: 60...1500, step: 10, text: "\(Int(guide.distance)) m")
                slider("Tilt", value: $guide.pitch, in: 0...89, step: 1, text: "\(Int(guide.pitch))°")
                slider("Posizione della freccia", value: $guide.arrowPosition, in: 50...85, step: 1,
                       text: "\(Int(guide.arrowPosition))% dall’alto")
            }
            Section("Percorso") {
                Toggle("Linea del percorso", isOn: $guide.showRoute)
                if guide.showRoute {
                    slider("Larghezza", value: $guide.routeWidth, in: 2...30, step: 1, text: "\(Int(guide.routeWidth)) pt")
                }
                Picker("Città", selection: $guide.demo) {
                    ForEach(DemoRoute.allCases) { Text($0.rawValue).tag($0) }
                }
                slider("Velocità", value: $guide.speed, in: 0...130, step: 5, text: "\(Int(guide.speed)) km/h")
                Button(guide.playing ? "Pausa" : "Avvia") { guide.playing.toggle() }
                Button("Ricomincia") { guide.restart() }
            }
            .disabled(guide.measuring)
            Section {
                Toggle("Rilievo ed edifici 3D realistici", isOn: $guide.elevation)
                Picker("Mappa", selection: $guide.look) {
                    ForEach(MapLook.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle("Notte", isOn: $guide.night)
                Picker("Schermo", selection: $format) {
                    ForEach(ScreenFormat.allCases) { Text($0.rawValue).tag($0) }
                }
            } header: {
                Text("Mappa")
            } footer: {
                Text("MapKit non permette di aumentare l’altezza del rilievo: si può solo accendere o spegnere.")
            }
            Section {
                Button(guide.measuring ? "Misura in corso…" : "Misura tilt massimo e field of view") {
                    Task { await guide.measure() }
                }
                .disabled(guide.measuring)
                if let fov = guide.fieldOfView {
                    LabeledContent("Field of view verticale") { Text("\(fov.vertical, specifier: "%.1f")°") }
                    LabeledContent("Field of view orizzontale") { Text("\(fov.horizontal, specifier: "%.1f")°") }
                }
                ForEach(guide.pitchResults) { result in
                    LabeledContent("Chiesti \(Int(result.requestedDistance)) m, ottenuti \(Int(result.distance)) m") {
                        Text("\(result.pitch, specifier: "%.1f")°")
                    }
                }
            } header: {
                Text("Limiti reali di MapKit")
            } footer: {
                Text("Dura circa 15 secondi. I valori possono cambiare con la città, il tipo di mappa e il formato dello schermo.")
            }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>,
                        step: Double, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(text).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step) { Text(title) }
        }
    }
}
