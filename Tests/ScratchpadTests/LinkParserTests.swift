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

    @Test("Extracts arXiv IDs from alphaXiv, arXiv, and HF Papers and detects bare URLs for unfurling")
    func alphaXivAndBareURLUnfurl() {
        #expect(LinkParser.extractArxivID(from: "https://www.alphaxiv.org/abs/2612.09494") == "2612.09494")
        #expect(LinkParser.extractArxivID(from: "https://alphaxiv.org/overview/2612.04175v2") == "2612.04175v2")
        #expect(LinkParser.extractArxivID(from: "https://arxiv.org/pdf/2305.12345.pdf") == "2305.12345")
        #expect(LinkParser.extractArxivID(from: "https://huggingface.co/papers/2402.01234") == "2402.01234")
        #expect(LinkParser.extractArxivID(from: "https://github.com/riscv/riscv-isa-manual") == nil)

        let links = LinkParser.extractLinks(from: "https://www.alphaxiv.org/abs/2612.09494")
        #expect(links.count == 1)
        #expect(links[0].label == "alphaXiv:2612.09494")

        let bare = TaskTextParser.bareWebURLToUnfurl(in: "https://www.alphaxiv.org/abs/2612.09494 @today")
        #expect(bare?.target == "https://www.alphaxiv.org/abs/2612.09494")

        // Custom title is never treated as a bare URL
        #expect(TaskTextParser.bareWebURLToUnfurl(in: "Near-Data Processing https://www.alphaxiv.org/abs/2612.09494") == nil)
        #expect(TaskTextParser.bareWebURLToUnfurl(in: "[My Paper](https://www.alphaxiv.org/abs/2612.09494)") == nil)

        let prepended = TaskTextParser.prependingTitle("Memory-Centric\n  Transformer\tEngine", to: "https://www.alphaxiv.org/abs/2612.09494 @today")
        #expect(prepended == "Memory-Centric Transformer Engine https://www.alphaxiv.org/abs/2612.09494 @today")
        let reparsed = TaskTextParser.parse(prepended)
        #expect(reparsed.displayTitle == "Memory-Centric Transformer Engine")
        #expect(reparsed.isBareLinkOnly == false)
        #expect(reparsed.isPrefetchedToday == true)
    }

    @Test("Parses arXiv Atom XML and generic HTML meta tags accurately")
    func metadataParsers() {
        let xml = #"""
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>ArXiv Query: id_list=2612.09494</title>
          <entry>
            <title>Memory-Centric Computing
              for Long-Context LLMs</title>
            <summary>  We propose a near-bank processing architecture
              for Conventional GPU$\unicode{x2013}$HBM systems---improving \emph{latency} by 4.2\%. </summary>
            <published>2026-12-03T18:00:00Z</published>
            <author><name>Alice Chen</name></author>
            <author><name>Bob Lin</name></author>
            <author><name>Carol Wu</name></author>
          </entry>
        </feed>
        """#.data(using: .utf8)!

        let arxivMeta = LinkMetadataFetcher.parseArxivAtomXML(
            xml,
            originalTarget: "https://www.alphaxiv.org/abs/2612.09494",
            arxivID: "2612.09494"
        )
        #expect(arxivMeta?.title == "Memory-Centric Computing for Long-Context LLMs")
        #expect(arxivMeta?.subtitle == "Alice Chen et al. · 2026")
        #expect(arxivMeta?.summary == "We propose a near-bank processing architecture for Conventional GPU–HBM systems—improving latency by 4.2%.")
        #expect(arxivMeta?.sourceBadge == "alphaXiv:2612.09494")

        let html = """
        <html><head>
          <meta name="citation_title" content="CXL-Enabled Shared Memory &amp; Coherence" />
          <meta property="og:description" content="An evaluation of CXL 3.0 pooled memory." />
          <title>[2612.09494] Fallback Title | alphaXiv</title>
        </head></html>
        """
        let htmlMeta = LinkMetadataFetcher.parseHTMLMetadata(
            html,
            target: "https://example.org/paper",
            fallbackBadge: "example.org/paper"
        )
        #expect(htmlMeta?.title == "CXL-Enabled Shared Memory & Coherence")
        #expect(htmlMeta?.summary == "An evaluation of CXL 3.0 pooled memory.")
    }
}
