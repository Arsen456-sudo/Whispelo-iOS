// SPDX-License-Identifier: AGPL-3.0-only
import SceneKit
import simd
import SignalServiceKit
import UIKit

// Local, Y-up transforms, in the order xyz, scale, xyzw, three signed shape keys.
private struct WhispAsset: Decodable {
    struct Surface: Decodable {
        let p, n: Data
        func geometry(_ indices: Data, uv: Data) -> SCNGeometry {
            let kinds: [SCNGeometrySource.Semantic] = uv.isEmpty ? [.vertex,.normal] : [.vertex,.normal,.texcoord]
            let sources = kinds.enumerated().map { i, semantic in
                SCNGeometrySource(data: [p, n, uv][i], semantic: semantic, vectorCount: p.count / 12,
                                  usesFloatComponents: true, componentsPerVector: i == 2 ? 2 : 3,
                                  bytesPerComponent: 4, dataOffset: 0, dataStride: i == 2 ? 8 : 12)
            }
            let triangles = SCNGeometryElement(data: indices, primitiveType: .triangles, primitiveCount: indices.count / 6, bytesPerIndex: 2)
            return SCNGeometry(sources: sources, elements: [triangles])
        }
    }
    struct Mesh: Decodable {
        let base: Surface
        let uv, indices: Data
        let targets: [Surface]
        let color: [CGFloat]
    }
    struct Node: Decodable {
        let name: String
        let parent, mesh: Int
        let fx: Bool
    }
    struct Track: Decodable {
        let node: Int
        let data: Data
    }
    struct Clip: Decodable {
        let count: Int
        let loop: Bool
        let tracks: [Track]
        let parameters: [String: [Float]]
    }
    let nodes: [Node]
    let meshes: [Mesh]
    let motions: [String: Clip]
}

@MainActor
final class WhispStage {
    private static let library: WhispAsset? = {
        guard let data = NSDataAsset(name: "WhispMotionV2")?.data else { return nil }
        return try? JSONDecoder().decode(WhispAsset.self, from: data)
    }()
    private let asset: WhispAsset
    let view = SCNView(frame: .zero)
    private let world = SCNScene()
    private let nodes: [SCNNode]
    private var lastMotion: WhispMotion?
    private var lastStart = -1.0
    private var start = 0.0
    private var snapshot = [Int: [Float]]()
    private var current = [Int: [Float]]()
    private var previousStyle: WhispStyle?
    private var bodyMaterial: SCNMaterial?
    private var orbMaterial: SCNMaterial?
    private var texture: UIImage?
    private var priorTexture: UIImage?
    private var colorStart = -1.0
    private var orbStart = UIColor.clear
    private var orbColor = UIColor.clear
    private var lastMix = -1.0
    private let camera = SCNCamera()

    init?(compact: Bool) {
        guard let data = Self.library else { return nil }
        asset = data
        nodes = data.nodes.map { _ in SCNNode() }
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        view.antialiasingMode = compact ? .none : .multisampling2X
        view.preferredFramesPerSecond = 30
        view.scene = world
        let eye = SCNNode()
        eye.camera = camera
        eye.position = SCNVector3(0, 0.05, 9)
        camera.usesOrthographicProjection = true
        camera.orthographicScale = compact ? 2.52 : 2.94
        camera.wantsHDR = !compact
        camera.bloomThreshold = 1.1
        camera.bloomBlurRadius = 7
        world.rootNode.addChildNode(eye)
        view.pointOfView = eye
        func light(_ type: SCNLight.LightType, _ power: CGFloat, _ x: Float, _ y: Float) {
            let node = SCNNode()
            let lamp = SCNLight()
            lamp.type = type
            lamp.intensity = power
            node.light = lamp
            node.eulerAngles = SCNVector3(x,y,0)
            world.rootNode.addChildNode(node)
        }
        light(.ambient, 480, 0, 0)
        light(.directional, 890, -0.68, -0.6)
        light(.directional, 580, -0.24, 2.25)
        var cache = [Int: SCNGeometry]()
        for (i, def) in data.nodes.enumerated() {
            let node = nodes[i]
            node.name = def.name
            (def.parent < 0 ? world.rootNode : nodes[def.parent]).addChildNode(node)
            node.isHidden = true
            guard def.mesh >= 0 else { continue }
            let mesh = data.meshes[def.mesh]
            if let existing = cache[def.mesh] {
                node.geometry = existing
            } else {
                let geo = mesh.base.geometry(mesh.indices, uv: mesh.uv)
                let c = mesh.color
                let mat = SCNMaterial()
                let color = UIColor(red: c[0], green: c[1], blue: c[2], alpha: 1)
                mat.diffuse.contents = color
                mat.lightingModel = .blinn
                mat.shininess = 0.36
                mat.specular.contents = UIColor.white.withAlphaComponent(0.45)
                if def.fx {
                    mat.emission.contents = color
                    mat.isDoubleSided = true
                }
                if def.name.hasPrefix("Whispelo") { bodyMaterial = mat }
                if def.name.hasPrefix("Energy") { orbMaterial = mat }
                geo.materials = [mat]
                node.geometry = geo
                cache[def.mesh] = geo
            }
            if !mesh.targets.isEmpty {
                let morph = SCNMorpher()
                morph.calculationMode = .additive
                morph.targets = mesh.targets.map { $0.geometry(mesh.indices, uv: Data()) }
                node.morpher = morph
            }
        }
    }

