// SPDX-License-Identifier: AGPL-3.0-only
import SceneKit
import simd
import UIKit

extension WhispStage {
    // Local coordinates of the two lobes of the WhispMotionV2 body.
    static func winterTrim() -> SCNNode {
        let trim = SCNNode()
        let frost = SCNMaterial()
        frost.diffuse.contents = UIColor(red: 0.93, green: 0.97, blue: 1, alpha: 1)
        frost.lightingModel = .blinn
        frost.specular.contents = UIColor(white: 0.24, alpha: 1)
        func puff(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ depth: Float, tilt: Float = 0) {
            let ball = SCNSphere(radius: 1)
            ball.segmentCount = 16
            ball.materials = [frost]
            let node = SCNNode(geometry: ball)
            node.position = SCNVector3(x, y, z)
            node.scale = SCNVector3(w, h, depth)
            node.eulerAngles.z = tilt
            trim.addChildNode(node)
        }

        // Sweep an elliptical section along the folded tip of the cap.
        let rings: [(Float, Float, Float, Float)] = [
            (-1.61, 1.10, 0.51, 0), (-1.63, 1.35, 0.46, 0.08),
            (-1.69, 1.57, 0.35, 0.30), (-1.81, 1.75, 0.25, 0.70),
            (-1.98, 1.84, 0.18, 1.35), (-2.16, 1.81, 0.12, 2.05),
            (-2.30, 1.65, 0.045, 2.70),
        ]
        var vertices = [SCNVector3]()
        var normals = [SCNVector3]()
        var indices = [Int32]()
        let segments = 24
        for (i, ring) in rings.enumerated() {
            let (x, y, radius, tilt) = ring
            for k in 0..<segments {
                let phase = Float(k) * 2 * .pi / Float(segments)
                let u = cos(phase), v = sin(phase)
                let c = cos(tilt), s = sin(tilt)
                vertices.append(SCNVector3(x + radius*u*c, y + radius*u*s, 0.09 + radius*v*0.82))
                let normal = simd_normalize(SIMD3<Float>(u*c - 0.35*s, u*s + 0.35*c, v/0.82))
                normals.append(SCNVector3(normal.x, normal.y, normal.z))
                if i > 0 {
                    let a = Int32((i-1)*segments+k)
                    let b = Int32((i-1)*segments+(k+1)%segments)
                    let n = Int32(segments)
                    indices += [a, a+n, b, b, a+n, b+n]
                }
            }
        }
        let cloth = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)],
                                elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        let red = SCNMaterial()
        red.diffuse.contents = UIColor(red: 0.89, green: 0.055, blue: 0.15, alpha: 1)
        red.isDoubleSided = true
        cloth.materials = [red]
        trim.addChildNode(SCNNode(geometry: cloth))
        puff(-1.62, 1.12, 0.07, 0.62, 0.18, 0.52, tilt: -0.12)
        puff(-2.32, 1.61, 0.13, 0.18, 0.19, 0.18)
        puff(1.67, 1.27, 0.04, 0.43, 0.12, 0.29)
        puff(1.41, 1.19, 0.14, 0.22, 0.11, 0.18, tilt: 0.4)
        puff(1.83, 1.21, 0.22, 0.10, 0.15, 0.12)
        return trim.flattenedClone()
    }
}
