import AppKit
import CryptoKit
import Security

struct GoogleConfig: Decodable, Sendable {
  struct Client: Decodable, Sendable { let client_id: String, client_secret: String }
  let deploymentId: String, installed: Client
  static func read() throws -> Self {
    guard let data = try? Data(contentsOf: baseDir.appendingPathComponent("google.json")),
      let config = try? JSONDecoder().decode(Self.self, from: data),
      config.deploymentId.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil,
      config.installed.client_id.hasSuffix(".apps.googleusercontent.com"),
      !config.installed.client_secret.isEmpty
    else { throw Failure("请在数据目录中配置 google.json（桌面 OAuth 客户端和部署 ID）") }
    return config
  }
  var key: Row {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "local.mobydick.app.oauth",
      kSecAttrAccount as String: installed.client_id + "." + deploymentId,
    ]
  }
  func saved() throws -> String? {
    var query = key
    query[kSecReturnData as String] = true
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = result as? Data else {
      throw Failure("无法访问钥匙串，请重新登录")
    }
    return String(data: data, encoding: .utf8)
  }
  func save(_ refresh: String?) throws {
    var status: OSStatus
    if let refresh {
      let fields = [kSecValueData as String: Data(refresh.utf8)]
      status = SecItemUpdate(key as CFDictionary, fields as CFDictionary)
      if status == errSecItemNotFound {
        status = SecItemAdd(key.merging(fields) { _, v in v } as CFDictionary, nil)
      }
    } else {
      status = SecItemDelete(key as CFDictionary)
      if status == errSecItemNotFound { return }
    }
    guard status == errSecSuccess else { throw Failure("钥匙串更新失败") }
  }
  func request(_ params: Row) throws -> URLRequest {
    let url = URL(string: "https://script.googleapis.com/v1/scripts/\(deploymentId):run")!
    var request = URLRequest(url: url, timeoutInterval: 90)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: [
      "function": "whale", "parameters": [params],
    ])
    return request
  }
}

func base64URL(_ bytes: Data) -> String {
  bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(
    of: "/", with: "_"
  ).replacingOccurrences(of: "=", with: "")
}
func randomURLToken() -> String {
  var rng = SystemRandomNumberGenerator()
  return base64URL(Data((0..<32).map { _ in UInt8.random(in: 0...255, using: &rng) }))
}
func challenge(_ verifier: String) -> String {
  base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
}
func callbackCode(_ line: String, state: String) -> String? {
  let pieces = line.split(separator: " ")
  guard pieces.count == 3, pieces[0] == "GET", pieces[1].hasPrefix("/?"),
    let items = URLComponents(string: String(pieces[1]))?.queryItems,
    items.first(where: { $0.name == "state" })?.value == state
  else { return nil }
  return items.first(where: { $0.name == "code" })?.value ?? ""
}

// Run blocking loopback I/O on a dedicated queue. Accept only the state tied to this browser session.
func loopback(
  client: String, verifier: String, state: String, open: @escaping @Sendable (URL) -> Void
) throws -> (String, String) {
  let fd = socket(AF_INET, SOCK_STREAM, 0)
  let failure = Failure("无法启动本地登录回调")
  guard fd >= 0 else { throw failure }
  defer { close(fd) }
  var address = sockaddr_in()
  address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
  address.sin_family = sa_family_t(AF_INET)
  address.sin_addr.s_addr = inet_addr("127.0.0.1")
  var length = socklen_t(address.sin_len)
  let bound = withUnsafeMutablePointer(to: &address) { ptr in
    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { p in
      bind(fd, p, length) == 0 && getsockname(fd, p, &length) == 0 && listen(fd, 8) == 0
    }
  }
  guard bound else { throw failure }
  let redirect = "http://127.0.0.1:\(UInt16(bigEndian:address.sin_port))/"
  var auth = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
  let args = [
    "response_type": "code", "client_id": client, "redirect_uri": redirect, "state": state,
    "scope":
      "https://www.googleapis.com/auth/spreadsheets https://www.googleapis.com/auth/script.external_request",
    "code_challenge_method": "S256", "code_challenge": challenge(verifier),
    "access_type": "offline", "prompt": "consent",
  ]
  auth.queryItems = args.map { URLQueryItem(name: $0.key, value: $0.value) }
  guard let url = auth.url else { throw failure }
  open(url)
  let end = ProcessInfo.processInfo.systemUptime + 180
  while ProcessInfo.processInfo.systemUptime < end {
    var event = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    guard poll(&event, 1, 1000) > 0 else { continue }
    let socketFD = accept(fd, nil, nil)
    guard socketFD >= 0 else { continue }
    defer { close(socketFD) }
    var yes: Int32 = 1
    setsockopt(socketFD, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout.size(ofValue: yes)))
    var bytes = [UInt8](repeating: 0, count: 8192)
    var received = 0
    while received < bytes.count {
      var readEvent = pollfd(fd: socketFD, events: Int16(POLLIN), revents: 0)
      guard poll(&readEvent, 1, 1500) > 0 else { break }
      let n = bytes.withUnsafeMutableBytes {
        recv(socketFD, $0.baseAddress!.advanced(by: received), $0.count - received, 0)
      }
      if n <= 0 { break }
      received += n
      if bytes[..<received].contains(10) { break }
    }
    guard
      let line = String(decoding: bytes.prefix(received), as: UTF8.self).components(
        separatedBy: "\r\n"
      ).first,
      let code = callbackCode(line, state: state)
    else { continue }
    let message =
      "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n请返回白鲸查看登录结果。"
    _ = message.withCString { send(socketFD, $0, message.utf8.count, 0) }
    guard !code.isEmpty else { throw Failure("登录已取消") }
    return (code, redirect)
  }
  throw Failure("登录超时，请重试")
}

