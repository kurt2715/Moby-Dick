import SwiftUI
import SQLite3

struct ResultSet: Sendable {
    var route = ""
    var items = [String]()
}
actor Library {
    private var db: OpaquePointer?
    func sql(_ file: String) throws -> String {
        guard let url = Bundle.main.url(forResource:file,withExtension:"sql") else { throw CocoaError(.fileNoSuchFile) }
        return try String(contentsOf:url,encoding:.utf8)
    }
    func search(_ query:String) throws -> ResultSet {
        if db == nil {
            guard sqlite3_open(":memory:", &db)==SQLITE_OK else { throw CocoaError(.fileReadUnknown) }
            for name in ["schema","seed","bench"] {
                guard sqlite3_exec(db,try sql(name),nil,nil,nil)==SQLITE_OK else { throw CocoaError(.fileReadCorruptFile) }
            }
        }
        var stmt:OpaquePointer?
        guard sqlite3_prepare_v2(db,try sql("search"),-1,&stmt,nil)==SQLITE_OK else { throw CocoaError(.fileReadUnknown) }
        defer { sqlite3_finalize(stmt) }
        _ = query.withCString { sqlite3_bind_text(stmt,1,$0,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self)) }
        sqlite3_bind_int(stmt,2,Int32(Calendar.current.component(.year,from:Date())))
        var result=ResultSet()
        func field(_ n:Int32) -> String { String(cString:sqlite3_column_text(stmt,n)) }
        while true {
            try Task.checkCancellation()
            let code=sqlite3_step(stmt)
            if code==SQLITE_DONE { return result }
            guard code==SQLITE_ROW else { throw CocoaError(.fileReadUnknown) }
            result.route=field(0)
            if sqlite3_column_type(stmt,1) != SQLITE_NULL { result.items.append(field(2)+"    ·    "+field(3)) }
        }
    }
}
struct Shelf: View {
    @State private var query=""
    @State private var result=ResultSet()
    @State private var status=""
    @State private var latest=Latest()
    @State private var library=Library()
    func run(_ q:String,submit:Bool=false) {
        status=""
        let db=library
        latest.submit({ try await db.search(q) }) { outcome in
            switch outcome {
            case .success(let hits):
                result=hits
                if hits.route=="enhance" {
                    status=submit ? "已识别复杂查询 · Gemini 尚未连接" : "按回车尝试智能查询"
                } else { status=hits.route=="filter" ? "本地条件查询" : "本地搜索" }
            case .failure: status="本地查询失败"
            }
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Image(systemName:"water.waves").foregroundStyle(.teal)
                Text("白鲸").font(.title.bold())
                Text("MOBY DICK").tracking(2).foregroundStyle(.secondary)
                Spacer()
                Text("离线实验库 · 10,000 册").foregroundStyle(.secondary)
            }
            TextField("搜索书名、作者、ISBN，或输入「去年京东买的未读书」",text:$query)
                .textFieldStyle(.roundedBorder).controlSize(.large)
                .onChange(of:query) { _,q in run(q) }.onSubmit { run(query,submit:true) }
            Text(status+"  ·  显示前 80 条以内").foregroundStyle(.secondary)
            List(result.items.indices,id:\.self) { i in
                Label(result.items[i],systemImage:"book.closed").padding(.vertical,5)
            }.overlay { if result.items.isEmpty { Text("没有本地匹配").foregroundStyle(.secondary) } }
        }.padding(24).frame(minWidth:620,minHeight:460).onAppear { run(query) }
    }
}
@main struct Whale: App {
    var body: some Scene { WindowGroup("白鲸 · Moby Dick") { Shelf() } }
}
