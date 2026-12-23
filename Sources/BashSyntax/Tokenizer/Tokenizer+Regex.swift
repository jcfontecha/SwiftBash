extension Tokenizer {

    /// The word after `=~` in `[[ … ]]`: a regular expression, whose
    /// parentheses, bars and angle brackets are its own rather than the
    /// shell's. It ends at a blank outside quotes, parentheses and
    /// brackets. Nil when there is none on this line.
    func readRegex() -> Token? {
        while let char = peek(), SyntaxClass.isBlank(char) { index += 1 }
        let start = index
        var flags: TokenFlags = []
        var parens = 0
        var quote: Character?
        while let char = peek(), char != "\n" {
            if char == "\\", quote != "'", peek(offset: 1) != nil {
                index += 2
                continue
            }
            if let open = quote {
                if char == open { quote = nil }
            } else if char == "'" || char == "\"" {
                quote = char
                flags.insert(.quoted)
            } else if SyntaxClass.isBlank(char), parens == 0 {
                break
            } else if char == "(" {
                parens += 1
            } else if char == ")" {
                guard parens > 0 else { break }
                parens -= 1
            }
            if char == "$" { flags.insert(.hasDollar) }
            index += 1
        }
        guard index > start else { return nil }
        return Token(type: .word, value: String(chars[start..<index]), range: start..<index, flags: flags)
    }
}
