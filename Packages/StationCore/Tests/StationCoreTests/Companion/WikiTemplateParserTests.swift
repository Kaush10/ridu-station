import Foundation
import Testing
import StationCore

struct WikiTemplateParserTests {
    @Test func cleanupRecognizesMarkersExposedByEarlierPasses() {
        let markup = "== * Title ==\r\n<ref>note</ref># First\u{2028}\u{2003}* Second\n{<ref/>| table\n|<ref/>}"
        #expect(WikiTemplateParser.structured(markup).text == "Title First Second")
        #expect(WikiTemplateParser.structured("e<!--note-->\u{301}nd").text == "énd")
    }

    @Test func localizedMechanicsKeepWordAndGraphemeBoundaries() {
        let mechanic = WikiTemplateParser.structured("获得20%伤害 1️⃣ ١٢%")
        #expect(mechanic.spans.filter { $0.kind == .fixed }.map(\.text) == ["20", "1️⃣", "١٢%"])
    }

    @Test func decodesBothHexPrefixesAndLeavesInvalidScalarsAlone() {
        let markup = "冰&#X1F9CA; &#xD800; &#X; &#99999999999; &amp; &amp;\u{301}"
        #expect(WikiTemplateParser.structured(markup).text == "冰🧊 &#xD800; &#X; &#99999999999; & &amp;\u{301}")
    }

