using System.Globalization;
using System.Text;

namespace CrestCore.Domain;

/// Writes comma-separated text as RFC 4180 spells it: every field in double
/// quotes, its own quotes doubled, and every row, the last included, ended by
/// a carriage return and a line feed. A field a spreadsheet could interpret
/// as a formula starts with an apostrophe; an original leading apostrophe is
/// doubled so `Restore` reverses the encoding.
public static class CsvWriter {
    #region Actions - Writing

    /// `rows` as CSV text.
    public static string Write(IEnumerable<IReadOnlyList<string>> rows) {
        ArgumentNullException.ThrowIfNull(rows);
        var text = new StringBuilder();
        foreach (var row in rows) {
            for (int index = 0; index < row.Count; index++) {
                if (index > 0) text.Append(',');
                string field = SpreadsheetSafe(row[index]);
                text.Append('"').Append(field.Replace("\"", "\"\"", StringComparison.Ordinal)).Append('"');
            }
            text.Append("\r\n");
        }
        return text.ToString();
    }

    /// A field written by `Write`, restored to its original text.
    internal static string Restore(string field) {
        ArgumentNullException.ThrowIfNull(field);
        if (field.Length < 2 || field[0] != '\'') return field;
        string restored = field[1..];
        return restored[0] == '\'' || FormulaActive(restored) ? restored : field;
    }

    /// `field` made inert in spreadsheets without losing its original text.
    private static string SpreadsheetSafe(string field) {
        ArgumentNullException.ThrowIfNull(field);
        return field.StartsWith('\'') || FormulaActive(field) ? $"'{field}" : field;
    }

    /// Whether a spreadsheet could treat `field` as a formula, including
    /// after leading whitespace, control or format characters it may ignore.
    private static bool FormulaActive(string field) {
        int index = 0;
        while (index < field.Length && IgnoredBySpreadsheet(field[index])) {
            if (field[index] is '\t' or '\r' or '\n') return true;
            index++;
        }
        return index < field.Length && field[index] is '=' or '+' or '-' or '@';
    }

    /// Whether a spreadsheet may ignore `character` before deciding that a
    /// cell is a formula.
    private static bool IgnoredBySpreadsheet(char character) =>
        char.IsWhiteSpace(character) || char.IsControl(character)
            || char.GetUnicodeCategory(character) == UnicodeCategory.Format;

    #endregion
}