    private func palette(_ style: WhispStyle, time: Double, reduced: Bool) {
        let p = WhispPalette.get(style.color)
        let orb = style.orb < 0 ? p.orb : WhispPalette.get(style.orb).orb
        if style != previousStyle {
            colorStart = previousStyle == nil ? time - 1 : time
            previousStyle = style
            orbStart = orbColor
            priorTexture = bodyMaterial?.diffuse.contents as? UIImage
            let shade = style.blend < 0 ? p.shade : WhispPalette.get(style.blend).shade
            texture = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 128)).image { ctx in
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: [p.light.cgColor,p.body.cgColor,shade.cgColor] as CFArray, locations: [0,0.48,1]) {
                    ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0,y: 128), options: [])
                }
            }
            lastMix = -1
        }
        let f = reduced ? 1.0 : min(1, max(0, time - colorStart))
        guard lastMix != f else { return }
        lastMix = f
        let a = CGFloat(f*f*(3-2*f))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, x: CGFloat = 0, y: CGFloat = 0, z: CGFloat = 0
        orbStart.getRed(&r, green: &g, blue: &b, alpha: nil)
        orb.getRed(&x, green: &y, blue: &z, alpha: nil)
        orbColor = UIColor(red: r+(x-r)*a, green: g+(y-g)*a, blue: b+(z-b)*a, alpha: 1)
        orbMaterial?.diffuse.contents = orbColor
        orbMaterial?.emission.contents = orbColor
        if let old = priorTexture, let texture, a < 1 {
            bodyMaterial?.diffuse.contents = UIGraphicsImageRenderer(size: texture.size).image { _ in
                old.draw(at: .zero)
                texture.draw(at: .zero, blendMode: .normal, alpha: a)
            }
        } else { bodyMaterial?.diffuse.contents = texture }
    }

    func update(_ pose: WhispPose, motion: WhispMotion, since: Double, time: Double, reduced: Bool, compact: Bool, touch: Double) {
        guard let clip = asset.motions[String(describing: motion)] else { return }
        if motion != lastMotion || since != lastStart {
            snapshot = current
            lastMotion = motion
            lastStart = since
            start = time
        }
        let duration = clip.loop ? 0.38 : min(0.28, Double(clip.count) / 200)
        let u = Float(reduced || snapshot.isEmpty ? 1 : min(1, max(0, (time-start)/duration)))
        let blend = u*u*(3-2*u)
        let count = clip.count
        let cursor = reduced ? Double(count-1) : max(0,time-since)*30
        let pos = clip.loop ? cursor.truncatingRemainder(dividingBy: Double(count)) : min(Double(count-1),cursor)
        let i = Int(pos)
        let j = clip.loop ? (i+1)%count : min(i+1,count-1)
        let a = Float(pos-Double(i))
        let strength = reduced || pose.style.atmosphere == 0 ? 0.0 : pose.effects
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        defer { SCNTransaction.commit() }
        palette(pose.style, time: time, reduced: reduced)
        camera.bloomIntensity = CGFloat(strength * 0.5)
        let energy = clip.parameters["energy"]?[i] ?? 0
        orbMaterial?.emission.intensity = CGFloat(strength)*max(0,0.25+CGFloat(energy))
        var result = [Int: [Float]]()
        for track in clip.tracks {
            var v = [Float](repeating: 0, count: 13)
            track.data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                let values = bytes.bindMemory(to: Float.self)
                let l = values.count == 13 ? 0 : i*13
                let h = values.count == 13 ? 0 : j*13
                for k in 0..<13 { v[k] = values[l+k]*(1-a)+values[h+k]*a }
            }
            let def = asset.nodes[track.node]
            if def.name.hasPrefix("Whispelo") {
                let stage = Float(pose.form)*0.032
                v[10] += stage
                v[11] += stage
                v[12] -= stage
            } else if def.name.hasPrefix("Energy") {
                for k in 3...5 { v[k] *= 1+Float(pose.form)*0.043 }
            }
            if motion == .touched && touch < 0 {
                if def.name.hasPrefix("Motion") { v[0] *= -1; v[8] *= -1 }
                if def.name.hasPrefix("Touched") { v[0] *= -1 }
            }
            if def.fx {
                let amount = pose.style.atmosphere == 2 && !compact ? Float(strength/0.7) : 0
                for k in 3...5 { v[k] *= min(1,amount) }
            }
            if blend < 1 {
                if let old = snapshot[track.node] {
                    let dot = v[6]*old[6]+v[7]*old[7]+v[8]*old[8]+v[9]*old[9]
                    if dot < 0 { for k in 6...9 { v[k] *= -1 } }
                    for k in 0..<13 { v[k] = old[k]*(1-blend)+v[k]*blend }
                } else if def.fx { for k in 3...5 { v[k] *= blend } }
            }
            result[track.node] = v
        }
        if blend < 1 {
            for (id,var v) in snapshot where result[id] == nil {
                for k in 3...5 { v[k] *= 1-blend }
                result[id] = v
            }
        } else { snapshot.removeAll(keepingCapacity: true) }
        for id in current.keys where result[id] == nil { nodes[id].isHidden = true }
        for (id,v) in result {
            let node = nodes[id]
            node.isHidden = v[3] < 0.00015
            if node.isHidden { continue }
            node.simdPosition = SIMD3(v[0],v[1],v[2])
            node.simdScale = SIMD3(v[3],v[4],v[5])
            node.simdOrientation = simd_normalize(simd_quatf(ix: v[6], iy: v[7], iz: v[8], r: v[9]))
            if let morph = node.morpher {
                for k in morph.targets.indices {
                    morph.setWeight(CGFloat(v[10+k]), forTargetAt: k)
                }
            }
            if asset.nodes[id].name == "Impulse" {
                let wave = clip.parameters["wave"]?[i] ?? 0
                let r = clip.parameters["radius"]?[i] ?? 0
                node.opacity = CGFloat(0.56*wave*(1-r*r*r))
            }
        }
        current = result
        view.setNeedsDisplay()
    }
}
