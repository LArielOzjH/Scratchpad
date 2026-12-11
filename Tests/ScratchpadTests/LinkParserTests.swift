import Foundation
import Testing
@testable import ScratchpadCore

@Suite("LinkParser & TaskTextParser Tests")
struct LinkParserTests {
    @Test("Hides raw https:// and formats arXiv, GitHub, and generic URLs cleanly")
    func smartWebChips() {
        let arxiv = LinkParser.extractLinks(from: "Read https://arxiv.org/abs/2305.12345 today")
        #expect(arxiv.count == 1)
        #expect(arxiv[0].kind == .web)
        #expect(arxiv[0].label == "arXiv:2305.12345")
        #expect(!arxiv[0].label.contains("http"))

        let github = LinkParser.extractLinks(from: "Ref https://github.com/menubar-apps/ToDoBar")
        #expect(github.count == 1)
        #expect(github[0].label == "github · ToDoBar")

        let md = LinkParser.extractLinks(from: "See [CS152 Slides](https://inst.eecs.berkeley.edu/~cs152) now")
        #expect(md.count == 1)
        #expect(md[0].label == "CS152 Slides")
        #expect(md[0].target == "https://inst.eecs.berkeley.edu/~cs152")
    }

    @Test("Formats local file paths as clean basename pills")
    func localFileChips() {
        let links = LinkParser.extractLinks(from: "Book ~/Books/Superscalar_RISCV.pdf #arch")
        #expect(links.count == 1)
        #expect(links[0].kind == .file)
        #expect(links[0].label == "Superscalar_RISCV.pdf")
        #expect(links[0].target == "~/Books/Superscalar_RISCV.pdf")
        #expect(links[0].expandedURL?.lastPathComponent == "Superscalar_RISCV.pdf")
    }

    @Test("Handles macOS paths with spaces in Markdown, angle-bracket, quoted, and escaped formats")
    func pathsWithSpaces() {
        let plainMd = "[RISC-V-Architecture-Whitepaper.pdf](~/Research/Hardware Lab/Specs/RISC-V-Architecture-Whitepaper.pdf)"
        let r1 = LinkParser.extractLinks(from: plainMd)
        #expect(r1.count == 1)
        #expect(r1[0].kind == .file)
        #expect(r1[0].label == "RISC-V-Architecture-Whitepaper.pdf")
        #expect(r1[0].target == "~/Research/Hardware Lab/Specs/RISC-V-Architecture-Whitepaper.pdf")
        #expect(r1[0].expandedURL?.path.hasSuffix("/Research/Hardware Lab/Specs/RISC-V-Architecture-Whitepaper.pdf") == true)

        let angleMd = "[Architecture Spec](<~/Research/Hardware Lab/Whitepaper.pdf>)"
        let r2 = LinkParser.extractLinks(from: angleMd)
        #expect(r2.count == 1)
        #expect(r2[0].label == "Architecture Spec")
        #expect(r2[0].target == "~/Research/Hardware Lab/Whitepaper.pdf")

        let quoted = "'/Users/demo/Research/Hardware Lab/Specs/RISC-V-Architecture-Whitepaper.pdf'"
        let r3 = LinkParser.extractLinks(from: quoted)
        #expect(r3.count == 1)
        #expect(r3[0].label == "RISC-V-Architecture-Whitepaper.pdf")
        #expect(r3[0].expandedURL?.path == "/Users/demo/Research/Hardware Lab/Specs/RISC-V-Architecture-Whitepaper.pdf")

        let escaped = #"Read /Users/demo/Research/Hardware\ Lab/paper.pdf soon"#
        let r4 = LinkParser.extractLinks(from: escaped)
        #expect(r4.count == 1)
        #expect(r4[0].label == "paper.pdf")
        #expect(r4[0].expandedURL?.path == "/Users/demo/Research/Hardware Lab/paper.pdf")
    }

    @Test("TaskTextParser strips raw URLs from titles and ignores URL #fragments as tags")
    func taskTextParsing() {
        let parsed = TaskTextParser.parse("Read paper https://arxiv.org/abs/2401.00001#sec2 #arch !1")
        #expect(parsed.displayTitle == "Read paper")
        #expect(parsed.tags == ["arch"])
        #expect(parsed.priority == .p1)
        #expect(parsed.links.count == 1)
        #expect(!parsed.displayTitle.contains("http"))

        // Mid-sentence link substitutes clean label
        let mid = TaskTextParser.parse("Check [ToDoBar](https://github.com/menubar-apps/ToDoBar) inspiration #ui")
        #expect(mid.displayTitle == "Check ToDoBar inspiration")
        #expect(mid.links.count == 1)
        #expect(mid.tags == ["ui"])

        // Standalone URL never leaves an empty title
        let onlyURL = TaskTextParser.parse("https://github.com/riscv/riscv-isa-manual")
        #expect(onlyURL.displayTitle == "github · riscv-isa-manual")

        // Supports Chinese tags cleanly
        let zh = TaskTextParser.parse("读超标量处理器设计 #体系结构 !2")
        #expect(zh.displayTitle == "读超标量处理器设计")
        #expect(zh.tags == ["体系结构"])
        #expect(zh.priority == .p2)
    }

    @Test("Note line segmentation separates prose and clickable chips")
    func noteLineSegments() {
        let segments = LinkParser.parseNoteLine("Notes: [PDF](~/Books/risc.pdf) and https://arxiv.org/abs/2305.12345.")
        #expect(segments.count == 5)
        if case .link(let first) = segments[1] {
            #expect(first.label == "PDF")
            #expect(first.kind == .file)
        } else {
            Issue.record("Expected file link segment at index 1")
        }
        if case .link(let second) = segments[3] {
            #expect(second.label == "arXiv:2305.12345")
            #expect(second.kind == .web)
        } else {
            Issue.record("Expected web link segment at index 3")
        }
    }
}
