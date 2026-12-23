import Observation
import RainyModel

/// The song whose file the listener wants to look into.
@Observable
final class SegmentsRequest {
    var track: Track?
}
