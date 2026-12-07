using System.Text;
using System.Text.RegularExpressions;

namespace CrestCore.Application;

/// A filter list's text as its maintainers publish it, which reads its own
/// header and resolves its conditional blocks. uBlock Origin's lists wrap rules
/// meant for some platforms in `!#if` … `!#else` … `!#endif`; the engine reads
/// every directive as a comment, so a list goes to it only once the blocks that
/// do not apply are left out.
internal sealed partial class FilterListText {
    #region Static Variables

    /// The longest interval a list's `Expires` header may ask for, as the
    /// filter-list convention caps it.
    private static readonly TimeSpan LongestExpiry = TimeSpan.FromDays(14);

    #endregion

    #region Variables

    public string Text { get; }

    #endregion

    #region Constructors

    public FilterListText(string text) {
        ArgumentNullException.ThrowIfNull(text);
        Text = text;
    }

    #endregion

    #region Actions - Header

    /// Advances `remaining` past the next line feed, yielding the line without
    /// a trailing carriage return. Splits on `\n` alone so no other separator
    /// can start a rule the engine does not see as one.
    private static bool NextLine(ref ReadOnlySpan<char> remaining, ref bool done, out ReadOnlySpan<char> line) {
        if (done) {
            line = default;
            return false;
        }
        int newline = remaining.IndexOf('\n');
        if (newline < 0) {
            line = remaining;
            remaining = default;
            done = true;
        } else {
            line = remaining[..newline];
            remaining = remaining[(newline + 1)..];
        }
        if (line.EndsWith('\r')) line = line[..^1];
        return true;
    }

    /// How long the list says a copy stays current, from its `! Expires:`
    /// header, or null when it says nothing the convention allows.
    public TimeSpan? Expiry() {
        var remaining = Text.AsSpan();
        bool done = false;
        while (NextLine(ref remaining, ref done, out var line)) {
            if (line.Length == 0 || line[0] == '[') continue;
            if (line[0] != '!') break;
            if (line.IndexOf("expires:", StringComparison.OrdinalIgnoreCase) < 0) continue;
            var match = ExpiresHeader().Match(line.ToString());
            if (!match.Success) continue;
            if (!int.TryParse(match.Groups["amount"].Value, System.Globalization.NumberStyles.None,
                    System.Globalization.CultureInfo.InvariantCulture, out int amount))
                return null;
            var expiry = match.Groups["unit"].Value.StartsWith('h') ? TimeSpan.FromHours(amount) : TimeSpan.FromDays(amount);
            return amount > 0 && expiry <= LongestExpiry ? expiry : null;
        }
        return null;
    }

    [GeneratedRegex(@"^!\s*Expires:\s*(?<amount>[0-9]{1,3})\s*(?<unit>hours?|days?)\b", RegexOptions.IgnoreCase)]
    private static partial Regex ExpiresHeader();

    /// How many rules the list holds: its lines that are neither empty, a
    /// comment, nor a section header.
    public int RuleCount() {
        int count = 0;
        var remaining = Text.AsSpan();
        bool done = false;
        while (NextLine(ref remaining, ref done, out var line)) {
            var rule = line.Trim();
            if (rule.Length > 0 && rule[0] != '!' && rule[0] != '[') count++;
        }
        return count;
    }

    /// What the list calls itself, from its `! Title:` header, or null.
    public string? Title() {
        var remaining = Text.AsSpan();
        bool done = false;
        while (NextLine(ref remaining, ref done, out var line)) {
            if (line.Length == 0 || line[0] == '[') continue;
            if (line[0] != '!') break;
            if (line.IndexOf("title:", StringComparison.OrdinalIgnoreCase) < 0) continue;
            var match = TitleHeader().Match(line.ToString());
            if (match.Success) return match.Groups["title"].Value.Trim() is { Length: > 0 and <= 200 } title ? title : null;
        }
        return null;
    }

