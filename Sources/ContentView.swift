import SwiftUI

struct ContentView: View {
    @State private var counter = TapCounter()

    private var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "Version \(v) (build \(b))"
    }

    var body: some View {
        VStack(spacing: 16) {
            Text("Invictus").font(.system(size: 44, weight: .heavy, design: .rounded))
            Text(version).foregroundStyle(.secondary)
            Text(counter.label)
                .font(.system(.title2, design: .rounded).weight(.bold))
                .accessibilityIdentifier("tapCount")
            Button("Tap") { counter.tap() }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .accessibilityIdentifier("tapButton")
        }
        .padding()
    }
}
