import Foundation

@main struct TransactionChecks {
 static func main() async throws {
    precondition(CommandLine.arguments.contains("--test-dir") && !FileManager.default.fileExists(atPath:baseDir.appendingPathComponent("library.sqlite").path))
    let store=Store()
    let empty=try await store.reload()
    precondition(empty.all.isEmpty && empty.count==0 && !empty.service.ready)
    var b=Book("pending")
    b["isbn"]="9787536692930"
    b["title"]="三体"
    b["author"]="刘慈欣"
    b["legacyNote"]="保留"
    b.raw["volumes"]=3
    b.aliases="custom-alias "
    try await store.save([b])
    var s=try await store.reload()
    precondition(s.count==1 && s.all[0].count==0 && !s.all[0].token.isEmpty)
    let stale=s.all[0]
    b=stale
    b["status"]="library"
    b.trades=[trade(6)]
    b.trades[0]["date"]=""
    b.trades[0]["legacy"]=["订单测试"]
    b.trades.append(trade(3));b.trades[1]["kind"]="赠出"
    try await store.save([b])
    do{
       try await store.save([Book("wish"),stale])
       fatalError("stale write should fail")
    }catch{}
    s=try await store.reload()
    precondition(s.all.count==1 && s.all[0].count==3 && s.all[0].stock=="现存 1 套 · 3 册")
    let fresh=s.all[0]
    precondition(fresh.trades.first?["legacy"] as? [String]==["订单测试"] && fresh["legacyNote"]=="保留")
    for text in ["三體","三体","lcx","custom-alias","9787536692930"]{precondition(SearchPlan(text).test(fresh))}
    var remote=fresh;remote["state"]="已读"
    let change:Row=["id":fresh.id,"body":try stringify(remote.raw),"rev":2,"token":"server"]
    try await store.receive(change)
    s=try await store.reload()
    precondition(s.all[0]["state"]=="未读" && s.conflicts.count==1)
    try await store.resolve(b.id,s.conflicts[b.id]!,local:true)
    s=try await store.reload()
    precondition(s.all[0]["state"]=="未读" && s.conflicts.isEmpty && s.all[0].rev==2 && s.count==1)
    var next=change;next["rev"]=3
    try await store.receive(next)
    s=try await store.reload()
    try await store.resolve(b.id,s.conflicts[b.id]!,local:false)
    s=try await store.reload()
    precondition(s.all[0]["state"]=="已读" && s.conflicts.isEmpty && s.all[0].rev==3 && s.count==0)
    try await store.receive(change)
    s=try await store.reload()
    precondition(s.all[0].rev==3 && s.all[0].token=="server")
    precondition(isbn13("0-306-40615-2")=="9780306406157" && isbn13("9780306406156")==nil)
    precondition(coverFile("../private")==nil)
    print("Mac SQLite transaction, idempotency, search, transfer and conflict checks passed")
 }
}
