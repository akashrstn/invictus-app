/// The hello-world's only logic, kept apart from the view so it can be tested.
struct TapCounter: Equatable {
    private(set) var count = 0
    mutating func tap() { count += 1 }
    var label: String { count == 1 ? "1 tap" : "\(count) taps" }
}
