import Testing
@testable import AgentsKit

struct MarkdownBlocksTests {
    @Test func tableBecomesHeaderAndRows() {
        let text = """
        Contrast:

        | | Ionotropic | Metabotropic |
        |---|---|---|
        | Speed | Milliseconds | Minutes |
        | Effect | Brief | Longer |

        After.
        """
        #expect(MarkdownBlocks.split(text) == [
            .paragraph("Contrast:"),
            .table(header: ["", "Ionotropic", "Metabotropic"], rows: [["Speed", "Milliseconds", "Minutes"], ["Effect", "Brief", "Longer"]]),
            .paragraph("After.")
        ])
    }

    @Test func tableDirectlyAfterParagraphLineStillParses() {
        let blocks = MarkdownBlocks.split("Intro\n| A | B |\n|---|---|\n| 1 | 2 |")
        #expect(blocks == [.paragraph("Intro"), .table(header: ["A", "B"], rows: [["1", "2"]])])
    }

    @Test func pipeLinesWithoutSeparatorStayText() {
        #expect(MarkdownBlocks.split("| not a table |") == [.paragraph("| not a table |")])
    }

    @Test func bulletsAndNumbersBecomeLists() {
        let blocks = MarkdownBlocks.split("1. First\n2. Second\n\n- a\n- b")
        #expect(blocks == [
            .list([MarkdownListItem(marker: "1.", text: "First"), MarkdownListItem(marker: "2.", text: "Second")]),
            .list([MarkdownListItem(marker: "•", text: "a"), MarkdownListItem(marker: "•", text: "b")])
        ])
    }
}