    @Test func mechanicSummarySplitsASingleConditionAndPreservesAmbiguousBodies() {
        let conditional = WikiTemplateParser.structured(
            "When a Boss accumulates 10 points of Dissonance, the Boss enters the '''Dissonant''' state."
        )
        #expect(conditional.summary == .triggerAndPayoff(
            trigger: "When a Boss accumulates 10 points of Dissonance", payoff: "the Boss enters the Dissonant state."
        ))
        let performance = WikiTemplateParser.structured("Triggering Shutdown grants {{Color|Buzz|2000 Performance Points}}.")
        #expect(performance.summary == .triggerAndPayoff(trigger: "Triggering Shutdown", payoff: "grants 2000 Performance Points."))
        let compound = WikiTemplateParser.structured("When the shield drops, strike the core; meanwhile, avoid the field.")
        #expect(compound.summary == .body("When the shield drops, strike the core; meanwhile, avoid the field."))
        let generic = WikiTemplateParser.structured("The boss retreats to recover.\n\nThe field narrows over time.")
        #expect(generic.summary == .body("The boss retreats to recover.\n\nThe field narrows over time."))
        let quantified = WikiTemplateParser.structured("Break up to 3 shields.")
        #expect(quantified.summary == .body("Break up to 3 shields."))
        let prepositional = WikiTemplateParser.structured("During combat, the boss grants itself a shield.")
        #expect(prepositional.summary == .body("During combat, the boss grants itself a shield."))
    }

    @Test func extractsTopLevelFieldsWithoutSplittingNestedSyntax() throws {
        let markup = """
        <!-- {{Deadly Assault Stage|enemy=Ignored}} -->
        {{Deadly Assault Stage
        | mechanics1 = Trigger {{Color|Buzz|[[Skill|Chain Parry]]}} when x=2.
        | ENEMY = Training Construct
        |1=first
        |3= third
        }}
        {{Deadly Assault Stage|enemy=Second Construct}}
        """
        let stages = WikiTemplateParser.templates(in: markup, named: "Deadly_Assault_Stage")
        #expect(stages.compactMap { $0["enemy"] } == ["Training Construct", "Second Construct"])
        let first = try #require(stages.first)
        #expect(first["mechanics1"] == "Trigger {{Color|Buzz|[[Skill|Chain Parry]]}} when x=2.")
        #expect(first[1] == "first")
        #expect(first[3] == "third")
    }

    @Test func rendersParagraphsAndSemanticHighlights() {
        let markup = "Use {{Color|Buzz|{{Extra Effect|[[Parry|Chain Parry]]}}}} on '''Overheat'''. "
            + "<ref>citation</ref>Gain&nbsp;10&#37;.\n\n* Upgrade [[Gear#Power]] <b>once</b>."
        let mechanic = WikiTemplateParser.structured(markup)
        #expect(mechanic.paragraphs.map(\.text) == ["Use Chain Parry on Overheat. Gain 10%.", "Upgrade Gear once."])
        #expect(mechanic.spans.filter { $0.style == .highlighted }.map {
            $0.text.trimmingCharacters(in: .whitespaces)
        } == ["Chain Parry", "Overheat", "once"])
    }

    @Test func hidesNestedExtraEffectDefinitionsButPreservesRepeatedVisibleText() {
        let definition = """
        <span style="display:none" class="zzw-extra-effect mw-collapsible-content">\
        <span>Echo</span><span>Deals <span>damage</span>.<br />Again.</span></span>
        """
        let mechanic = WikiTemplateParser.structured("""
        <b>Echo</b>\(definition), Echo\(definition)! \
        <span class="mw-collapsible-content">Keep</span> <span class="zzw-extra-effect">both.</span>
        """)
        #expect(mechanic.text == "Echo, Echo! Keep both.")
        #expect(mechanic.spans.first == .init(text: "Echo", style: .highlighted))
    }

    @Test func handlesMissingMalformedAndUnsupportedMarkup() {
        let empty = WikiTemplateParser.structured("<!--comment--><script>discard()</script>[[File:Image.png]]{{Icon|Fire}}")
        #expect(empty.paragraphs.isEmpty)
        let broken = WikiTemplateParser.structured("Readable '''text''' }} before {{Color|Buzz|[[Broken")
        #expect(broken.text == "Readable text before")
        #expect(WikiTemplateParser.templates(in: "{{Enemy Infobox|name=Broken", named: "Enemy Infobox").isEmpty)
        #expect(WikiTemplateParser.structured("{{Unknown format|label=Usable}} {{{value|fallback}}}").text == "Usable fallback")
    }

    @Test func verbatimTagsMatchCaseInsensitivelyAndRequireTagNameBoundaries() {
        let galleryMarkup = """
        {{Enemy Infobox
        |image=<GALLERY widths="200">File:Boss_Portrait.png|Portrait</GALLERY>
        |name=Clockwork Sentinel
        }}
        {{Enemy Infobox
        |image=<Gallery>File:Alt_Portrait.png|Alt</gallery >
        |name=Second Sentinel
        }}
        """
        let boxes = WikiTemplateParser.templates(in: galleryMarkup, named: "Enemy Infobox")
        #expect(boxes.count == 2)
        #expect(boxes[0]["image"] == #"<GALLERY widths="200">File:Boss_Portrait.png|Portrait</GALLERY>"#)
        #expect(boxes[0]["name"] == "Clockwork Sentinel")
        #expect(boxes[1]["image"] == "<Gallery>File:Alt_Portrait.png|Alt</gallery >")
        #expect(boxes[1]["name"] == "Second Sentinel")

        let nowikiMarkup = """
        <NOWIKI>{{Deadly Assault Stage|enemy=HiddenUpper}}</NOWIKI>
        <NoWiki attr="1">{{Deadly Assault Stage|enemy=HiddenMixed}}</nowiki >
        <NOWIKI/>{{Deadly Assault Stage|enemy=AfterSelfClosing}}
        <Gallery />{{Deadly Assault Stage|enemy=AfterGallerySelfClosing}}
        <nowiki>a</nowiki_fake>{{Deadly Assault Stage|enemy=InsideFakeClose}}</nowiki>
        {{Deadly Assault Stage|enemy=OutsideRealClose}}
        """
        let stages = WikiTemplateParser.templates(in: nowikiMarkup, named: "Deadly Assault Stage")
        #expect(stages.compactMap { $0["enemy"] } == [
            "AfterSelfClosing",
            "AfterGallerySelfClosing",
            "OutsideRealClose",
        ])

        let boundaryMarkup = """
        <nowiki2>{{Deadly Assault Stage|enemy=NowikiPrefixNotVerbatim}}</nowiki2>
        <gallery_extra>{{Deadly Assault Stage|enemy=GalleryPrefixNotVerbatim}}</gallery_extra>
        """
        let boundaryStages = WikiTemplateParser.templates(in: boundaryMarkup, named: "Deadly Assault Stage")
        #expect(boundaryStages.compactMap { $0["enemy"] } == [
            "NowikiPrefixNotVerbatim",
            "GalleryPrefixNotVerbatim",
        ])
    }

    @Test func structuredCleaningPreservesBlockHeadingListInlineStageOrder() {
        #expect(WikiTemplateParser.structured("<div>Text</div>* item").text == "Text\n\n* item")
        #expect(WikiTemplateParser.structured("<br>== Heading ==").text == "== Heading ==")
        #expect(WikiTemplateParser.structured("<div>== Heading ==</div>").text == "== Heading ==")
        #expect(WikiTemplateParser.structured("Lead<ref>unclosed note").text == "Leadunclosed note")
        #expect(WikiTemplateParser.structured("Lead<ref>closed note</ref> tail").text == "Lead tail")
    }
}
