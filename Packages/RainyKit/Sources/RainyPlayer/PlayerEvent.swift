import Foundation
import RainyModel

/// Everything that can happen to the player.
enum PlayerEvent {
    // What the listener does.
    case playList([QueueEntry], startingAt: Int?, shuffled: Bool?)
    case playNext([QueueEntry])
    case addToQueue([QueueEntry])
    case play, pause, togglePlayPause
    case next, previous
    case jump(to: QueueEntry.ID)
    case seek(to: TimeInterval)
    /// Seconds from where the entry is; back when it is negative.
    case skip(by: TimeInterval)
    case remove(Set<QueueEntry.ID>)
    case move(Set<QueueEntry.ID>, before: QueueEntry.ID?)
    case clearQueue, clearUpcoming
    case setShuffled(Bool)
    case setSleep(StopTimer.Sleep?), sleep(minutes: Int), extendSleep(minutes: Int)
    case putBackLeftOutSongs, takeServerQueue
    case activity
    case remote(RemoteCommand)

    case dismiss(PlayerNotices.Kind)
    case change(PlayerSettings)
    case update([Track])

    // What the engine, the system and the app report.
    case signal(LoadTicket, EngineSignal)
    case system(SystemAudioEvent)
    /// The system has a network, another one than before, or none.
    case networkChanged(isAvailable: Bool, isMetered: Bool = false)
    /// The app came to the front, or something else says that the server may answer again.
    case connectionMayBeBack
    case enteredBackground
    case timePassed
    case close(forgetsQueue: Bool)

    // Answers to effects.
    case deviceQueue(ArchivedQueue?)
    /// Nil when the server could not be asked.
    case serverQueue(ServerQueueContent?)
    case serverState(ServerState, question: Int)
    case bookmark(Result<TimeInterval?, ServiceError>, of: Track.ID)
    case bookmarkNotSaved(Track.ID)
    /// Nil when the request failed.
    case songs([Track]?, request: Int)
    case loudness(Result<Loudness, ServiceError>, of: Track.ID)
    case serverQueueSaved(Bool)
}

/// The server's queue with everything that is needed to play it.
struct ServerQueueContent {
    let queue: ServerQueue
    let segments: [Track.ID: [TrackSegment]]
}

/// What `PlayerStore` does for the player.
enum PlayerEffect: Equatable {
    case load(LoadRequest), preload(LoadRequest), cancelPreload
    case play, pause, stop
    /// File time.
    case seek(to: TimeInterval)
    case setGain(Float, for: LoadTicket, over: TimeInterval)
    case setRate(Double, for: LoadTicket)
    case setVolume(Float, over: TimeInterval)
    case show(NowPlayingInfo?)

    case checkServer(question: Int)
    case reportBrokenFile(URL, of: Track.ID)
    case readBookmark(Track.ID)
    case findSongs(SongSearch.Request)
    case measureLoudness(Track.ID)
    /// Nobody waits for the answer any more.
    case cancel(Lookup)

    case saveBookmark(TimeInterval?, for: Track.ID)
    case reportNowPlaying(Track.ID)
    case submitPlay(Track.ID, startedAt: Date)
    case saveServerQueue(ServerQueueUpdate)
    case archive(ArchivedQueue)
    case archivePlace(ArchivedPlace)
    case clearArchive

    enum Lookup: Hashable { case server, bookmark, songs, loudness }
}