    [GeneratedRegex(@"^!\s*Title:\s*(?<title>.+)$", RegexOptions.IgnoreCase)]
    private static partial Regex TitleHeader();

    #endregion

    #region Actions - Conditions

    /// The list with each `!#if` block resolved for a platform where exactly
    /// the tokens in `conditions` hold: a block whose condition fails is left
    /// out, as is the `!#else` half of one that holds. A token no platform names,
    /// such as another blocker's, never holds. An `!#include` is left out too:
    /// the lists Crest downloads arrive with their parts inlined.
    public string Resolved(IReadOnlySet<string> conditions) {
        ArgumentNullException.ThrowIfNull(conditions);
        var resolved = new StringBuilder(Text.Length + 1);
        // Whether each open block's current half applies, and whether every
        // block around it does.
        var blocks = new Stack<(bool Holds, bool Enclosed)>();
        bool applies = true;
        var remaining = Text.AsSpan();
        bool done = false;
        while (NextLine(ref remaining, ref done, out var line)) {
            var trimmed = line.Trim();
            if (trimmed.Length >= 2 && trimmed[0] == '!' && trimmed[1] == '#') {
                if (trimmed.StartsWith("!#if", StringComparison.Ordinal)) {
                    bool holds = Condition.Holds(trimmed[4..], conditions);
                    blocks.Push((holds, applies));
                    applies = applies && holds;
                    continue;
                }
                if (trimmed.StartsWith("!#else", StringComparison.Ordinal)) {
                    if (blocks.TryPop(out var block)) {
                        blocks.Push((!block.Holds, block.Enclosed));
                        applies = block.Enclosed && !block.Holds;
                    }
                    continue;
                }
                if (trimmed.StartsWith("!#endif", StringComparison.Ordinal)) {
                    if (blocks.TryPop(out var block)) applies = block.Enclosed;
                    continue;
                }
                if (trimmed.StartsWith("!#include", StringComparison.Ordinal)) continue;
            }
            if (applies) resolved.Append(line).Append('\n');
        }
        return resolved.ToString();
    }

    /// A `!#if` condition: tokens joined by `&&` and `||`, each negated by `!`
    /// and grouped by parentheses, as uBlock Origin writes them.
    private ref struct Condition {
        private readonly ReadOnlySpan<char> text;
        private readonly IReadOnlySet<string> conditions;
        private int position;

        private Condition(ReadOnlySpan<char> text, IReadOnlySet<string> conditions) {
            this.text = text;
            this.conditions = conditions;
            position = 0;
        }

        /// Whether `expression` holds; one that does not read never holds.
        public static bool Holds(ReadOnlySpan<char> expression, IReadOnlySet<string> conditions) {
            var condition = new Condition(expression, conditions);
            bool holds = condition.Either(out bool valid);
            condition.SkipSpace();
            return valid && condition.position == condition.text.Length && holds;
        }

        private bool Either(out bool valid) {
            bool holds = Both(out valid);
            while (valid && Takes("||")) holds |= Both(out valid);
            return holds;
        }

        private bool Both(out bool valid) {
            bool holds = Term(out valid);
            while (valid && Takes("&&")) holds &= Term(out valid);
            return holds;
        }

        private bool Term(out bool valid) {
            if (Takes("!")) return !Term(out valid);
            if (Takes("(")) {
                bool holds = Either(out valid);
                valid = valid && Takes(")");
                return holds;
            }
            SkipSpace();
            int start = position;
            while (position < text.Length && (char.IsAsciiLetterOrDigit(text[position]) || text[position] == '_')) position++;
            valid = position > start;
            return valid && conditions.Contains(text[start..position].ToString());
        }

        private bool Takes(string token) {
            SkipSpace();
            if (!text[position..].StartsWith(token, StringComparison.Ordinal)) return false;
            position += token.Length;
            return true;
        }

        private void SkipSpace() {
            while (position < text.Length && char.IsWhiteSpace(text[position])) position++;
        }
    }

    #endregion
}
