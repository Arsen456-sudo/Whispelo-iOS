// SPDX-License-Identifier: AGPL-3.0-only
import Testing
import UIKit
import SignalServiceKit
@testable import Signal

@MainActor
struct WhispLayoutTests {
    @Test func introRespectsMarginsAndWraps() throws {
        for width: CGFloat in [320, 375, 393, 430, 768] {
            for page in 0...6 {
                let controller = WhispIntroduction(page: page, replay: true)
                let root = try #require(controller.view)
                root.frame = CGRect(x: 0, y: 0, width: width, height: 700)
                root.setNeedsLayout()
                root.layoutIfNeeded()
                func flatten(_ view: UIView) -> [UIView] {
                    [view] + view.subviews.flatMap { flatten($0) }
                }
                let controls = flatten(root)
                for key in ["heading", "text", "next", "skip"] {
                    let element = try #require(controls.first { $0.accessibilityIdentifier == "Whisp.Intro.\(key)" })
                    let bounds = element.convert(element.bounds, to: root)
                    #expect(bounds.minX >= 23.5)
                    #expect(bounds.maxX <= width - 23.5)
                    if let label = element as? UILabel {
                        let fitting = label.sizeThatFits(CGSize(width: bounds.width, height: CGFloat.greatestFiniteMagnitude))
                        #expect(bounds.height + 1 >= fitting.height)
                    }
                }
                if page == 3 {
                    let colors = controls.filter { $0.accessibilityIdentifier?.hasPrefix("Whisp.Intro.color.") == true }
                    #expect(colors.count == 4)
                    for color in colors {
                        #expect(color.bounds.width == color.bounds.height)
                        #expect(color.bounds.width >= 44)
                    }
                }
            }
        }
    }

    @Test func sceneIncludesEveryStateAndBothOutlines() throws {
        let url = try #require(Bundle.main.url(forResource: "WhispMotionV2", withExtension: "plist"))
        let library = try WhispAsset.read(url)
        for state in WhispMotion.allCases {
            #expect(library.motions[String(describing: state)] != nil)
        }
        for prefix in ["Whispelo", "Energy"] {
            let node = try #require(library.nodes.first { $0.name.hasPrefix(prefix) })
            let mesh = library.meshes[node.mesh]
            #expect(mesh.base.outline?.count == mesh.base.p.count)
            #expect(mesh.targets.allSatisfy { $0.outline?.count == $0.p.count })
        }
    }
}
