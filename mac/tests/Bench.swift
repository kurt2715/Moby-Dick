import Foundation
@main struct Bench {
 static func main()throws{
    precondition(CommandLine.arguments.contains("--test-dir"))
    let store=Storage()
    try store.open()
    try run(store)
 }
 static func run(_ db:Storage)throws{
    let count=try db.query("SELECT count(*) FROM books")[0][0]
    guard count=="0" else{throw Failure("必须提供独立空测试目录")}
    let common=trade()
    try db.transaction{
       for n in 0..<10000 {
          var b=Book("pending")
          b["title"]="测试图书第\(n)册"
          b["author"]="作者\(n%800)"
          b["status"]="library"
          b.trades=[common]
          b.trades[0]["platform"]="京东"
          b.trades[0]["date"]="\(Calendar.current.component(.year,from:Date())-1)-01-02"
          b["isbn"]=n==100 ? "9787536692930":""
          try db.query("INSERT INTO books(id,body,search,entered) VALUES(?,?,?,?)",[b.id,try stringify(b.raw),b.searchText+" 样例 cs",String(n)])
       }
    }
    let start=Date();let items=try db.rows()
    print("load",Date().timeIntervalSince(start)*1000)
    var record=items[500]
    var writes=[Double]()
    for _ in 0..<40{
        let start=Date()
        try db.save([record])
        writes.append(Date().timeIntervalSince(start)*1000)
        record.token=try db.query("SELECT token FROM books WHERE id=?",[record.id])[0][0]
    }
    print("write",writes.sorted()[37])
    let exact=SearchPlan("9787536692930")
    precondition(items.filter(exact.test).count==1)
    for q in ["测试图书第9999册","去年京东买的未读书","不存在","樣例","9787536692930","cs"]{
        var times=[Double]()
        for _ in 0..<24{
            let start=Date()
            let plan=SearchPlan(q)
            let results=items.filter{$0["status"]=="library" && plan.test($0)}
            let sum=results.reduce(0){$0+$1.count}
            precondition(q=="不存在" ? sum==0:sum>0)
            times.append(Date().timeIntervalSince(start)*1000)
        }
        print(q,times.sorted()[22])
    }
 }
}
