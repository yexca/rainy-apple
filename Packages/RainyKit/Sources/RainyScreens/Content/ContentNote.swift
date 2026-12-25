import RainyAPI

/// What a page says about the content it shows, when the server did not give a newer one.
public enum ContentNote: Equatable, Sendable {
    /// The last request failed. The content is what the server said before that, while the app ran.
    case failed(APIError)
    /// The content is from an earlier run of the app, and nothing newer can be had now.
    case fromLastTime

    /// Nobody has to know that the content is from last time as long as the answer is on its way.
    init?(isFromLastTime: Bool, error: APIError?, isLoading: Bool) {
        guard let error, !(isFromLastTime && isLoading) else { return nil }
        self = isFromLastTime ? .fromLastTime : .failed(error)
    }
}
