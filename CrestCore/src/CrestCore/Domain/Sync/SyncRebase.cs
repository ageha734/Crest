namespace CrestCore.Domain;

/// One value as a merge made it from `Basis`, and as the edits that landed
/// while the merge computed left it, `Edited`. Carrying those edits onto the
/// merge keeps whichever side changed the value, or both when they made the
/// same change; a value both changed differently cannot be carried, and the
/// merge computes again from the edited state.
internal readonly record struct SyncRebase<T>(T Merged, T Basis, T Edited) {
    #region Actions - Carrying

    /// The value with the edits carried onto the merge, or false when both
    /// changed it differently.
    public bool TryCarry(out T value) {
        var comparer = EqualityComparer<T>.Default;
        if (comparer.Equals(Edited, Basis)) value = Merged;
        else if (comparer.Equals(Merged, Basis) || comparer.Equals(Merged, Edited)) value = Edited;
        else {
            value = Merged;
            return false;
        }
        return true;
    }

    #endregion
}
