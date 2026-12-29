import ExampleCore
import Testing

struct CounterTests {
    @Test(arguments: [1, 5])
    func recordsEachPress(times: Int) {
        var counter = Counter()
        for _ in 0..<times { counter.record() }
        #expect(counter.presses == times)
    }

    @Test func stopsAtTheLimit() async {
        await #expect(processExitsWith: .failure) {
            var counter = Counter()
            for _ in 0...100 { counter.record() }
        }
    }
}
