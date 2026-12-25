// SPDX-License-Identifier: Apache-2.0
import GraphGraphicsCore
import Testing

private func measured(_ text: String) -> MeasuredLabel { .init(text, width: Double(text.count) * 6, height: 15) }

@Test func longLabelsBreakBetweenWords() {
    let lines = LabelLines("Road maintenance and street lighting", limit: 110, measure: measured)
    #expect(lines.text == "Road maintenance\nand street\nlighting")
    #expect(lines.width == 96)
    #expect(lines.height == 45)
    #expect(LabelLines("Donaudampfschifffahrt", limit: 90, measure: measured).text == "Donaudampfschi-\nfffahrt")
    #expect(LabelLines("", limit: 90, measure: measured).text == "")
}

@Test func aBroadTreeTurnsToTheRight() throws {
    let root = TreeItem(try MeasuredNode(id: "root", label: "Root", width: 60, height: 30), parent: nil)
    let children = try (0..<12).map { TreeItem(try MeasuredNode(id: .init("n\($0)"), label: "Child", width: 90, height: 24), parent: "root") }
    let scene = try TidyTreeLayout().layout([root] + children, fitting: 640, 500)
    #expect(scene.bounds.height > scene.bounds.width)
    let small = try TidyTreeLayout().layout([root] + children.prefix(3), fitting: 640, 500)
    #expect(small.bounds.width > small.bounds.height)
}

@Test func everyLineOfALabelIsDrawn() throws {
    let node = TreeItem(try MeasuredNode(id: "a", label: "One\nTwo", width: 60, height: 44), parent: nil)
    let drawing = GraphDrawing(try TidyTreeLayout().layout([node]), style: .light)
    let texts = drawing.items.compactMap { item -> String? in if case .text(let text, _, _) = item.shape { text } else { nil } }
    #expect(texts == ["One", "Two"])
}
