import XCTest
import LoomCompiler
import LoomCore

final class StructuralRenameTests: XCTestCase {
    private func rename(_ child: String) throws -> String {
        let source = """
        state title = "Homepage"
        state item = ["title": "Settings"]
        VStack { Text(title); \(child) }
        """
        return try LoomElementSource.edit(source, ["op": "rename", "from": "title", "toName": "heading"])
    }

    func testRenameStateKeepsOptionalMemberInView() throws {
        let child = #"Text(item?.title ?? "Missing")"#
        let edited = try rename(child)
        let runtime = LoomRuntime(document: try LoomCompiler.compile(edited))
        XCTAssertEqual(runtime.root.children.map(\.style.text), ["Homepage", "Settings"])
        XCTAssertTrue(edited.contains("Text(heading)"))
    }

    func testRenameDistinguishesOptionalMembersFromStateInsideInterpolation() throws {
        let child = #"Text("Selected: \("\(item?.title)")")"#
        let edited = try rename(child)
        XCTAssertTrue(edited.contains(child))
        let runtime = LoomRuntime(document: try LoomCompiler.compile(edited))
        XCTAssertEqual(runtime.root.children.map(\.style.text), ["Homepage", "Selected: Settings"])
        XCTAssertThrowsError(try rename(#"Text("Selected: \("\(title)")")"#))
    }

    private func compiled(renaming name: String, in source: String) throws -> LoomRuntime {
        let edited = try LoomElementSource.edit(source, ["op": "rename", "from": name, "toName": "renamed"])
        return LoomRuntime(document: try LoomCompiler.compile(edited))
    }

    func testRenameKeepsMetaKeyWithTheSameName() throws {
        let runtime = try compiled(renaming: "width", in: """
        meta width = 300
        meta height = width
        state width = 3
        Text(width)
        """)
        XCTAssertEqual(runtime.document.meta["width"], 300)
        XCTAssertEqual(runtime.document.meta["height"], 3)
        XCTAssertEqual(runtime.root.style.text, "3")
    }

    func testRenameKeepsHandlerNameWithoutParameters() throws {
        for keyword in ["on", "exclusive on"] {
            let runtime = try compiled(renaming: "unread", in: """
            state unread = 3
            \(keyword) unread { unread = 4 }
            Text(unread)
            """)
            XCTAssertTrue(runtime.handle("unread"), keyword)
            XCTAssertEqual(runtime.value(of: "renamed"), 4, keyword)
        }
    }

    func testRenameKeepsEnumCaseWithTheSameName() throws {
        for cases in ["unread, all", "all, unread", "all(string),\n    unread\n"] {
            let runtime = try compiled(renaming: "unread", in: """
            enum Tab { \(cases) }
            state unread = 3
            state tab: Tab = Tab.unread
            VStack { Text(tab == Tab.unread ? "Unread" : "All"); Text(max(0, unread)) }
            """)
            XCTAssertEqual(runtime.root.children.map(\.style.text), ["Unread", "3"], cases)
        }
    }

    func testRenameFollowsRequiredStateAndTypeName() throws {
        let required = try compiled(renaming: "peerId", in: "requires peerId\nstate peerId = 1\nText(peerId)")
        XCTAssertEqual(required.document.meta["requires"], ["renamed"])
        let typed = try compiled(renaming: "x", in: """
        Text(max(0, x))
        type x { n: number }
        type Pair { first: x, second: [x] }
        state x = 1
        state sel: x? = null
        """)
        XCTAssertEqual(typed.root.style.text, "1")
    }
}
