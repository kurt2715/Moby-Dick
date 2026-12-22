import Foundation
@main struct Race {
    @MainActor static func main() async {
        let latest=Latest()
        var output=[String]()
        var release:CheckedContinuation<String,Never>?
        latest.submit({
            await withCheckedContinuation { continuation in
                Task { @MainActor in release=continuation }
            }
        }) { output.append(try! $0.get()) }
        while release==nil { await Task.yield() }
        latest.submit({ "new" }) { output.append(try! $0.get()) }
        while output.isEmpty { await Task.yield() }
        release?.resume(returning:"stale")
        try! await Task.sleep(nanoseconds:100_000_000)
        precondition(output==["new"])
        print("旧请求未覆盖当前结果")
    }
}
