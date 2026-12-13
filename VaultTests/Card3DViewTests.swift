import SceneKit
import SwiftUI
import XCTest
@testable import Vault

@MainActor
final class Card3DViewTests: XCTestCase {
    /// Left half one colour, right half another, so mirroring is detectable.
    private func image(left: UIColor, right: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 100, height: 64)).image { context in
            left.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 50, height: 64))
            right.setFill()
            context.fill(CGRect(x: 50, y: 0, width: 50, height: 64))
        }
    }

    /// Renders the card at `angle` and returns the RGB values left and right of centre.
    private func render(angle: Float) throws -> (left: [UInt8], right: [UInt8]) {
        let node = Card3DView.makeCardNode(
            front: image(left: .red, right: .red), back: image(left: .green, right: .blue), color: .gray
        )
        node.eulerAngles.y = angle
        let scene = SCNScene()
        scene.background.contents = UIColor.black
        scene.rootNode.addChildNode(node)
        let light = SCNNode()
        light.light = SCNLight()
        light.light?.type = .ambient
        scene.rootNode.addChildNode(light)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 45
        camera.position = SCNVector3(0, 0, 5)
        scene.rootNode.addChildNode(camera)

        let renderer = SCNRenderer(device: try XCTUnwrap(MTLCreateSystemDefaultDevice()))
        renderer.scene = scene
        renderer.pointOfView = camera
        let snapshot = renderer.snapshot(atTime: 0, with: CGSize(width: 200, height: 200), antialiasingMode: .none)

        var pixels = [UInt8](repeating: 0, count: 200 * 200 * 4)
        let context = try XCTUnwrap(CGContext(
            data: &pixels, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 800,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(try XCTUnwrap(snapshot.cgImage), in: CGRect(x: 0, y: 0, width: 200, height: 200))
        func pixel(_ x: Int) -> [UInt8] { let i = (100 * 200 + x) * 4; return Array(pixels[i..<i + 3]) }
        return (pixel(70), pixel(130))
    }

    func testFrontShowsFrontImage() throws {
        let colors = try render(angle: 0)
        XCTAssertGreaterThan(colors.left[0], 80)
        XCTAssertGreaterThan(colors.left[0], colors.left[1])
    }

    func testBackShowsBackImageUnmirrored() throws {
        let colors = try render(angle: .pi)
        XCTAssertGreaterThan(colors.left[1], 80, "left half should be green")
        XCTAssertGreaterThan(colors.right[2], 80, "right half should be blue")
        XCTAssertGreaterThan(colors.left[1], colors.left[2])
        XCTAssertGreaterThan(colors.right[2], colors.right[1])
    }
}
