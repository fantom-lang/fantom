//
// Copyright (c) 2024, Brian Frank and Andy Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   01 Nov 2024  Matthew Giannini  Creation
//

@Js
class XetodocExtTest : Test
{
  Xetodoc? xetodoc

  override Void setup() { this.xetodoc = Xetodoc() }

  private Str toHtml(Str src) { xetodoc.toHtml(src) }

  Void testInlineCode()
  {
    // sanity check that backticks renders as inline code
    verifyEq(toHtml("`code`"), "<p><code>code</code></p>\n")
  }

  Void testBracketLinks()
  {
    verifyEq(toHtml("[a]"), """<p><a href="a">a</a></p>\n""")
    verifyEq(toHtml("Use [now()] for timestamp"), """<p>Use <a href="now()">now()</a> for timestamp</p>\n""")
    verifyEq(toHtml("Str[]"), """<p>Str[]</p>\n""")
  }

  // Void testBacktickLinks()
  // {
  //   // doc := parser.parse("`url`\n\n[url](url)\n\n![imgUrl](imgUrl)")
  //   // Node.dumpTree(doc)
  //   // echo("===")
  //   // echo(renderer.render(doc))
  // }

  Void testHeadingAnchor()
  {
    // simple test
    verifyEq(toHtml("# Intro"), """<h1 id="intro">Intro</h1>\n""")

    // ignore formatting
    verifyEq(toHtml("# _Intro_ Section"), """<h1 id="intro-section"><em>Intro</em> Section</h1>\n""")

    // handle duplicate section ids
    verifyEq(toHtml("# Intro\n# Intro"), """<h1 id="intro">Intro</h1>\n<h1 id="intro-1">Intro</h1>\n""")

    // text and code mixed
    verifyEq(toHtml("## `Heading` 2"), """<h2 id="heading-2"><code>Heading</code> 2</h2>\n""")

    // whacky symbols and spacing
    verifyEq(toHtml("# Heading#!\tNoSpace!!!  "), """<h1 id="headingnospace">Heading#!\tNoSpace!!!</h1>\n""")

    // hyphens and underscores are kept
    verifyAnchor("foo-bar_baz",          "foo-bar_baz")
    verifyAnchor("Hello, World! (v2.0)", "hello-world-v20")

    // unicode letters are kept and lower cased
    verifyAnchor("Café Résumé",  "café-résumé")
    verifyAnchor("Über alles",   "über-alles")
    verifyAnchor("Привет Мир",   "привет-мир")
    verifyAnchor("日本語",        "日本語")
    verifyAnchor("हिन्दी",          "हिन्दी")
    verifyAnchor("\u{1d49c}bc",  "\u{1d49c}bc")

    // emoji, symbols, and presentation selectors are removed
    verifyAnchor("\u{1f3e2} Building",   "-building")
    verifyAnchor("\u2705\uFE0F Done",    "-done")
    verifyAnchor("a\u00b2b \u00bd",      "ab-")

    // nothing left uses default id
    verifyEq(toHtml("# \u{1f5d1}\n# !!!"), """<h1 id="id">\u{1f5d1}</h1>\n<h1 id="id-1">!!!</h1>\n""")
  }

  Void testChapterAnchors()
  {
    src := Str<|# Intro
                ## _Intro_ Section
                ## [Foo](bar) Link
                ## `Code` and *stars*
                ## 🗑 Trash
                ## Café
                ## Intro
                |>
    chapter := XetodocChapter.parse(src)
    verifyEq(chapter.byId.keys.sort, ["intro", "intro-section", "foo-link", "code-and-stars", "-trash", "café", "intro-1"].sort)

    // chapter anchors match the ids rendered in the html
    html := toHtml(src)
    chapter.byId.keys.each |id| { verify(html.contains("id=\"${id}\""), id) }
  }

  Void testChapterTree()
  {
    src := Str<|## Orgs
                ### New Org
                ### Edit Org
                ## Licenses
                ### New License
                |>
    chapter := XetodocChapter.parse(src)
    verifyEq(chapter.top.map |h->Str| { h.text }, ["Orgs", "Licenses"])
    verifyEq(chapter.top[0].children.map |h->Str| { h.text }, ["New Org", "Edit Org"])
    verifyEq(chapter.top[1].children.map |h->Str| { h.text }, ["New License"])
  }

  private Void verifyAnchor(Str heading, Str anchor)
  {
    verifyEq(Parser().parse("# ${heading}").firstChild->anchor, anchor)
  }

  Void testVideo()
  {
    // the supported query params only feed the embed url
    verifyVideo("![Demo](video://loom/abc?sid=s1)", "https://www.loom.com/embed/abc?sid=s1")
    verifyVideo("![Demo](video://youtu.be/abc?si=s1)", "https://www.youtube.com/embed/abc?si=s1")
    verifyVideo("![Demo](video://youtube/abc?si=s1)", "https://www.youtube.com/embed/abc?si=s1")
    verifyVideo("![Demo](video://vimeo/123)", "https://player.vimeo.com/video/123")
    verifyVideo("![Demo](video://vimeo/123?h=abc)", "https://player.vimeo.com/video/123?h=abc")

    // query params never become iframe attributes
    html := toHtml("![v](video://vimeo/123?onload=alert(1)&srcdoc=&lt;script&gt;x&lt;/script&gt;)")
    verifyFalse(html.contains(" onload="), html)
    verifyFalse(html.contains(" srcdoc="), html)
    html = toHtml("![v](video://loom/abc?sid=s1&src=javascript:alert(1))")
    verify(html.contains("src=\"https://www.loom.com/embed/abc?sid=s1\""), html)
    verifyFalse(html.contains("src=\"javascript:"), html)
    html = toHtml("![v](video://youtube/abc?si=s1&onload=alert(1))")
    verifyFalse(html.contains(" onload="), html)
    verifyFalse(html.contains(" si="), html)
  }

  private Void verifyVideo(Str src, Str embed)
  {
    html := toHtml(src)
    verify(html.contains("<div class=\"xetodoc-video\"><iframe "), html)
    verify(html.contains("src=\"${embed}\""), html)
    verify(html.contains("title=\"Demo\""), html)
  }

  Void testIgnoreHtml()
  {
    // xetodoc.onWarn |node, msg| { echo("${node.loc}: ${msg}") }
    verifyEq(toHtml("Foo<h1>H1</h1>\n<h2>H2</h2>\n\nText"), "<p>FooH1</p>\n<p>Text</p>\n")
  }
}

@Js
@NoDoc class TestLinkResolver : LinkResolver
{
  override Void resolve(LinkNode node)
  {
    node.destination = "/resolved"
    node.isCode = node is Link
    node.setText("resolved")
  }
}