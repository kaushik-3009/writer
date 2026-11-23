import Foundation

/// The byte-based word count must agree with counting runs between spaces, tabs and line breaks.
func testWordCount() {
    func slow(_ s: String) -> Int {
        var n = 0, inWord = false
        for u in s.utf16 {
            if u == 32 || u == 10 || u == 9 || u == 13 { inWord = false } else if !inWord { inWord = true; n += 1 }
        }
        return n
    }
    for s in ["", "   ", "one", "two words", "  lead and trail  ", "tabs\tand\nlines\r\nhere",
              "café naïve — résumé", "日本語 のテキスト", "emoji 👍🏽 and 🇮🇳 flags", "a\u{00A0}b", "**bold** [[Link|alias]]"] {
        check("word count: \(s.debugDescription)", "\(EditorViewController.countWords(s))", "\(slow(s))")
    }
    let bridged = ("one two three" as NSString).mutableCopy() as! NSMutableString
    check("word count: bridged string", "\(EditorViewController.countWords(bridged as String))", "3")
}
