import Foundation

func doubanSubject(_ text:String)->URL?{
    guard let url=URL(string:text.trimmingCharacters(in:.whitespacesAndNewlines)),
          ["https","http"].contains(url.scheme),url.host=="book.douban.com",url.user==nil,url.port==nil,
          url.path.range(of:"^/subject/[0-9]{1,15}/?$",options:.regularExpression) != nil else{return nil}
    return URL(string:"https://book.douban.com"+url.path+((url.path.hasSuffix("/")) ? "" : "/"))
}
enum LookupSource {
  case isbn, subject
  func params(_ book: Book) throws -> Row {
    switch self {
    case .isbn:
      guard let code = isbn13(book["isbn"]) else { throw Failure("请填写有效的 ISBN") }
      return ["isbn": code, "subject": ""]
    case .subject:
      let text = book["douban"].trimmingCharacters(in: .whitespacesAndNewlines)
      guard let url = URL(string: text), url.scheme == "https", url.host == "book.douban.com",
        url.path.range(of: "^/subject/[0-9]{1,15}/?$", options: .regularExpression) != nil
      else {
        throw Failure("请填写有效的豆瓣图书链接，例如 https://book.douban.com/subject/2567698/")
      }
      return ["isbn": "", "subject": "https://book.douban.com" + url.path]
    }
  }
}
func searchFailure(_ error:Error)->String{
    guard let urlError=error as? URLError else{return error.localizedDescription}
    switch urlError.code{
    case .networkConnectionLost:return "连接 Google 服务时中断，重试后仍未完成"
    case .notConnectedToInternet:return "当前离线"
    case .timedOut:return "Google 服务响应超时"
    default:return "无法连接 Google 服务（"+String(urlError.errorCode)+"）"
    }
}

