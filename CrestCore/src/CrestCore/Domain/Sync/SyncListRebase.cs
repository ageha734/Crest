namespace CrestCore.Domain;

/// One list of items with identities, as a merge made it from `Basis`, and as
/// the edits that landed while the merge computed left it, `Edited`. The edits
/// carry item by item: an item they changed or removed that the merge left as
/// it was takes the edit, and an item they added goes after the item it
/// follows in `Edited`. Edits that moved items the list kept, or that touch an
/// item the merge changed or removed, cannot be carried.
internal readonly record struct SyncListRebase<T>(IReadOnlyList<T> Merged, IReadOnlyList<T> Basis, IReadOnlyList<T> Edited,
    Func<T, Guid> Identity) where T : notnull {
    #region Actions - Carrying

    /// The list with the edits carried onto the merge, or null when they
    /// cannot be.
    public IReadOnlyList<T>? Carried() {
        if (ReferenceEquals(Edited, Basis) || Edited.SequenceEqual(Basis)) return Merged;
        if (ReferenceEquals(Merged, Basis) || Merged.SequenceEqual(Basis)) return Edited;
        var identity = Identity;
        var comparer = EqualityComparer<T>.Default;
        if (Indexed(Basis) is not { } before || Indexed(Edited) is not { } after || Indexed(Merged) is not { } merged) return null;
        // The items both lists hold keep their order, or the edits moved one.
        if (!Basis.Select(identity).Where(after.ContainsKey).SequenceEqual(Edited.Select(identity).Where(before.ContainsKey))) return null;
        var replaced = new Dictionary<Guid, T>();
        var removed = new HashSet<Guid>();
        foreach (var (id, item) in before) {
            bool held = merged.TryGetValue(id, out var current);
            if (after.TryGetValue(id, out var edited)) {
                if (comparer.Equals(item, edited)) continue;
                if (!held || !comparer.Equals(current, item) && !comparer.Equals(current, edited)) return null;
                replaced[id] = edited;
            } else if (held) {
                if (!comparer.Equals(current, item)) return null;
                removed.Add(id);
            }
        }
        // Each added item goes after the item it follows that the list kept, in the order the edits added them.
        var added = new Dictionary<Guid, List<T>>();
        List<T> leading = [];
        Guid? anchor = null;
        foreach (var item in Edited) {
            var id = identity(item);
            if (before.ContainsKey(id)) {
                anchor = id;
                continue;
            }
            if (merged.ContainsKey(id)) return null;
            if (anchor is { } follows) {
                if (!merged.ContainsKey(follows)) return null;
                if (!added.TryGetValue(follows, out var following)) added[follows] = following = [];
                following.Add(item);
            } else {
                leading.Add(item);
            }
        }
        var carried = new List<T>(Merged.Count + leading.Count);
        carried.AddRange(leading);
        foreach (var item in Merged) {
            var id = identity(item);
            if (removed.Contains(id)) continue;
            carried.Add(replaced.TryGetValue(id, out var edited) ? edited : item);
            if (added.TryGetValue(id, out var following)) carried.AddRange(following);
        }
        return carried;
    }

    /// The items of `items` by identity, or null when two share one.
    private Dictionary<Guid, T>? Indexed(IReadOnlyList<T> items) {
        var indexed = new Dictionary<Guid, T>(items.Count);
        foreach (var item in items) {
            if (!indexed.TryAdd(Identity(item), item)) return null;
        }
        return indexed;
    }

    #endregion
}
