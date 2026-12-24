import AppKit

actor FlakySearch {
  var calls = 0
  func request() throws -> Row {
    calls += 1
    if calls == 1 { throw URLError(.networkConnectionLost) }
    return ["answer": "ok"]
  }
}

actor MockDouban {
  var uploaded = ""
  let jpeg: String
  init(_ jpeg: String) { self.jpeg = jpeg }
  func receive(_ op: String, _ params: Row) throws -> Row {
    switch op {
    case "lookup":
      let isbn = params["isbn"] as! String
      let subject = params["subject"] as! String
      precondition(
        (isbn == "9780306406157" && subject == "")
          || (isbn == "" && subject == "https://book.douban.com/subject/123"))
      return [
        "isbn": "9780306406157", "title": "合成版", "author": "测试作者",
        "douban": "https://book.douban.com/subject/123", "base64": jpeg,
      ]
    case "coverPut":
      let data = Data(base64Encoded: params["base64"] as! String)!
      precondition(data.count <= 180000 && data.starts(with: [255, 216, 255]))
      uploaded = params["key"] as! String
      return ["ok": true]
    case "sync":
      let changes = params["changes"] as! [Row]
      let acks = try changes.enumerated().map { i, c in
        let book = Book(try parse(c["body"] as! String))
        if !book["coverKey"].isEmpty { precondition(book["coverKey"] == uploaded) }
        return ["rev": 100 + i, "token": c["token"]!, "id": c["id"]!] as Row
      }
      return ["acks": acks, "more": false, "cursor": 110, "changes": [Row](), "conflicts": [Row]()]
    default: fatalError(op)
    }
  }
}

@main struct TransactionChecks {
  static func main() async throws {
    precondition(newerVersion("v1.0.0",than:"0.6.9-rc1") && newerVersion("v1.0.0",than:"1.0.0-rc1"))
    precondition(!newerVersion("v1.0.0",than:"1.0.0") && !newerVersion("v1.2.0",than:"1.10.0"))
    let mockAI = FlakySearch()
    let svc = Service(testTransport: { _, _ in try await mockAI.request() }, ready: true)
    let reply = try await svc.searchAI(["task": "search"])
    let calls = await mockAI.calls
    precondition(calls == 2 && reply["answer"] as? String == "ok")
    precondition(doubanSubject("http://book.douban.com/subject/123?x")?.absoluteString == "https://book.douban.com/subject/123/")
    precondition(doubanSubject("https://book.douban.com.example.org/subject/123") == nil)
    var ref = Book()
    ref["title"] = "现代汉语词典"
    ref.index()
    precondition(SearchPlan("工具书").test(ref))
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
    for origin in ["library","wish","pending"] {
        var card=Book(origin)
        card["state"]="暂停"
        card.toggleTrash()
        precondition(card["status"]=="trash" && card["former"]==origin)
        card["previous"]="wish"
        card.toggleTrash()
        precondition(card["status"]==origin && card["state"]=="暂停" && card.raw["former"]==nil && card.raw["previous"]==nil)
        card["status"]="trash"
        card["previous"]=origin
        card.toggleTrash()
        precondition(card["status"]==origin && card.raw["previous"]==nil)
    }
    var inventory=Book()
    var gift=trade()
    gift["kind"]="赠出"
    inventory.trades.append(gift)
    do{try inventory.deleteTrade(at:0);fatalError("negative stock")}catch{}
    precondition(inventory.count==0 && inventory.trades.count==2)
    try inventory.deleteTrade(at:1)
    precondition(inventory.count==1 && inventory.trades.count==1)
    precondition(["买入","卖出"].allSatisfy{tradeAttribute($0)?.key=="platform"})
    precondition(["受赠","赠出"].allSatisfy{tradeAttribute($0)?.key=="party"})
    precondition(["遗失","丢弃"].allSatisfy{tradeAttribute($0)==nil})
    print("Trash, legacy state, transfer fields and inventory checks passed")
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
    let image = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: 24, pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 3,
      hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    memset(image.bitmapData!, 180, image.bytesPerRow * 32)
    let mock = MockDouban(
      image.representation(using: .jpeg, properties: [:])!.base64EncodedString())
    let api = Service(testTransport: { op, row in try await mock.receive(op, row) }, ready: true)
    var draft = Book()
    draft["title"] = "保留原名"
    draft["isbn"] = "0-306-40615-2"
    draft["douban"] = "https://book.douban.com/subject/123?from=book"
    let enriched = try await api.match(draft, source: .isbn)
    precondition(
      enriched.title == "合成版" && !enriched["coverKey"].isEmpty && enriched["source"] == "豆瓣")
    let only = try await api.match(draft, source: .subject, coverOnly: true)
    precondition(only.title == "保留原名" && only["author"].isEmpty && !only["coverKey"].isEmpty)
    let before = await mock.uploaded
    precondition(before.isEmpty)
    var other = draft
    other["isbn"] = "9787536692930"
    do {
      _ = try await api.match(other, source: .subject, coverOnly: true)
      fatalError("ISBN mismatch")
    } catch {}
    let offline = Service(
      testTransport: { _, _ in throw URLError(.notConnectedToInternet) }, ready: true)
    do {
      _ = try await offline.match(draft, source: .isbn)
      fatalError("network error expected")
    } catch is URLError {}
    _ = try await store.saveDraft(only)
    _ = try await store.sync(api, progress: { _ in })
    let uploadedKey = await mock.uploaded
    precondition(uploadedKey == only["coverKey"])
    print(
      "Book lookup, cover-only preview, offline error, confirmation and cover sync checks passed")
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
    let uploaded = try db.query("SELECT key FROM meta WHERE key LIKE 'put.cover_%'")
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
