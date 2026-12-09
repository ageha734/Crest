using CrestCore.Domain;

namespace CrestCore.Tests;

/// Fresh identities, except that the next one the thread that asked draws
/// waits until the test resumes it, holding that thread where it draws, and
/// each draw runs what the test gave `Drawing`.
internal sealed class PausingIds : IIdSource {
    #region Variables

    private readonly TaskCompletionSource paused = new(TaskCreationOptions.RunContinuationsAsynchronously);
    private readonly ManualResetEventSlim resumed = new();
    private int pausing = -1;

    /// Finishes once the paused thread waits.
    public Task Paused => paused.Task;

    /// Runs on the drawing thread as each identity is drawn, before it is
    /// answered.
    public Action? Drawing { get; set; }

    #endregion

    #region Actions - Pausing

    /// The next identity this thread draws waits until `Resume`.
    public void PauseNextDraw() => Volatile.Write(ref pausing, Environment.CurrentManagedThreadId);

    public void Resume() => resumed.Set();

    #endregion

    #region Actions - Identity supply

    public Guid Next() {
        int thread = Environment.CurrentManagedThreadId;
        if (Interlocked.CompareExchange(ref pausing, -1, thread) == thread) {
            paused.SetResult();
            resumed.Wait();
        }
        Drawing?.Invoke();
        return Guid.NewGuid();
    }

    #endregion
}
