import Foundation
import SQLite3
import CryptoKit

typealias Row=[String:Any]
let baseDir=CommandLine.arguments.firstIndex(of:"--test-dir").map{URL(fileURLWithPath:CommandLine.arguments[$0+1])} ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("MobyDick")
func coverFile(_ key:String)->URL? {
    guard key.range(of:"^[A-Za-z0-9_-]+$",options:.regularExpression) != nil else{return nil}
    return baseDir.appendingPathComponent("Covers/\(key).jpg")
}
func stringify(_ object:Any)throws->String{String(decoding:try JSONSerialization.data(withJSONObject:object,options:.sortedKeys),as:UTF8.self)}
func parse(_ text:String)throws->Row{
    guard let d=try JSONSerialization.jsonObject(with:Data(text.utf8)) as? Row else{throw Failure("数据格式无效")}
    return d
}
func nowMS()->Int{Int(Date().timeIntervalSince1970*1000)}
func today()->String{let f=DateFormatter();f.dateFormat="yyyy-MM-dd";return f.string(from:Date())}
func trade(_ count:Int=1)->Row {["date":today(),"kind":"买入","platform":"","party":"","count":count,"id":UUID().uuidString]}
func compactISBN(_ s:String)->String{s.filter{!$0.isWhitespace && $0 != "-"}.uppercased()}
func isbn13(_ value:String)->String?{
    if value.isEmpty{return nil}
    let x=compactISBN(value)
    var a=x.map{$0.wholeNumberValue ?? ($0=="X" ? 10 : 99)}
    guard a.prefix(9).allSatisfy({$0<=9}) else{return nil}
    if a.count==10 && a[9]<=10 && a.enumerated().reduce(0,{$0+(10-$1.offset)*$1.element})%11==0 {a=[9,7,8]+a.prefix(9)}
    else if a.count != 13 || !a.allSatisfy({$0<=9}) || !(x.hasPrefix("978") || x.hasPrefix("979")){return nil}
    let checksum=(10-a.prefix(12).enumerated().reduce(0,{$0+($1.offset%2==0 ? 1:3)*$1.element})%10)%10
    if a.count==13 && a[12] != checksum{return nil}
    return a.prefix(12).map(String.init).joined()+String(checksum)
}
func tradeAttribute(_ kind:String)->(key:String,label:String)?{
    switch kind{
    case "买入","卖出": return ("platform","平台")
    case "受赠","赠出": return ("party","对方")
    default:return nil
    }
}
struct Book:Identifiable,@unchecked Sendable {
    fileprivate var bodyDigest:SHA256.Digest?
    var raw:Row
    var aliases=""
    var token=""
    var rev=0
    private(set) var id:String
    private(set) var count:Int
    private static func quantity(_ trades:[Row])->Int{
        trades.reduce(0){n,r in n+((r["count"] as? Int ?? 0) * (["买入","受赠"].contains(r["kind"] as? String ?? "") ? 1 : -1))}
    }
    init(_ raw:Row){
        self.raw=raw
        id=raw["id"] as? String ?? ""
        count=Self.quantity(raw["trades"] as? [Row] ?? [])
    }
    init(_ status:String="library"){self.init(["id":UUID().uuidString,"status":status,"state":"未读","volumes":1,"entered":0,"trades":status=="library" ? [trade()] : []])}
    subscript(_ k:String)->String{get{raw[k] as? String ?? ""}set{raw[k]=newValue;if k=="id"{id=newValue}}}
    var title:String{self["title"].isEmpty ? (self["isbn"].isEmpty ? "待补全" : self["isbn"]) : self["title"]}
    var volumes:Int{max(1,raw["volumes"] as? Int ?? 1)}
    var trades:[Row]{get{raw["trades"] as? [Row] ?? []}set{raw["trades"]=newValue;count=Self.quantity(newValue)}}
    var previousSection:String{
        [self["former"],self["previous"]].first{["library","wish","pending"].contains($0)} ?? "library"
    }
    mutating func toggleTrash(){
        if self["status"]=="trash"{
            self["status"]=previousSection
            raw.removeValue(forKey:"former")
            raw.removeValue(forKey:"previous")
        }else{
            self["former"]=self["status"]
            raw.removeValue(forKey:"previous")
            self["status"]="trash"
        }
    }
    mutating func deleteTrade(at i:Int)throws{
        var remaining=trades
        guard remaining.indices.contains(i) else{throw Failure("记录已变更，请重新选择")}
        remaining.remove(at:i)
        guard Self.quantity(remaining)>=0 else{throw Failure("删除后现存数量会小于零，请先核对出库记录。")}
        trades=remaining
    }
    var entered:Int{raw["entered"] as? Int ?? 0}
    var stock:String{
        let n=count
        let kind=volumes>1 && trades.allSatisfy{($0["count"] as? Int ?? 0)%volumes==0}
        return (kind ? "现存 \(n/volumes) 套 · \(n) 册" : "现存 \(n) 本")+(n==0 && !trades.isEmpty ? " · 曾有":"")
    }
    var sources:[String]{[self["coverKey"].isEmpty ? "" : "cover:"+self["coverKey"],self["url"]]}
    var searchText:String{(["title","author","publisher","translator","country","isbn","category","tags","description"].map{self[$0]}+trades.map{($0["platform"] as? String ?? "")+" "+($0["party"] as? String ?? "")}).joined(separator:" ").lowercased()}
    mutating func index(){
        let names=self["title"]+" "+self["author"]
        let simple=names.applyingTransform(StringTransform("Traditional-Simplified"),reverse:false) ?? names
        let py=(simple.applyingTransform(.mandarinToLatin,reverse:false) ?? simple).folding(options:.diacriticInsensitive,locale:nil).lowercased().split(separator:" ")
        let extra=[searchText,simple,py.joined(),String(py.compactMap(\.first))].joined(separator:" ").lowercased(); if !aliases.contains(extra){aliases+=" "+extra}
    }
}
final class Storage:@unchecked Sendable{
    private var db:OpaquePointer?
    private let path:URL
    init(_ path:URL=baseDir){self.path=path}
    deinit{sqlite3_close(db)}
    func open()throws{
        if db != nil{return}
        try FileManager.default.createDirectory(at:path.appendingPathComponent("Covers"),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        guard let resource=Bundle.main.url(forResource:"library",withExtension:"sql") else{throw Failure("缺少初始化脚本")}
        let sql=try String(contentsOf:resource,encoding:.utf8)+"\nCREATE INDEX IF NOT EXISTS books_conflicts ON books(id) WHERE conflict IS NOT NULL;"
        guard sqlite3_open(path.appendingPathComponent("library.sqlite").path,&db)==SQLITE_OK else{db=nil;throw Failure("无法打开数据库")}
        sqlite3_busy_timeout(db,4000)
        if sqlite3_exec(db,sql,nil,nil,nil) != SQLITE_OK{let e=error();sqlite3_close(db);db=nil;throw e}
    }
    private func error()->Failure{Failure(String(cString:sqlite3_errmsg(db)))}
    @discardableResult func query(_ sql:String,_ params:[String]=[])throws->[[String]]{
        try open()
        var statement:OpaquePointer?
        guard sqlite3_prepare_v2(db,sql,-1,&statement,nil)==SQLITE_OK else{throw error()}
        defer{sqlite3_finalize(statement)}
        for (i,str) in params.enumerated(){_ = str.withCString{sqlite3_bind_text(statement,Int32(i+1),$0,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))}}
        var result=[[String]]()
        while true {
            let c=sqlite3_step(statement)
            if c==SQLITE_DONE{return result}
            guard c==SQLITE_ROW else{throw error()}
            result.append((0..<sqlite3_column_count(statement)).map{sqlite3_column_text(statement,$0).map{String(cString:$0)} ?? ""})
        }
    }
    func transaction(_ op:()throws->Void)throws{
        try query("BEGIN IMMEDIATE")
        do{try op();try query("COMMIT")}catch{_ = try? query("ROLLBACK");throw error}
    }
    func meta(_ k:String)throws->String{try query("SELECT value FROM meta WHERE key=?",[k]).first?.first ?? ""}
    func set(_ k:String,_ v:String)throws{try query("INSERT OR REPLACE INTO meta(key,value) VALUES (?,?)",[k,v])}
    // Stream rows instead of materializing a second copy of the entire library.
    // Reuse decoded JSON only for exact body matches in the previous store snapshot.
    func rows(reusing previous:[Book] = [])throws->[Book]{
        try open()
        var statement:OpaquePointer?
        let sql="SELECT body,search,rev,token,id FROM books ORDER BY entered DESC,id"
        guard sqlite3_prepare_v2(db,sql,-1,&statement,nil)==SQLITE_OK else{throw error()}
        defer{sqlite3_finalize(statement)}
        let old=Dictionary(uniqueKeysWithValues:previous.enumerated().map{($0.element.id,$0.offset)})
        var books=[Book]()
        books.reserveCapacity(previous.count)
        func text(_ index:Int32)->String{
            sqlite3_column_text(statement,index).map{String(cString:$0)} ?? ""
        }
        while true{
            let status=sqlite3_step(statement)
            if status==SQLITE_DONE{return books}
            guard status==SQLITE_ROW else{throw error()}
            try autoreleasepool{
                guard let base=sqlite3_column_blob(statement,0) else{throw Failure("图书内容为空")}
                let bytes=Data(bytesNoCopy:UnsafeMutableRawPointer(mutating:base),count:Int(sqlite3_column_bytes(statement,0)),deallocator:.none)
                let hash=SHA256.hash(data:bytes)
                var b:Book
                if let i=old[text(4)],previous[i].bodyDigest==hash{
                    b=previous[i]
                }else{
                    guard let body=try JSONSerialization.jsonObject(with:bytes) as? Row else{throw Failure("图书格式无效")}
                    b=Book(body)
                    b.bodyDigest=hash
                }
                b.aliases=text(1)
                b.rev=Int(sqlite3_column_int64(statement,2))
                b.token=text(3)
                books.append(b)
            }
        }
    }
    @discardableResult func save(_ books:[Book])throws->[Book]{
        var written=[Book]()
        try transaction{
            for var b in books{
                if let old=try query("SELECT rev,token,conflict FROM books WHERE id=?",[b.id]).first{
                    guard old[0]==String(b.rev),old[1]==b.token,old[2].isEmpty else{throw Failure("图书已更新或存在同步冲突，请重新打开")}
                }
                b.bodyDigest=nil
                b.index()
                b.token=UUID().uuidString
                try query("INSERT INTO books(id,body,search,entered,dirty,token) VALUES (?,?,?,?,1,?) ON CONFLICT(id) DO UPDATE SET body=excluded.body,search=excluded.search,entered=excluded.entered,dirty=1,token=excluded.token",[b.id,try stringify(b.raw),b.aliases,String(b.entered),b.token])
                written.append(b)
            }
        }
        return written
    }
}
