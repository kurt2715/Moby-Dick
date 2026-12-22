@MainActor final class Latest {
    private var version=0
    private var task: Task<Void,Never>?
    func submit<T:Sendable>(_ operation:@escaping @Sendable () async throws -> T,
                            apply:@escaping (Result<T,Error>)->Void) {
        version += 1
        let id=version
        task?.cancel()
        task=Task {
            let value:Result<T,Error>
            do { value = .success(try await operation()) }
            catch { value = .failure(error) }
            if id==version { apply(value) }
        }
    }
}
