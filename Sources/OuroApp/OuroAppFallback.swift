/// Why the app's own screen can't show. The app gives a page for each; ``storeInUse`` is the only one with a way to carry on.
public enum OuroAppFallback: String, Sendable {
    /// Another copy of the app has the store, or it can't be opened, which goes to the host's `report`. Offer to carry on here.
    case storeInUse = "store-in-use"
    /// The shared code and the host don't speak the same version: the app needs an update.
    case version
    /// The shared code stopped. It starts again when the app is closed fully and opened.
    case brainStopped = "brain-stopped"
    /// The shared code has stopped soon after its start, twice in a row.
    case badStarts = "bad-starts"
}
