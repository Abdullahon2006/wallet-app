import SwiftUI
import SceneKit

/// A 3D card view using SceneKit — a textured plane the user can rotate with drag gestures.
/// Front and back images are mapped to opposing sides of the plane.
@MainActor
struct Card3DView: UIViewRepresentable {
    let frontImage: UIImage?
    let backImage: UIImage?
    let cardColor: Color

    @Binding var isShowingBack: Bool

    func makeUIView(context: Context) -> SCNView {
        let sceneView = SCNView()
        sceneView.backgroundColor = .clear
        sceneView.autoenablesDefaultLighting = false
        sceneView.antialiasingMode = .multisampling4X

        let scene = SCNScene()
        sceneView.scene = scene

        let cardNode = Self.makeCardNode(front: frontImage, back: backImage, color: cardColor)
        scene.rootNode.addChildNode(cardNode)

        // Camera
        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 45
        cameraNode.position = SCNVector3(0, 0, 5)
        scene.rootNode.addChildNode(cameraNode)

        // Ambient light
        let ambientLight = SCNNode()
        ambientLight.light = SCNLight()
        ambientLight.light?.type = .ambient
        ambientLight.light?.color = UIColor(white: 0.4, alpha: 1)
        scene.rootNode.addChildNode(ambientLight)

        // Directional light (top-right)
        let directionalLight = SCNNode()
        directionalLight.light = SCNLight()
        directionalLight.light?.type = .directional
        directionalLight.light?.color = UIColor(white: 0.8, alpha: 1)
        directionalLight.light?.castsShadow = true
        directionalLight.eulerAngles = SCNVector3(-Float.pi / 4, Float.pi / 4, 0)
        scene.rootNode.addChildNode(directionalLight)

        // Subtle fill light (bottom-left)
        let fillLight = SCNNode()
        fillLight.light = SCNLight()
        fillLight.light?.type = .directional
        fillLight.light?.color = UIColor(white: 0.3, alpha: 1)
        fillLight.eulerAngles = SCNVector3(Float.pi / 6, -Float.pi / 3, 0)
        scene.rootNode.addChildNode(fillLight)

        // Pan gesture for rotation
        let panGesture = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        sceneView.addGestureRecognizer(panGesture)

        context.coordinator.sceneView = sceneView
        context.coordinator.cardNode = cardNode

        return sceneView
    }

    /// Builds the two-sided card geometry.
    static func makeCardNode(front frontImage: UIImage?, back backImage: UIImage?, color cardColor: Color) -> SCNNode {
        // Card plane (credit card aspect ratio ≈ 1.586:1)
        let cardWidth: CGFloat = 3.4
        let cardHeight: CGFloat = cardWidth / 1.586
        let cardPlane = SCNPlane(width: cardWidth, height: cardHeight)
        cardPlane.cornerRadius = 0.15

        // Front material
        let frontMaterial = SCNMaterial()
        frontMaterial.diffuse.contents = frontContents(frontImage, cardColor)
        frontMaterial.lightingModel = .physicallyBased
        frontMaterial.roughness.contents = 0.4
        frontMaterial.metalness.contents = 0.1

        // Back material
        let backMaterial = SCNMaterial()
        backMaterial.diffuse.contents = backContents(backImage, cardColor)
        backMaterial.lightingModel = .physicallyBased
        backMaterial.roughness.contents = 0.5
        backMaterial.metalness.contents = 0.05

        cardPlane.materials = [frontMaterial]
        let frontNode = SCNNode(geometry: cardPlane)
        frontNode.name = "front"

        // A plane is one-sided, so the back is a second plane facing the other way.
        let backPlane = SCNPlane(width: cardWidth, height: cardHeight)
        backPlane.cornerRadius = cardPlane.cornerRadius
        backPlane.materials = [backMaterial]
        let backNode = SCNNode(geometry: backPlane)
        backNode.name = "back"
        backNode.eulerAngles.y = .pi

        let cardNode = SCNNode()
        cardNode.name = "card"
        cardNode.addChildNode(frontNode)
        cardNode.addChildNode(backNode)
        return cardNode
    }

    private static func frontContents(_ image: UIImage?, _ color: Color) -> Any {
        image ?? UIColor(color)
    }

    private static func backContents(_ image: UIImage?, _ color: Color) -> Any {
        image ?? UIColor(color).withAlphaComponent(0.8)
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        // Pick up edits made while the card is on screen
        if let cardNode = context.coordinator.cardNode {
            let front = cardNode.childNode(withName: "front", recursively: false)
            let back = cardNode.childNode(withName: "back", recursively: false)
            front?.geometry?.firstMaterial?.diffuse.contents = Self.frontContents(frontImage, cardColor)
            back?.geometry?.firstMaterial?.diffuse.contents = Self.backContents(backImage, cardColor)
        }

        // Update the flip state if toggled externally
        context.coordinator.updateFlipState(showBack: isShowingBack)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isShowingBack: $isShowingBack)
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var sceneView: SCNView?
        weak var cardNode: SCNNode?
        @Binding var isShowingBack: Bool

        private var currentAngleY: Float = 0
        private var lastPanAngleY: Float = 0
        private var isDragging = false

        init(isShowingBack: Binding<Bool>) {
            _isShowingBack = isShowingBack
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let cardNode = cardNode, let view = sceneView else { return }

            let translation = gesture.translation(in: view)

            switch gesture.state {
            case .began:
                isDragging = true
                lastPanAngleY = currentAngleY

            case .changed:
                let rotationY = lastPanAngleY + Float(translation.x) * 0.01
                let rotationX = Float(translation.y) * 0.005 // Subtle vertical tilt
                currentAngleY = rotationY

                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0
                cardNode.eulerAngles = SCNVector3(rotationX, rotationY, 0)
                SCNTransaction.commit()

                // Determine if showing back based on rotation
                let normalizedAngle = normalizeAngle(rotationY)
                let showBack = normalizedAngle > Float.pi / 2 && normalizedAngle < 3 * Float.pi / 2
                if showBack != isShowingBack {
                    self.isShowingBack = showBack
                }

            case .ended, .cancelled:
                isDragging = false
                // Snap to nearest face
                let normalizedAngle = normalizeAngle(currentAngleY)
                let targetAngle: Float
                if normalizedAngle > Float.pi / 2 && normalizedAngle < 3 * Float.pi / 2 {
                    targetAngle = Float.pi // Show back
                } else {
                    targetAngle = 0 // Show front
                }

                // Compute shortest rotation to target
                let diff = targetAngle - currentAngleY
                let snappedAngle = currentAngleY + diff

                currentAngleY = snappedAngle

                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0.3
                SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                cardNode.eulerAngles = SCNVector3(0, snappedAngle, 0)
                SCNTransaction.commit()

                self.isShowingBack = (targetAngle == Float.pi)

            default:
                break
            }
        }

        func updateFlipState(showBack: Bool) {
            // Crossing the halfway point mid-drag changes `showBack`; the finger stays in control
            guard !isDragging, let cardNode = cardNode else { return }
            let targetAngle: Float = showBack ? Float.pi : 0

            guard abs(currentAngleY - targetAngle) > 0.01 else { return }
            currentAngleY = targetAngle

            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.5
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            cardNode.eulerAngles = SCNVector3(0, targetAngle, 0)
            SCNTransaction.commit()
        }

        private func normalizeAngle(_ angle: Float) -> Float {
            var normalized = angle.truncatingRemainder(dividingBy: 2 * Float.pi)
            if normalized < 0 { normalized += 2 * Float.pi }
            return normalized
        }
    }
}
