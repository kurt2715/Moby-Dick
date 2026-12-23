import Foundation

struct Service:@unchecked Sendable{
 var endpoint="",secret=""
 var ready:Bool{secureURL(endpoint)?.host=="script.google.com" && !secret.isEmpty}
 func request(_ op:String,_ params:Row)async throws ->Row{
    guard ready,let url=secureURL(endpoint) else{throw Failure("请在设置中配置同步服务")}
    var r=URLRequest(url:url,timeoutInterval:45)
    r.httpMethod="POST";r.setValue("application/json",forHTTPHeaderField:"Content-Type")
    r.httpBody=try JSONSerialization.data(withJSONObject:params.merging(["op":op,"secret":secret]){_,v in v})
    let (data,response)=try await URLSession.shared.data(for:r)
    guard (response as? HTTPURLResponse)?.statusCode==200,let object=try? JSONSerialization.jsonObject(with:data) as? Row else{throw Failure("服务不可用，请稍后重试")}
    if let err=object["error"] as? String{throw Failure(err)}
    return object
 }
 func match(_ book:Book)async throws->Book{
    var b=book
    let row=try await request("lookup",["isbn":isbn13(b["isbn"]) ?? b["isbn"],"subject":b["douban"]])
    if let isbn=row["isbn"] as? String,!b["isbn"].isEmpty,isbn13(isbn) != isbn13(b["isbn"]){throw Failure("返回的 ISBN 不匹配")}
    for key in ["title","author","country","translator","publisher","published","isbn","douban","url"] where b[key].isEmpty{b[key]=row[key] as? String ?? ""}
    if b["coverKey"].isEmpty,let base=row["base64"] as? String,let bytes=Data(base64Encoded:base){
        try b.attach(bytes,"豆瓣")
    }
    return b
 }
}
extension Book {
 mutating func attach(_ data:Data,_ source:String)throws{
    var blob=data
    for size in [840,640,480,320]{
       blob=try jpeg(data,size:size)
       if blob.count<=180000{break}
    }
    guard blob.count<=180000 else{throw Failure("封面过大，请更换图片")}
    let key=UUID().uuidString
    try blob.write(to:coverFile(key)!,options:.atomic)
    self["coverKey"]=key;self["source"]=source
 }
}
struct Snapshot:Sendable{
 var all:[Book]
 var service:Service
 var count:Int
 var conflicts:[String:String]
}
actor Store{
 let db=Storage()
 func reload()throws->Snapshot{
    let conflicts=try db.query("SELECT id,conflict FROM books WHERE conflict IS NOT NULL")
    return try Snapshot(all:db.rows(),service:Service(endpoint:db.meta("endpoint"),secret:db.meta("secret")),count:Int(db.query("SELECT count(*) FROM books WHERE dirty=1")[0][0]) ?? 0,conflicts:Dictionary(uniqueKeysWithValues:conflicts.map{($0[0],$0[1])}))
 }
 func save(_ books:[Book])throws{try db.save(books)}
 func configure(_ service:Service)throws{
    try db.transaction{try db.set("endpoint",service.endpoint);try db.set("secret",service.secret)}
 }
 func resolve(_ id:String,_ conflict:String,local:Bool)throws{
    guard let rev=try parse(conflict)["rev"] as? Int else{throw Failure("无法取得冲突版本")}
    try db.transaction{
      guard try db.query("SELECT conflict FROM books WHERE id=?",[id]).first?.first==conflict else{throw Failure("冲突已更新")}
      if local{try db.query("UPDATE books SET conflict=NULL,rev=?,dirty=1,token=? WHERE id=?",[String(rev),UUID().uuidString,id])}
      else{try db.query("UPDATE books SET conflict=NULL,dirty=0,rev=0 WHERE id=?",[id]);try receive(parse(conflict))}
    }
 }
 func receive(_ row:Row)throws{
    guard let id=row["id"] as? String,let rev=row["rev"] as? Int,let body=row["body"] as? String else{throw Failure("服务端响应不完整")}
    let old=try db.query("SELECT rev,dirty,search FROM books WHERE id=?",[id]).first
    if let old,Int(old[0])!>=rev{return}
    if old?[1]=="1"{try db.query("UPDATE books SET conflict=? WHERE id=?",[try stringify(row),id]);return}
    var b=Book(try parse(body));guard b.id==id else{throw Failure("记录编号不符")}
    b.aliases=old?[2] ?? "";b.index()
    try db.query("INSERT OR REPLACE INTO books(id,body,search,entered,rev,token) VALUES(?,?,?,?,?,?)",[id,body,b.aliases,String(b.entered),String(rev),row["token"] as? String ?? ""])
 }
 func sync(_ api:Service)async throws{
    for _ in 0..<100{
        let records=try db.query("SELECT id,body,rev,token FROM books WHERE dirty=1 AND conflict IS NULL LIMIT 8")
        var changes=[Row]()
        for row in records{
            let b=Book(try parse(row[1]))
            let key=b["coverKey"]
            if let file=coverFile(key),key != b.id,let data=try? Data(contentsOf:file),data.count<=180000,try db.meta("put."+key)==""{
                let reply=try await api.request("coverPut",["key":key,"base64":data.base64EncodedString()])
                guard reply["ok"] as? Bool==true else{throw Failure("上传封面未成功")}
                try db.set("put."+key,"1")
            }
            changes.append(["id":row[0],"body":row[1],"rev":Int(row[2])!,"token":row[3]])
        }
        let result=try await api.request("sync",["cursor":Int(db.meta("cursor")) ?? 0,"changes":changes])
        guard let cursor=result["cursor"] as? Int,let acks=result["acks"] as? [Row],let clashes=result["conflicts"] as? [Row],let incoming=result["changes"] as? [Row] else{throw Failure("同步响应不完整")}
        try db.transaction{
            for ack in acks {
                guard let id=ack["id"] as? String,let rev=ack["rev"] as? Int,let token=ack["token"] as? String else{throw Failure("同步回执无效")}
                try db.query("UPDATE books SET rev=?, dirty=CASE WHEN token=? THEN 0 ELSE dirty END WHERE id=? AND rev<?",[String(rev),token,id,String(rev)])
            }
            for item in clashes+incoming{try receive(item)}
            try db.set("cursor",String(cursor))
        }
        if result["more"] as? Bool != true && records.count<8 {break}
    }
 }
}
