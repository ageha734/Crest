using System.Text;

namespace CrestCore.Application;

internal sealed partial class FilterLibrary {
    #region Variables

    private ContentFilter? protectedScriptlets;
    private string? protectedScriptletKey;
    private bool protectsScriptlets;
    private bool buildingProtectedScriptlets;

    #endregion

    #region Actions - Protected scriptlets

    private List<(string Name, string Digest)> ProtectedInputs(FilterPreferences chosen) {
        var inputs = new List<(string Name, string Digest)>();
        if (copies.GetValueOrDefault(ResourcesName)?.Digest != resourcesDigest) return inputs;
        foreach (var source in Lists(chosen).Where(IsCatalog)) {
            if (copies.GetValueOrDefault(source.Name) is { Native: true, Digest: { } digest })
                inputs.Add((source.Name, digest));
        }
        if (inputs.Count > 0) inputs.Add((ResourcesName, resourcesDigest));
        return inputs;
    }

    private void RebuildProtectedScriptlets(FilterPreferences chosen) {
        lock (gate) {
            if (stopped || !protectsScriptlets) return;
            var inputs = ProtectedInputs(chosen);
            string key = EngineKey(inputs);
            if (protectedScriptletKey == key) return;
            Retire(protectedScriptlets);
            protectedScriptlets = null;
            protectedScriptletKey = null;
            if (buildingProtectedScriptlets || inputs.Count == 0) return;
            buildingProtectedScriptlets = true;
            StartWorker(() => BuildProtectedScriptlets(key, inputs));
        }
    }

    private void BuildProtectedScriptlets(string key, IReadOnlyList<(string Name, string Digest)> inputs) {
        ContentFilter? built = null;
        try {
            if (VerifiedText(ResourcesName, resourcesDigest) is { } resources) {
                built = SavedEngine(key, resources, prefix: "protected-");
                if (built is null) {
                    // An editable rule or a custom URL can be set by the
                    // interface. Neither may contribute code in a protected page.
                    var catalog = inputs.Where(input => input.Name != ResourcesName)
                        .Select(input => VerifiedText(input.Name, input.Digest)).OfType<string>()
                        .Select(text => new FilterListText(text).Resolved(engineConditions)).ToList();
                    if (catalog.Count > 0) {
                        built = ContentFilter.Compile(catalog, [], resources);
                        SaveEngine(key, built, prefix: "protected-");
                    }
                }
            }
        } catch (Exception error) when (error is InvalidOperationException or IOException or UnauthorizedAccessException
            or DllNotFoundException or EntryPointNotFoundException) {
        } finally {
            var chosen = preferences();
            bool superseded;
            lock (gate) {
                buildingProtectedScriptlets = false;
                superseded = key != EngineKey(ProtectedInputs(chosen));
                if (!stopped && !superseded) {
                    protectedScriptletKey = key;
                    protectedScriptlets = built;
                } else {
                    built?.Dispose();
                }
            }
            if (superseded) RebuildProtectedScriptlets(chosen);
            else ReclaimCompilationMemory();
        }
    }

    private string? VerifiedText(string name, string digest) {
        // Keep a UTF-8 BOM, if present, for the digest; the normal file reader
        // removes it. This also rejects a file left ahead of its saved state.
        var text = folder is null ? ReadText(name) : Encoding.UTF8.GetString(File.ReadAllBytes(Path.Combine(folder, "lists", name + ".txt")));
        return text is not null && Digest(text) == digest ? text : null;
    }

    private void Retire(ContentFilter? filter) {
        if (filter is null) return;
        if (engineReaders == 0) filter.Dispose();
        else retiredEngines.Add(filter);
    }

    #endregion
}
