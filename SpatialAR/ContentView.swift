import SwiftUI
import RealityKit
import ARKit

struct ContentView: View {
    @State private var showControls = false
    @State private var resetTrigger = 0
    @State private var dropCardTrigger = 0
    @State private var statusText = "Move phone gently to map room"

    var body: some View {
        ZStack {
            ARViewContainer(
                resetTrigger: resetTrigger,
                dropCardTrigger: dropCardTrigger,
                statusText: $statusText
            )
            .ignoresSafeArea()

            VStack {
                Text(statusText)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 1))
                    .padding(.top, 16)
                Spacer()
            }

            // Minimal bottom-right ↑ menu (matches user preference)
            VStack {
                Spacer()
                HStack(alignment: .bottom, spacing: 10) {
                    Spacer()
                    if showControls {
                        HStack(spacing: 8) {
                            Button("Place Window") {
                                dropCardTrigger += 1
                            }
                            .buttonStyle(GlassPillStyle())

                            Button("Reset") {
                                resetTrigger += 1
                            }
                            .buttonStyle(GlassPillStyle())
                        }
                        .padding(6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.32), lineWidth: 1))
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                    }

                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            showControls.toggle()
                        }
                    } label: {
                        Image(systemName: showControls ? "chevron.down" : "chevron.up")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 40, height: 40)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
                    }
                }
                .padding(.trailing, 14)
                .padding(.bottom, 18)
            }
        }
    }
}

struct GlassPillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.white.opacity(configuration.isPressed ? 0.28 : 0.14), in: Capsule())
    }
}

struct ARViewContainer: UIViewRepresentable {
    var resetTrigger: Int
    var dropCardTrigger: Int
    @Binding var statusText: String

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero)
        arView.automaticallyConfigureSession = false

        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal, .vertical]
        config.environmentTexturing = .automatic
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            config.sceneReconstruction = .mesh
        }
        arView.session.run(config)
        arView.session.delegate = context.coordinator

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        arView.addGestureRecognizer(tap)

        context.coordinator.arView = arView
        context.coordinator.placeDefaultWindows()
        return arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        if context.coordinator.lastReset != resetTrigger {
            context.coordinator.lastReset = resetTrigger
            context.coordinator.resetWorld()
        }
        if context.coordinator.lastDrop != dropCardTrigger {
            context.coordinator.lastDrop = dropCardTrigger
            context.coordinator.placeWindowAtCrosshair()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(statusText: $statusText)
    }

    class Coordinator: NSObject, ARSessionDelegate {
        weak var arView: ARView?
        @Binding var statusText: String
        var lastReset = 0
        var lastDrop = 0
        private var anchors: [AnchorEntity] = []
        private let windowTitles = ["Spatial Hub", "Media Window", "Environment", "Notes"]
        private var windowIndex = 0

        init(statusText: Binding<String>) {
            _statusText = statusText
        }

        func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
            DispatchQueue.main.async {
                switch camera.trackingState {
                case .normal:
                    self.statusText = "ARKit Locked · Tap any surface to anchor"
                case .limited(.initializing):
                    self.statusText = "Mapping room · Move phone slowly"
                case .limited(.insufficientFeatures):
                    self.statusText = "Point at textured area or turn on light"
                case .limited(.excessiveMotion):
                    self.statusText = "Slow down slightly for tracking"
                case .limited:
                    self.statusText = "Tracking limited"
                case .notAvailable:
                    self.statusText = "ARKit unavailable"
                }
            }
        }

        func makeGlassWindowEntity(title: String) -> ModelEntity {
            let mesh = MeshResource.generateBox(width: 0.42, height: 0.25, depth: 0.012, cornerRadius: 0.028)
            var material = PhysicallyBasedMaterial()
            material.baseColor = .init(tint: UIColor(white: 0.92, alpha: 0.42))
            material.roughness = 0.14
            material.metallic = 0.08
            material.blending = .transparent(opacity: 0.62)

            let panel = ModelEntity(mesh: mesh, materials: [material])
            panel.generateCollisionShapes(recursive: true)

            // Crisp floating label attached just in front of the glass surface
            let textMesh = MeshResource.generateText(
                title,
                extrusionDepth: 0.002,
                font: .systemFont(ofSize: 0.042, weight: .semibold),
                containerFrame: .zero,
                alignment: .center,
                lineBreakMode: .byTruncatingTail
            )
            var textMat = UnlitMaterial(color: .white)
            let textEntity = ModelEntity(mesh: textMesh, materials: [textMat])
            let bounds = textMesh.bounds
            textEntity.position = [
                -bounds.center.x,
                -bounds.center.y,
                0.008
            ]
            panel.addChild(textEntity)
            return panel
        }

        func placeDefaultWindows() {
            guard let arView = arView else { return }
            let specs: [(String, SIMD3<Float>, Float)] = [
                ("Spatial Hub", [0, 0.05, -1.35], 0),
                ("Media Window", [-0.58, 0.0, -1.18], 0.36),
                ("Environment", [0.58, 0.0, -1.18], -0.36),
            ]
            for (title, pos, yaw) in specs {
                let anchor = AnchorEntity(world: pos)
                let entity = makeGlassWindowEntity(title: title)
                entity.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0])
                anchor.addChild(entity)
                arView.scene.addAnchor(anchor)
                arView.installGestures([.translation, .rotation, .scale], for: entity)
                anchors.append(anchor)
            }
        }

        func placeWindowAtCrosshair() {
            guard let arView = arView else { return }
            let center = CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
            placeWindow(at: center)
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            let pt = recognizer.location(in: arView)
            placeWindow(at: pt)
        }

        private func placeWindow(at point: CGPoint) {
            guard let arView = arView else { return }
            let title = windowTitles[windowIndex % windowTitles.count]
            windowIndex += 1

            let results = arView.raycast(from: point, allowing: .estimatedPlane, alignment: .any)
            let worldTransform: simd_float4x4
            if let hit = results.first {
                worldTransform = hit.worldTransform
            } else {
                // Fallback: float 1.2m directly in front of camera in world coordinates
                let camTransform = arView.cameraTransform.matrix
                var offset = matrix_identity_float4x4
                offset.columns.3.z = -1.2
                worldTransform = simd_mul(camTransform, offset)
            }

            let anchor = AnchorEntity(world: worldTransform)
            let entity = makeGlassWindowEntity(title: title)
            // Lift slightly above hit surface so it floats cleanly
            entity.position = [0, 0.16, 0]
            anchor.addChild(entity)
            arView.scene.addAnchor(anchor)
            arView.installGestures([.translation, .rotation, .scale], for: entity)
            anchors.append(anchor)

            DispatchQueue.main.async {
                self.statusText = "Anchored \"\(title)\" in room"
            }
        }

        func resetWorld() {
            guard let arView = arView else { return }
            for anchor in anchors {
                arView.scene.removeAnchor(anchor)
            }
            anchors.removeAll()
            windowIndex = 0

            let config = ARWorldTrackingConfiguration()
            config.planeDetection = [.horizontal, .vertical]
            config.environmentTexturing = .automatic
            if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
                config.sceneReconstruction = .mesh
            }
            arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
            placeDefaultWindows()

            DispatchQueue.main.async {
                self.statusText = "World reset · Mapping room"
            }
        }
    }
}
