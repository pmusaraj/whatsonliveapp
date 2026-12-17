import Observation

@Observable
@MainActor
final class GuideHorizontalScrollState {
    var offset: Double = 0
}
