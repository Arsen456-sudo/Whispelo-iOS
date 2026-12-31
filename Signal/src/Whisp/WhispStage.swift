// SPDX-License-Identifier: AGPL-3.0-only
import SceneKit
import simd
import SignalServiceKit
import UIKit

private extension WhispAsset.Surface {
    func geometry(_ indices: Data, uv: Data, ink: Bool = false) -> SCNGeometry {
        if ink, let outline {
            let source = SCNGeometrySource(data: outline, semantic: .vertex, vectorCount: outline.count / 12,
                usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
            let triangles = SCNGeometryElement(data: indices, primitiveType: .triangles, primitiveCount: indices.count / 6, bytesPerIndex: 2)
            return SCNGeometry(sources: [source], elements: [triangles])
        }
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

@MainActor
final class WhispStage {
    private static let library: WhispAsset? = {
        guard let url = Bundle.main.url(forResource: "WhispMotionV2", withExtension: "plist") else {
            Logger.error("WhispMotionV2 missing from app bundle")
            return nil
        }
        do {
            return try WhispAsset.read(url)
        } catch {
            Logger.error("Cannot load Whisp scene: \(error)")
            return nil
        }
    }()
    private let asset: WhispAsset
    let view = SCNView(frame: .zero)
    private let world = SCNScene()
    private let nodes: [SCNNode]
    private var lastMotion: WhispMotion?
    private var lastStart = -1.0
    private var start = 0.0
    private typealias Sample = SIMD16<Float>
    private var snapshot = [Int: Sample]()
    private var current = [Int: Sample]()
    private var result = [Int: Sample]()
    private var inkMorph: SCNMorpher?
    private var cachedClip: WhispAsset.Clip?
    private var inkBody = -1
    private struct Crest {
        let cap: SCNNode
        let base: SIMD3<Float>
        let offsets: [SIMD3<Float>]
    }
    private var crests = [Crest]()
    private var orb = -1
    private var impulse = -1
    private var previousStyle: WhispStyle?
    private var bodyMaterial: SCNMaterial?
    private var orbMaterial: SCNMaterial?
    private let gradientRenderer: UIGraphicsImageRenderer = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 2, height: 128), format: format)
    }()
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
        view.antialiasingMode = .none
        view.rendersContinuously = false
        view.contentScaleFactor = compact ? 2 : min(2.5, UIScreen.main.scale)
        view.preferredFramesPerSecond = 60
        view.scene = world
        let eye = SCNNode()
        eye.camera = camera
        // A small off-axis perspective reveals the thickness without hiding the face.
        eye.position = compact ? SCNVector3(0, 0, 10) : SCNVector3(1.05, 0.58, 10)
        eye.look(at: SCNVector3(0, 0.05, 0))
        camera.usesOrthographicProjection = compact
        camera.orthographicScale = 2.52
        camera.fieldOfView = 33
        camera.zNear = 1
        camera.zFar = 20
        camera.wantsHDR = false
        camera.bloomIntensity = 0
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
        light(.ambient, 285, 0, 0)
        light(.directional, 735, -0.64, -0.66)
        if !compact { light(.directional, 390, -0.38, 2.13) }
        let ink = SCNMaterial()
        ink.lightingModel = .constant
        ink.diffuse.contents = UIColor.black
        ink.cullMode = .front
        var cache = [Int: SCNGeometry]()
        for (i, def) in data.nodes.enumerated() {
            let node = nodes[i]
            if compact && def.fx { continue }
            node.name = def.name
            if def.name == "Impulse" { impulse = i }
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
                let glossy = def.name.hasPrefix("Whispelo") || def.name.hasPrefix("Energy")
                mat.shininess = glossy ? 0.24 : 0.36
                mat.specular.contents = UIColor(white: glossy ? 0.39 : 0.12, alpha: 1)
                if def.fx {
                    mat.lightingModel = .constant
                    mat.isDoubleSided = true
                }
                if def.name.hasPrefix("Whispelo") { bodyMaterial = mat; inkBody = i }
                if def.name.hasPrefix("Energy") { orbMaterial = mat; orb = i }
                geo.materials = [mat]
                node.geometry = geo
                cache[def.mesh] = geo
            }
            // Draw only the back faces of a shell offset along the original normals.
            // Its signed deltas follow the same deformations as the body.
            if mesh.base.outline != nil {
                let hull = mesh.base.geometry(mesh.indices, uv: Data(), ink: true)
                hull.materials = [ink]
                let border = SCNNode(geometry: hull)
                border.renderingOrder = 1
                node.addChildNode(border)
                if !mesh.targets.isEmpty {
                    let morph = SCNMorpher()
                    morph.calculationMode = .additive
                    morph.targets = mesh.targets.map { $0.geometry(mesh.indices, uv: Data(), ink: true) }
                    border.morpher = morph
                    inkMorph = morph
                }
            }
            if !mesh.targets.isEmpty {
                let morph = SCNMorpher()
                morph.calculationMode = .additive
                morph.targets = mesh.targets.map { $0.geometry(mesh.indices, uv: Data()) }
                node.morpher = morph
            }
        }
        if inkBody >= 0 {
            let body = nodes[inkBody]
            body.addChildNode(Self.winterTrim())
            let mesh = data.meshes[data.nodes[inkBody].mesh]
            func vertex(_ points: Data, _ index: Int) -> SIMD3<Float> {
                points.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                    let offset = index * 12
                    return SIMD3(bytes.loadUnaligned(fromByteOffset: offset, as: Float.self),
                                 bytes.loadUnaligned(fromByteOffset: offset + 4, as: Float.self),
                                 bytes.loadUnaligned(fromByteOffset: offset + 8, as: Float.self))
                }
            }
            // Follow actual mesh vertices, including the asymmetric wave and sleeping morphs.
            for sign in [Float(-1), Float(1)] {
                var best = 0
                var highest = -Float.infinity
                for index in 0..<(mesh.base.p.count / 12) {
                    let p = vertex(mesh.base.p, index)
                    if p.x * sign > 1 && p.y > highest { best = index; highest = p.y }
                }
                let cap = Self.snowCap()
                let base = vertex(mesh.base.p, best)
                cap.simdPosition = base
                body.addChildNode(cap)
                crests.append(Crest(cap: cap, base: base, offsets: mesh.targets.map { vertex($0.p, best) }))
            }
        }
    }

    private func palette(_ style: WhispStyle, time: Double, reduced: Bool) {
        if style == previousStyle && lastMix == 1 { return }
        let p = WhispPalette.get(style.color)
        let orb = style.orb < 0 ? p.orb : WhispPalette.get(style.orb).orb
        if style != previousStyle {
            colorStart = previousStyle == nil ? time - 1 : time
            previousStyle = style
            orbStart = orbColor
            priorTexture = bodyMaterial?.diffuse.contents as? UIImage
            let shade = style.blend < 0 ? p.shade : WhispPalette.get(style.blend).shade
            texture = gradientRenderer.image { ctx in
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
        if let old = priorTexture, let texture, a < 1 {
            bodyMaterial?.diffuse.contents = gradientRenderer.image { _ in
                old.draw(at: .zero)
                texture.draw(at: .zero, blendMode: .normal, alpha: a)
            }
        } else { bodyMaterial?.diffuse.contents = texture }
    }

    func update(_ pose: WhispPose, motion: WhispMotion, since: Double, time: Double, reduced: Bool, compact: Bool, touch: Double) {
        if motion != lastMotion { cachedClip = asset.motions[String(describing: motion)] }
        guard let clip = cachedClip else { return }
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
        // Source clips are sampled at 30 Hz. Interpolate at display time without speeding up playback.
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
        result.removeAll(keepingCapacity: true)
        let showEffects = !compact && strength > 0
        for track in clip.tracks {
            let def = asset.nodes[track.node]
            if def.fx && (!showEffects || (pose.style.atmosphere == 1 && track.node != impulse)) { continue }
            var v = Sample.zero
            track.data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                // Binary property list blobs need not be aligned to Float boundaries.
                let l = bytes.count == 52 ? 0 : i*52
                let h = bytes.count == 52 ? 0 : j*52
                for k in 0..<13 {
                    let lo = bytes.loadUnaligned(fromByteOffset: l+k*4, as: Float.self)
                    if l == h { v[k] = lo; continue }
                    let hi = bytes.loadUnaligned(fromByteOffset: h+k*4, as: Float.self)
                    v[k] = lo+(hi-lo)*a
                }
            }
            if track.node == inkBody {
                let stage = Float(pose.form)*0.032
                v[10] += stage
                v[11] += stage
                v[12] -= stage
            } else if track.node == orb {
                for k in 3...5 { v[k] *= 1+Float(pose.form)*0.043 }
            }
            if motion == .touched && touch < 0 {
                if def.name.hasPrefix("Motion") { v[0] *= -1; v[8] *= -1 }
                if def.name.hasPrefix("Touched") { v[0] *= -1 }
            }
            if def.fx {
                let amount = Float(strength/0.7)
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
        } else if !snapshot.isEmpty { snapshot.removeAll(keepingCapacity: true) }
        for id in current.keys where result[id] == nil { nodes[id].isHidden = true }
        for (id,v) in result {
            let node = nodes[id]
            let prior = current[id]
            if prior == v && id != impulse { continue }
            let hidden = v[3] < 0.00015
            if node.isHidden != hidden { node.isHidden = hidden }
            if hidden { continue }
            let reset = prior == nil || (prior?[3] ?? 0) < 0.00015
            if reset || prior?[0] != v[0] || prior?[1] != v[1] || prior?[2] != v[2] {
                node.simdPosition = SIMD3(v[0],v[1],v[2])
            }
            if reset || prior?[3] != v[3] || prior?[4] != v[4] || prior?[5] != v[5] {
                node.simdScale = SIMD3(v[3],v[4],v[5])
            }
            if reset || prior?[6] != v[6] || prior?[7] != v[7] || prior?[8] != v[8] || prior?[9] != v[9] {
                node.simdOrientation = simd_normalize(simd_quatf(ix: v[6], iy: v[7], iz: v[8], r: v[9]))
            }
            if id == inkBody {
                for crest in crests {
                    var point = crest.base
                    for k in crest.offsets.indices { point += crest.offsets[k] * v[10+k] }
                    crest.cap.simdPosition = point
                }
            }
            if let morph = node.morpher {
                for k in morph.targets.indices {
                    if !reset && prior?[10+k] == v[10+k] { continue }
                    let weight = CGFloat(v[10+k])
                    morph.setWeight(weight, forTargetAt: k)
                    if id == inkBody { inkMorph?.setWeight(weight, forTargetAt: k) }
                }
            }
            if id == impulse {
                func interpolated(_ key: String) -> Double {
                    guard let values = clip.parameters[key] else { return 0 }
                    return values[i] + (values[j] - values[i]) * Double(a)
                }
                let wave = interpolated("wave")
                let r = interpolated("radius")
                node.opacity = CGFloat(0.56*wave*(1-r*r*r))
            }
        }
        swap(&current, &result)
        view.setNeedsDisplay()
    }
}
