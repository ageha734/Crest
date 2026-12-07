using System.Buffers;
using System.Collections.Immutable;
using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

using CrestCore.Contracts;
using CrestCore.Domain;

namespace CrestCore.Application;

/// A Space's palette memory as the device store keeps it: one JSON document
/// with when it began, each place's decay day and last typed time, and each
/// pick. A part it cannot read is left out; a document it cannot read at all
/// reads as no memory.
internal static class PaletteMemoryDocument {
    #region Static Variables

    private const string SinceKey = "since";
    private const string PlacesKey = "places";
    private const string PlaceKey = "place";
    private const string DecayDayKey = "decayDay";
    private const string TypedAtKey = "typedAt";
    private const string ChoicesKey = "choices";
    private const string TextKey = "text";
    private const string KindKey = "kind";
    private const string ValueKey = "value";
    private const string UsesKey = "uses";
    private const string UsedAtKey = "usedAt";

    #endregion

    #region Actions - Reading

    /// The memory `document` holds, or null when it does not read.
    public static PaletteMemory? Read(string? document) {
        if (document is null) return null;
        try {
            if (JsonNode.Parse(document, documentOptions: JsonDepth.Preferences.Options) is not JsonObject value
                || Date(value[SinceKey]) is not { } since) return null;
            var places = ImmutableDictionary.CreateBuilder<string, PlaceUse>(StringComparer.Ordinal);
            foreach (var place in (value[PlacesKey] as JsonArray ?? []).OfType<JsonObject>())
                if (Text(place[PlaceKey]) is { } key && Number(place[DecayDayKey]) is { } decayDay)
                    places[key] = new(decayDay, Date(place[TypedAtKey]));
            var choices = ImmutableList.CreateBuilder<PaletteChoice>();
            foreach (var choice in (value[ChoicesKey] as JsonArray ?? []).OfType<JsonObject>())
                if (Text(choice[TextKey]) is { } text && PaletteDestinationKind.Named(Text(choice[KindKey])) is { } kind
                    && Text(choice[ValueKey]) is { } target && Number(choice[UsesKey]) is { } uses && Date(choice[UsedAtKey]) is { } usedAt)
                    choices.Add(new(text, PaletteDestination.Named(kind, target), uses, usedAt));
            return new(since, places.ToImmutable(), choices.ToImmutable());
        } catch (JsonException) {
            return null;
        } catch (InvalidOperationException) {
            return null;
        }
    }

    #endregion

    #region Actions - Writing

    /// `memory` as its one document, streamed directly with `Utf8JsonWriter` to
    /// avoid allocating thousands of `JsonObject` / `JsonValue` DOM nodes.
    public static string Write(PaletteMemory memory) {
        ArgumentNullException.ThrowIfNull(memory);
        var sortedPlaces = memory.Places.ToArray();
        Array.Sort(sortedPlaces, static (left, right) => StringComparer.Ordinal.Compare(left.Key, right.Key));
        var buffer = new ArrayBufferWriter<byte>(Math.Max(512, sortedPlaces.Length * 128 + memory.Choices.Count * 160));
        Span<char> dateChars = stackalloc char[33];
        using (var writer = new Utf8JsonWriter(buffer)) {
            writer.WriteStartObject();
            WriteDate(writer, SinceKey, memory.Since, dateChars);
            writer.WriteStartArray(PlacesKey);
            for (int index = 0; index < sortedPlaces.Length; index++) {
                var (placeKey, use) = sortedPlaces[index];
                writer.WriteStartObject();
                writer.WriteString(PlaceKey, placeKey);
                writer.WriteNumber(DecayDayKey, use.DecayDay);
                if (use.TypedAt is { } typed) WriteDate(writer, TypedAtKey, typed, dateChars);
                else writer.WriteNull(TypedAtKey);
                writer.WriteEndObject();
            }
            writer.WriteEndArray();
            writer.WriteStartArray(ChoicesKey);
            foreach (var choice in memory.Choices) {
                writer.WriteStartObject();
                writer.WriteString(TextKey, choice.Text);
                writer.WriteString(KindKey, choice.Destination.Kind.Name);
                writer.WriteString(ValueKey, choice.Destination.Value);
                writer.WriteNumber(UsesKey, choice.Uses);
                WriteDate(writer, UsedAtKey, choice.LastUsedAt, dateChars);
                writer.WriteEndObject();
            }
            writer.WriteEndArray();
            writer.WriteEndObject();
        }
        return Encoding.UTF8.GetString(buffer.WrittenSpan);
    }

    private static void WriteDate(Utf8JsonWriter writer, string propertyName, DateTimeOffset date, Span<char> buffer) {
        if (date.ToUniversalTime().TryFormat(buffer, out int written, "O", CultureInfo.InvariantCulture))
            writer.WriteString(propertyName, buffer[..written]);
        else
            writer.WriteString(propertyName, Spelled(date));
    }

    #endregion

    #region Actions - Support

    private static string Spelled(DateTimeOffset date) => date.ToUniversalTime().ToString("O", CultureInfo.InvariantCulture);

    private static DateTimeOffset? Date(JsonNode? node) =>
        Text(node) is { } text && DateTimeOffset.TryParse(text, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out var date)
            ? date : null;

    private static string? Text(JsonNode? node) => node is JsonValue value && value.TryGetValue<string>(out var text) ? text : null;

    private static double? Number(JsonNode? node) =>
        node is JsonValue value && value.TryGetValue<double>(out var number) && double.IsFinite(number) ? number : null;

    #endregion
}