actor GoogleSession {
  static let shared = GoogleSession()
  private var config: GoogleConfig?
  private var access = ""
  private var deadline = Date.distantPast
  private var pending: Task<String, Error>?
  private var epoch = 0
  func restore() -> Bool {
    guard !CommandLine.arguments.contains("--test-dir"), let item = try? GoogleConfig.read(),
      (try? item.saved()) != nil
    else { return false }
    config = item
    return true
  }
  func signOut() throws {
    try config?.save(nil)
    epoch += 1
    pending?.cancel()
    pending = nil
    config = nil
    access = ""
    deadline = .distantPast
  }
  func signIn() async throws {
    guard !CommandLine.arguments.contains("--test-dir") else { throw Failure("隔离测试不使用个人登录") }
    let item = try GoogleConfig.read()
    let state = randomURLToken()
    let verifier = randomURLToken()
    let (code, redirect): (String, String) = try await withCheckedThrowingContinuation {
      continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        continuation.resume(
          with: Result {
            try loopback(client: item.installed.client_id, verifier: verifier, state: state) {
              url in
              DispatchQueue.main.async { NSWorkspace.shared.open(url) }
            }
          })
      }
    }
    _ = try await exchange(
      item,
      [
        "grant_type": "authorization_code", "code": code, "code_verifier": verifier,
        "redirect_uri": redirect,
      ])
    config = item
  }
  private func exchange(_ item: GoogleConfig, _ flow: [String: String]) async throws -> String {
    let current = epoch
    var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    var params = flow
    params["client_id"] = item.installed.client_id
    params["client_secret"] = item.installed.client_secret
    var parts = URLComponents()
    parts.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
    request.httpBody = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(
      using: .utf8)
    let (data, _) = try await URLSession.shared.data(for: request)
    guard current == epoch else { throw CancellationError() }
    let reply = try JSONSerialization.jsonObject(with: data) as? Row
    guard let token = reply?["access_token"] as? String else {
      throw Failure("Google 授权失效，请退出并重新登录")
    }
    if let refresh = reply?["refresh_token"] as? String {
      try item.save(refresh)
    } else if flow["grant_type"] == "authorization_code" {
      throw Failure("未取得离线授权，请重新登录")
    }
    access = token
    deadline = Date().addingTimeInterval(Double(reply?["expires_in"] as? Int ?? 3600) - 90)
    return token
  }
  private func token(_ item: GoogleConfig) async throws -> String {
    if deadline > Date() { return access }
    if let pending { return try await pending.value }
    guard let refresh = try item.saved() else { throw Failure("请登录 Google") }
    let task = Task {
      try await exchange(item, ["grant_type": "refresh_token", "refresh_token": refresh])
    }
    pending = task
    defer { pending = nil }
    return try await task.value
  }
  func run(_ params: Row) async throws -> Row {
    guard let item = config else { throw Failure("请在设置中登录 Google") }
    let current = epoch
    for attempt in 0...1 {
      let auth = try await token(item)
      guard current == epoch else { throw CancellationError() }
      var request = try item.request(params)
      request.setValue("Bearer " + auth, forHTTPHeaderField: "Authorization")
      let (data, response) = try await URLSession.shared.data(for: request)
      guard current == epoch else { throw CancellationError() }
      let status = (response as? HTTPURLResponse)?.statusCode
      if status == 401 && attempt == 0 {
        if access == auth { deadline = .distantPast }
        continue
      }
      if status == 401{throw Failure("Google 授权失效，请在设置中重新登录")}
      if status == 429{throw Failure("Google 服务请求过于频繁，请稍后再试")}
      if let status,status>=500{throw Failure("Google 服务繁忙（"+String(status)+"）")}
      if status == 403 { throw Failure("Google 拒绝访问，请核对登录账号、部署和权限") }
      guard status == 200, let reply = try JSONSerialization.jsonObject(with: data) as? Row,
        let result = (reply["response"] as? Row)?["result"] as? Row
      else { throw Failure("Apps Script 执行失败，请检查部署与授权") }
      if let err = result["error"] as? String { throw Failure(err) }
      return result
    }
    throw Failure("请重新登录 Google")
  }
}
