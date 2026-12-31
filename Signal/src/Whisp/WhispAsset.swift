// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

// Local, Y-up transforms, in the order xyz, scale, xyzw, three signed shape keys.
struct WhispAsset: Decodable {
    struct Surface: Decodable {
        let p, n: Data
        let outline: Data?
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
        let parameters: [String: [Double]]
    }
    let nodes: [Node]
    let meshes: [Mesh]
    let motions: [String: Clip]

    static func read(_ url: URL) throws -> WhispAsset {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let library = try PropertyListDecoder().decode(WhispAsset.self, from: data)
        guard library.motions.count == 18,
              library.nodes.allSatisfy({ ($0.parent == -1 || library.nodes.indices.contains($0.parent)) &&
                  ($0.mesh == -1 || library.meshes.indices.contains($0.mesh)) }),
              library.motions.values.allSatisfy({ clip in
                  clip.count > 0 && !clip.tracks.isEmpty &&
                  clip.parameters.values.allSatisfy { $0.count == clip.count } &&
                  clip.tracks.allSatisfy { track in
                      library.nodes.indices.contains(track.node) &&
                      (track.data.count == 52 || track.data.count == clip.count * 52)
                  }
              }) else { throw CocoaError(.fileReadCorruptFile) }
        return library
    }
}
