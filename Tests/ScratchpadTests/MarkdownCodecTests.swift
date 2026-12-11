import Foundation
import Testing
@testable import ScratchpadCore

@Suite("MarkdownCodec Tests")
struct MarkdownCodecTests {
    @Test("Round-trips tasks, notes, 1-level sub-todos, and tokens cleanly")
    func roundTripRichMarkdown() {
        let md = """
        # Long-Term

        - [ ] Superscalar RISC-V Processor Design #arch !1
          > [Book PDF](~/Books/Superscalar_RISCV.pdf)
          > Focus on PRF rename and ROB commit
          - [x] Ch.1 Pipelining & Fetch
          - [ ] Ch.4 Register Renaming @today

        - [x] Setup gem5 baseline #research @c:teal
        """

        let parsed = MarkdownCodec.parse(md)
        #expect(parsed.count == 2)

        let book = parsed[0]
        #expect(book.isDone == false)
        #expect(book.displayTitle == "Superscalar RISC-V Processor Design")
        #expect(book.tags == ["arch"])
        #expect(book.priority == .p1)
        #expect(book.notes.count == 2)
        #expect(book.subTodos.count == 2)
        #expect(book.subTodos[0].isDone == true)
        #expect(book.subTodos[1].isPrefetchedToday == true)
        #expect(book.completedSubCount == 1)
        #expect(book.totalSubCount == 2)

        let gem5 = parsed[1]
        #expect(gem5.isDone == true)
        #expect(gem5.markerColor == .teal)

        // Serialize and re-parse losslessly
        let serialized = MarkdownCodec.serialize(parsed, heading: "Long-Term")
        let reparsed = MarkdownCodec.parse(serialized)
        #expect(reparsed.count == 2)
        #expect(reparsed[0].rawText == book.rawText)
        #expect(reparsed[0].notes == book.notes)
        #expect(reparsed[0].subTodos.map(\.rawText) == book.subTodos.map(\.rawText))
        #expect(reparsed[0].subTodos.map(\.isDone) == [true, false])
    }

    @Test("Handles hand-edited plain indented lines from Neovim gracefully")
    func externalHandEdits() {
        let md = """
        - [ ] Quick item
          Plain note written in Neovim without quote prefix
          - [ ] Sub step
        """
        let parsed = MarkdownCodec.parse(md)
        #expect(parsed.count == 1)
        #expect(parsed[0].notes == ["Plain note written in Neovim without quote prefix"])
        #expect(parsed[0].subTodos.count == 1)
    }
}
