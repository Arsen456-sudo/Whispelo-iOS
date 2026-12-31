// SPDX-License-Identifier: AGPL-3.0-only
import SceneKit
import simd
import UIKit

extension WhispStage {
    // Brim sits across the middle crest. The pearl stays visible above the fold.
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
        let hat = trim.flattenedClone()
        hat.scale = SCNVector3(0.93, 0.67, 0.91)
        hat.position = SCNVector3(1.50, -0.41, 0.11)
        return hat
    }

    static func snowCap() -> SCNNode {
        let cap = SCNNode()
        let ice = SCNMaterial()
        ice.diffuse.contents = UIColor(red: 0.90, green: 0.96, blue: 1, alpha: 1)
        for (x,y,z,w,h,d) in [(0.0, -0.062, 0.018, 0.405, 0.122, 0.31),
                              (-0.185, -0.12, 0.18, 0.177, 0.092, 0.147),
                              (0.125, -0.117, 0.216, 0.112, 0.14, 0.12)] {
            let ball = SCNSphere(radius: 1)
            ball.segmentCount = 14
            ball.materials = [ice]
            let part = SCNNode(geometry: ball)
            part.position = SCNVector3(Float(x), Float(y), Float(z))
            part.scale = SCNVector3(Float(w), Float(h), Float(d))
            cap.addChildNode(part)
        }
        return cap.flattenedClone()
    }
}
