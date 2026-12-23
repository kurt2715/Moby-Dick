import Foundation

@main struct TransactionChecks {
  static func main() async throws {
    precondition(
      CommandLine.arguments.contains("--test-dir")
        && !FileManager.default.fileExists(
          atPath: baseDir.appendingPathComponent("library.sqlite").path)
    )
    precondition(
      challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    precondition(callbackCode("GET /?code=bad&state=wrong HTTP/1.1", state: "expected") == nil)
    let (code, redirect) = try loopback(client: "test", verifier: "verify", state: "expected") {
      url in
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
      let redirect = query.first { $0.name == "redirect_uri" }!.value!
      precondition(query.first { $0.name == "code_challenge" }?.value == challenge("verify"))
      URLSession.shared.dataTask(with: URL(string: redirect + "?code=test%2Bok&state=expected")!)
        .resume()
    }
    precondition(code == "test+ok" && redirect.hasPrefix("http://127.0.0.1:"))
    let config = GoogleConfig(
      deploymentId: "ABC", installed: .init(client_id: "test", client_secret: "no-export"))
    let request = try config.request(["op": "sync", "cursor": 1])
    precondition(request.url?.absoluteString == "https://script.googleapis.com/v1/scripts/ABC:run")
    let content = String(decoding: request.httpBody!, as: UTF8.self)
    let json = try parse(content)
    precondition(
      json["function"] as? String == "whale"
        && (json["parameters"] as? [Row])?.first?["op"] as? String == "sync"
        && !content.contains("secret"))
    print("PKCE, loopback, state and scripts.run request checks passed")
    let store = Store()
    let empty = try await store.reload()
    precondition(empty.all.isEmpty && empty.count == 0 && !empty.service.ready)
    var b = Book("pending")
    b["isbn"] = "9787536692930"
    b["title"] = "三体"
    b["author"] = "刘慈欣"
    b["legacyNote"] = "保留"
    b.raw["volumes"] = 3
    b.aliases = "custom-alias "
    try await store.save([b])
    var s = try await store.reload()
    precondition(s.count == 1 && s.all[0].count == 0 && !s.all[0].token.isEmpty)
    let stale = s.all[0]
    b = stale
    b["status"] = "library"
    b.trades = [trade(6)]
    b.trades[0]["date"] = ""
    b.trades[0]["legacy"] = ["订单测试"]
    b.trades.append(trade(3))
    b.trades[1]["kind"] = "赠出"
    try await store.save([b])
    do {
      try await store.save([Book("wish"), stale])
      fatalError("stale write should fail")
    } catch {}
    s = try await store.reload()
    precondition(s.all.count == 1 && s.all[0].count == 3 && s.all[0].stock == "现存 1 套 · 3 册")
    let fresh = s.all[0]
    precondition(
      fresh.trades.first?["legacy"] as? [String] == ["订单测试"] && fresh["legacyNote"] == "保留")
    for text in ["三體", "三体", "lcx", "custom-alias", "9787536692930"] {
      precondition(SearchPlan(text).test(fresh))
    }
    var remote = fresh
    remote["state"] = "已读"
    let change: Row = [
      "id": fresh.id, "body": try stringify(remote.raw), "rev": 2, "token": "server",
    ]
    try await store.receive(change)
    s = try await store.reload()
    precondition(s.all[0]["state"] == "未读" && s.conflicts.count == 1)
    try await store.resolve(b.id, s.conflicts[b.id]!, local: true)
    s = try await store.reload()
    precondition(
      s.all[0]["state"] == "未读" && s.conflicts.isEmpty && s.all[0].rev == 2 && s.count == 1)
    var next = change
    next["rev"] = 3
    try await store.receive(next)
    s = try await store.reload()
    try await store.resolve(b.id, s.conflicts[b.id]!, local: false)
    s = try await store.reload()
    precondition(
      s.all[0]["state"] == "已读" && s.conflicts.isEmpty && s.all[0].rev == 3 && s.count == 0)
    try await store.receive(change)
    s = try await store.reload()
    precondition(s.all[0].rev == 3 && s.all[0].token == "server")
    precondition(isbn13("0-306-40615-2") == "9780306406157" && isbn13("9780306406156") == nil)
    precondition(coverFile("../private") == nil)
    var added = Book()
    added["title"] = "验收副本"
    added.raw["entered"] = nowMS()
    let inserted = try await store.saveDraft(added)
    precondition(inserted.all.count == 2 && inserted.all.first?.id == added.id)
    var edited = inserted.all[0]
    edited.trades[0]["count"] = 7
    edited["title"] = "修改标题"
    let updated = try await store.saveDraft(edited)
    let disk = try await store.reload()
    precondition(
      updated.all.map(\.id) == disk.all.map(\.id)
        && updated.all.first?.token == disk.all.first?.token)
    precondition(
      updated.all[0].count == 7 && disk.all[0].count == 7 && SearchPlan("修改标题").test(updated.all[0])
    )
    do {
      _ = try await store.saveDraft(edited)
      fatalError("duplicate editor commit")
    } catch {}
    let ack: Row = ["id": added.id, "rev": 5, "token": updated.all[0].token]
    try await store.applySync(acks: [ack], clashes: [], incoming: [], cursor: 8)
    let afterAck = try await store.saveDraft(Book("wish"))
    precondition(afterAck.all.first { $0.id == added.id }?.rev == 5 && afterAck.count == 1)
    do {
      _ = try await store.saveDraft(updated.all[0])
      fatalError("stale pre-ack draft")
    } catch {}
    print("Ack-only replay and incremental snapshot checks passed")
    let db = store.db
    try db.set("seedCovers", "1")
    for i in 0..<17 {
      var book = Book("library")
      book["id"] = "cover_\(i)"
      book["coverKey"] = book.id
      try db.save([book])
      try Data([255, 216, 255, 217]).write(to: coverFile(book.id)!)
    }
    do {
      try await store.seedCovers { batch in batch.count == 15 }
      fatalError("failed batch must stop seeding")
    } catch {}
    let uploaded = try db.query("SELECT key FROM meta WHERE key LIKE 'put.%'")
    let marker = try db.meta("seedCovers")
    precondition(uploaded.count == 15 && marker == "1")
    try await store.seedCovers { batch in batch.count == 2 }
    try await store.seedCovers { _ in fatalError("seeding should not repeat") }
    let done = try db.meta("seedCovers")
    precondition(done == "0")
    print("Cover upload checkpoint and resume checks passed")
    print("Mac SQLite transaction, idempotency, search, transfer and conflict checks passed")
  }
}
