/// The app's handle on photo memories (#290), for the places outside the Features package.
public enum PhotoMemories {
    /// Forgets the whole-library scan and every decision about it: UI tests start clean, and
    /// Delete all data leaves nothing behind.
    @MainActor
    public static func reset() {
        MemoriesModel.reset()
    }
}
