/// The text a `s///` replacement builds up, with GNU's `\U`, `\L`,
/// `\u`, `\l` and `\E` applied as pieces are added.
struct ReplacementText {

    private(set) var text = ""
    private var lasting: Character = "E"
    private var next: Character?

    mutating func change(_ letter: Character) {
        if letter.isUppercase { lasting = letter } else { next = letter }
    }

    static func += (built: inout Self, piece: String) {
        guard !piece.isEmpty else { return }
        var piece = piece
        switch built.lasting {
        case "U": piece = piece.uppercased()
        case "L": piece = piece.lowercased()
        default: break
        }
        if let next = built.next {
            let first = String(piece.removeFirst())
            piece = (next == "u" ? first.uppercased() : first.lowercased()) + piece
            built.next = nil
        }
        built.text += piece
    }
}
