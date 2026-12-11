/// The search field's editing rules: its text, its tokens and the one token backspace has selected.
struct SearchEditing<Token: Hashable>: Hashable {
    var text: String
    var tokens: [Token]
    var selected: Token?

    mutating func type(_ text: String) {
        self.text = text
        selected = nil
    }

    mutating func commit(_ token: Token) {
        if !tokens.contains(token) { tokens.append(token) }
        text = ""
        selected = nil
    }

    /// Spends a backspace on the tokens, and says whether it did. With empty text the first press selects the last
    /// token and the second deletes it; a selected token goes first. Otherwise the field deletes a character.
    mutating func backspace() -> Bool {
        if let selected {
            remove(selected)
            return true
        }
        guard text.isEmpty, let last = tokens.last else { return false }
        selected = last
        return true
    }

    mutating func select(_ token: Token) {
        selected = tokens.contains(token) ? token : nil
    }

    mutating func remove(_ token: Token) {
        tokens.removeAll { $0 == token }
        if selected == token { selected = nil }
    }

    mutating func clear() {
        text = ""
        tokens = []
        selected = nil
    }

    /// Submit and close end editing and keep what was typed.
    mutating func end() {
        selected = nil
    }

    /// Dictation adds its words after what was typed before it started.
    static func merge(_ base: String, _ transcript: String) -> String {
        guard !base.isEmpty, !transcript.isEmpty else { return base + transcript }
        return base.last?.isWhitespace == true ? base + transcript : base + " " + transcript
    }
}