struct Service: @unchecked Sendable {
  func searchAI(_ params:Row) async throws -> Row {
    do{return try await request("ai",params)}
    catch let e as URLError where e.code == .networkConnectionLost || e.code == .cannotConnectToHost{
        try await Task.sleep(for:.milliseconds(350))
        try Task.checkCancellation()
        return try await request("ai",params)
    }
  }
  #if TRANSACTION_TEST
    var testTransport: (@Sendable (String, Row) async throws -> Row)? = nil
  #endif
  var ready = false
  func request(_ op: String, _ params: Row) async throws -> Row {
    #if TRANSACTION_TEST
      if let testTransport { return try await testTransport(op, params) }
    #endif
    guard ready else { throw Failure("请在设置中登录 Google") }
    return try await GoogleSession.shared.run(params.merging(["op": op]) { _, v in v })
  }
  func match(_ book: Book, source: LookupSource? = nil, coverOnly: Bool = false) async throws
    -> Book
  {
    var b = book
    let mode = source ?? (b["douban"].isEmpty ? .isbn : .subject)
    let row = try await request("lookup", try mode.params(book))
    if let expected = isbn13(book["isbn"]), let returned = row["isbn"] as? String,
      !returned.isEmpty,
      isbn13(returned) != expected
    {
      throw Failure("豆瓣条目与 ISBN 不匹配，未更改任何资料")
    }
    if !coverOnly {
      for key in [
        "title", "author", "country", "translator", "publisher", "published", "isbn", "douban",
      ] {
        if let value = row[key] as? String, !value.isEmpty, source != nil || b[key].isEmpty {
          b[key] = value
        }
      }
    }
    if source != nil || b["coverKey"].isEmpty {
      var attached = false
      if let base = row["base64"] as? String, let bytes = Data(base64Encoded: base) {
        do {
          try b.attach(bytes, "豆瓣")
          attached = true
        } catch {}
      }
      let urlString = row["url"] as? String ?? ""
      if !attached, let url = secureURL(urlString), url.host?.hasSuffix(".doubanio.com") == true {
        do {
          try b.attach(await download(url), "豆瓣")
          attached = true
        } catch { if coverOnly { throw error } }
      }
      if attached {
        b["url"] = urlString
      } else if coverOnly {
        throw Failure("未取得可用封面，原封面已保留")
      } else if b["coverKey"].isEmpty && b["url"].isEmpty {
        b["url"] = urlString
      }
    }
    return b
  }
}
extension Book {
  var aiInfo: Row {
    let fields: Set<String> = [
      "id", "title", "author", "translator", "publisher", "published", "isbn", "country",
      "category", "tags", "description", "state",
    ]
    return raw.filter { fields.contains($0.key) }.mapValues{String(String(describing:$0).prefix(500))}
  }
  mutating func attach(_ data: Data, _ source: String) throws {
    var blob = data
    for size in [840, 640, 480, 320] {
      blob = try jpeg(data, size: size)
      if blob.count <= 180000 { break }
    }
    guard blob.count <= 180000 else { throw Failure("封面过大，请更换图片") }
    let key = UUID().uuidString
    try blob.write(to: coverFile(key)!, options: .atomic)
    self["coverKey"] = key
    self["source"] = source
  }
}
struct Snapshot: Sendable {
  var all: [Book]
  var service: Service
  var count: Int
  var conflicts: [String: String]
}
actor Store {
  let db = Storage()
  var signedIn = false
  private var latest: [Book]?
  func setLogin(_ ready: Bool) { signedIn = ready }
  func reload() throws -> Snapshot {
    try snapshot(using: db.rows(reusing: latest ?? []))
  }
  private func snapshot(using books: [Book]) throws -> Snapshot {
    latest = books
    let conflicts = try db.query("SELECT id,conflict FROM books WHERE conflict IS NOT NULL")
    return try Snapshot(
      all: books, service: Service(ready: signedIn),
      count: Int(db.query("SELECT count(*) FROM books WHERE dirty=1")[0][0]) ?? 0,
      conflicts: Dictionary(uniqueKeysWithValues: conflicts.map { ($0[0], $0[1]) }))
  }
  func save(_ books: [Book]) throws {
    latest = nil
    try db.save(books)
  }
  // Serialize the commit and snapshot on the same actor. Remote writes invalidate this fast path.
  func saveDraft(_ draft: Book) throws -> Snapshot {
    let saved = try db.save([draft])[0]
    guard var rows = latest else { return try reload() }
    latest = nil
    if let old = rows.firstIndex(where: { $0.id == saved.id }) { rows.remove(at: old) }
    var lo = 0
    var hi = rows.count
    while lo < hi {
      let mid = (lo + hi) / 2
      let item = rows[mid]
      if item.entered > saved.entered || (item.entered == saved.entered && item.id < saved.id) {
        lo = mid + 1
      } else {
        hi = mid
      }
    }
    rows.insert(saved, at: lo)
    return try snapshot(using: rows)
  }
  func resolve(_ id: String, _ conflict: String, local: Bool) throws {
    latest = nil
    guard let rev = try parse(conflict)["rev"] as? Int else { throw Failure("无法取得冲突版本") }
    try db.transaction {
      guard try db.query("SELECT conflict FROM books WHERE id=?", [id]).first?.first == conflict
      else { throw Failure("冲突已更新") }
      if local {
        try db.query(
          "UPDATE books SET conflict=NULL,rev=?,dirty=1,token=? WHERE id=?",
          [String(rev), UUID().uuidString, id])
      } else {
        try db.query("UPDATE books SET conflict=NULL,dirty=0,rev=0 WHERE id=?", [id])
        try receive(parse(conflict))
      }
    }
  }
  func receive(_ row: Row) throws {
    latest = nil
    guard let id = row["id"] as? String, let rev = row["rev"] as? Int,
      let body = row["body"] as? String
    else { throw Failure("服务端响应不完整") }
    let old = try db.query("SELECT rev,dirty,search FROM books WHERE id=?", [id]).first
    if let old, Int(old[0])! >= rev { return }
    if old?[1] == "1" {
      try db.query("UPDATE books SET conflict=? WHERE id=?", [try stringify(row), id])
      return
    }
    var b = Book(try parse(body))
    guard b.id == id else { throw Failure("记录编号不符") }
    b.aliases = old?[2] ?? ""
    b.index()
    try db.query(
      "INSERT OR REPLACE INTO books(id,body,search,entered,rev,token) VALUES(?,?,?,?,?,?)",
      [id, body, b.aliases, String(b.entered), String(rev), row["token"] as? String ?? ""])
  }
  // Snapshot the immutable cover keys, then advance only after a complete batch is acknowledged.
  func seedCovers(_ upload: ([[String: String]]) async throws -> Bool) async throws {
    guard try db.meta("seedCovers") == "1" else { return }
    let keys = try db.query(
      """
      SELECT id FROM books
      WHERE json_extract(body,'$.coverKey')=id
      AND NOT EXISTS (SELECT 1 FROM meta WHERE key='put.'||books.id AND value='1')
      ORDER BY id
      """
    ).map { $0[0] }
    var items = [[String: String]]()
    func sendBatch() async throws {
      guard !items.isEmpty else { return }
      guard try await upload(items) else { throw Failure("封面批量上传未成功") }
      try db.transaction { for item in items { try db.set("put." + item["key"]!, "1") } }
      items.removeAll()
    }
    for key in keys {
      guard let file = coverFile(key), FileManager.default.fileExists(atPath: file.path) else {
        continue
      }
      let data = try Data(contentsOf: file)
      guard data.count <= 180 * 1024 else { throw Failure("迁移封面超过 180 KiB") }
      items.append(["key": key, "base64": data.base64EncodedString()])
      if items.count == 15 { try await sendBatch() }
    }
    try await sendBatch()
    try db.set("seedCovers", "0")
  }
  func sync(_ api: Service, progress: @escaping @Sendable (String) async -> Void) async throws
    -> Bool
  {
    var submitted = 0
    try await seedCovers { items in
      await progress("正在上传封面 · 本轮第 \(submitted+1)–\(submitted+items.count) 张")
      let reply = try await api.request("coverBatch", ["items": items])
      submitted += items.count
      return reply["ok"] as? Bool == true
    }
    var changed = false
    for _ in 0..<100 {
      let records = try db.query(
        "SELECT id,body,rev,token FROM books WHERE dirty=1 AND conflict IS NULL LIMIT 60")
      if !records.isEmpty {
        let remaining = try db.query(
          "SELECT COUNT(*) FROM books WHERE dirty=1 AND conflict IS NULL")[0][0]
        await progress("正在同步书目 · 剩余 " + remaining + " 条")
      } else if submitted > 0 {
        await progress("正在核对云端书目…")
      }
      var changes = [Row]()
      for row in records {
        let b = Book(try parse(row[1]))
        let key = b["coverKey"]
        if let file = coverFile(key), key != b.id, let data = try? Data(contentsOf: file),
          data.count <= 180000, try db.meta("put." + key) == ""
        {
          let reply = try await api.request(
            "coverPut", ["key": key, "base64": data.base64EncodedString()])
          guard reply["ok"] as? Bool == true else { throw Failure("上传封面未成功") }
          try db.set("put." + key, "1")
        }
        changes.append(["id": row[0], "body": row[1], "rev": Int(row[2])!, "token": row[3]])
      }
      let result = try await api.request(
        "sync", ["cursor": Int(db.meta("cursor")) ?? 0, "changes": changes])
      guard let cursor = result["cursor"] as? Int, let acks = result["acks"] as? [Row],
        let clashes = result["conflicts"] as? [Row], let incoming = result["changes"] as? [Row]
      else { throw Failure("同步响应不完整") }
      changed = changed || !acks.isEmpty || !clashes.isEmpty || !incoming.isEmpty
      try applySync(acks: acks, clashes: clashes, incoming: incoming, cursor: cursor)
      if result["more"] as? Bool != true && records.count < 60 { break }
    }
    return changed
  }
  func applySync(acks: [Row], clashes: [Row], incoming: [Row], cursor: Int) throws {
    // A replay can advance rev through an acknowledgement even when the change feed is empty.
    if !acks.isEmpty { latest = nil }
    try db.transaction {
      for ack in acks {
        guard let id = ack["id"] as? String, let rev = ack["rev"] as? Int,
          let token = ack["token"] as? String
        else { throw Failure("同步回执无效") }
        try db.query(
          "UPDATE books SET rev=?, dirty=CASE WHEN token=? THEN 0 ELSE dirty END WHERE id=? AND rev<?",
          [String(rev), token, id, String(rev)])
      }
      for item in clashes + incoming { try receive(item) }
      try db.set("cursor", String(cursor))
    }
  }
}

func newerVersion(_ tag:String,than current:String)->Bool {
    let version=tag.hasPrefix("v") ? String(tag.dropFirst()):tag
    let parts=version.components(separatedBy:".")
    guard (2...3).contains(parts.count),parts.allSatisfy({Int($0).map{$0>=0} ?? false}) else{return false}
    func triple(_ text:String)->[Int]{
        let nums=text.prefix(while:{$0 != "-"}).split(separator:".").compactMap{Int($0)}
        return Array((nums+[0,0,0]).prefix(3))
    }
    let a=triple(version),b=triple(current)
    return a==b ? current.contains("-"):b.lexicographicallyPrecedes(a)
}
