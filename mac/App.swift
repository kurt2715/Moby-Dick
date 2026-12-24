import SwiftUI
import Network

let pages=["library":"藏书","wish":"想买","pending":"待确认","trash":"回收站","settings":"设置"]
let symbols=["library":"books.vertical","wish":"heart","pending":"tray","trash":"trash","settings":"gearshape"]
let states=["未读","在读","已读"]
let directions=["买入","受赠","卖出","赠出","遗失","丢弃"]
let columns=[("author","作者"),("country","国家"),("translator","译者"),("publisher","出版社"),("published","出版日期"),("isbn","ISBN")]
let editable=[("title","书名")]+columns+[("category","分类"),("tags","标签"),("included","附带书")]
@MainActor @Observable final class Model {
 let store=Store()
 let monitor=NWPathMonitor()
 var snapshot=Snapshot(all:[],service:Service(),count:0,conflicts:[:])
 var page="library" {didSet{if page != oldValue{detail=nil;changingSection=true;smart=nil;query="";filter="全部";selected=[];aiText="";changingSection=false;refresh()}}}
 private var changingSection=false
 private var catalogDirty=false
 func deferCatalogRefresh(){catalogDirty=true;generation+=1}
 var detail:String?{
    didSet{if detail==nil && catalogDirty{refresh()}}
 }
 var edit:Book?
 var filter="全部"{didSet{refresh()}}
 var query=""{didSet{searchTask?.cancel();checking=false;smart=nil;refresh()}}
 var newest=true{didSet{refresh()}}
 var shown=[Book]()
 var amount=0
 private var again=false
 private var retryAfter=[String:Date]()
 var selected=Set<String>()
 var info="正在打开书库"
 struct SmartResult:Sendable{
    let ids:Set<String>
    let keywords:[String]
    let summary:String
    init(_ result:[String:Any],candidates:[Book]){
        let known=Set(candidates.map(\.id))
        ids=known.intersection(result["ids"] as? [String] ?? [])
        keywords=ids.isEmpty ? (result["keywords"] as? [String] ?? []).map{$0.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()}.filter{!$0.isEmpty} : []
        summary=(keywords.isEmpty ? "智能查询":"关键词相关")+" · "+(result["answer"] as? String ?? "查询完成")
    }
    func matches(_ b:Book)->Bool{ids.contains(b.id)||keywords.contains{b.aliases.contains($0)}}
 }
 var smart:SmartResult?
 private var searchTask:Task<Void,Never>?
 func clearSmart(){searchTask?.cancel();checking=false;smart=nil;refresh()}
 var aiText=""
 var error=""
 var busy=false
 var loaded=false
 var signing=false
 var duplicate:Book?
 var addCode=false
 var checking=false
 var generation=0
 var started=false

 var current:Book?{guard let detail else{return nil};return snapshot.all.first{$0.id==detail}}
 func refresh(){
    if changingSection{return}
    catalogDirty=false
    generation+=1
    let answer=smart
    aiText=answer?.summary ?? (checking ? "正在智能查询 · 当前显示本地结果":"")
    let id=generation,list=snapshot.all,section=page,f=filter,down=newest
    let text=query.trimmingCharacters(in:.whitespacesAndNewlines)
    if section=="settings"{return}
    Task{
        let result=await Task.detached(priority:.userInitiated){()->([Book],Int) in
            let plan=SearchPlan(text)
            var result=list.filter{b in
                guard b["status"]==section else{return false}
                switch f{
                case "现存":if b.count<=0{return false}
                case "曾经拥有":if b.count != 0 || b.trades.isEmpty{return false}
                case "多册":if b.volumes<=1{return false}
                case "全部":break
                default:if b["state"] != f{return false}
                }
                return answer?.matches(b) ?? plan.test(b)
            }
            if !down{result.reverse()}
            return (result,result.reduce(0){$0+$1.count})
        }.value
        if generation==id{
            shown=result.0;amount=result.1
            if answer==nil && !checking && aiText.isEmpty && SearchPlan.subject(text)=="工具书"{
                aiText="本地相关 · 含词典、手册、年鉴等"
            }
        }
    }
 }
 func start()async{
    guard !started else{return};started=true
    await reload()
    // Load the transliteration tables off the main thread before the first user query or write.
    if var sample=snapshot.all.first{
        Task.detached(priority:.utility){sample.index()}
    }
    if await GoogleSession.shared.restore(){await store.setLogin(true);await reload()}
    monitor.pathUpdateHandler={ [weak self] path in if path.status == .satisfied{Task{@MainActor in self?.online()}} }
    monitor.start(queue:DispatchQueue(label:"whale.network"))
 }
 func login(){
    guard !signing,!busy else{return}
    signing=true
    Task{
        defer{signing=false}
        do{
            let connected=snapshot.service.ready
            if connected{try await GoogleSession.shared.signOut()}
            else{try await GoogleSession.shared.signIn()}
            await store.setLogin(!connected)
            await reload()
            if !connected{online()}
        }catch{self.error=error.localizedDescription}
    }
 }
 func reload()async{
    do{
        snapshot=try await store.reload()
        await Images.shared.configure(snapshot.service)
        loaded=true
        info=snapshot.service.ready ? "本机已就绪" : "本机模式"
        refresh()
    }catch{self.error=error.localizedDescription}
 }
 func updateProgress(_ text:String){info=text}
 func manualSync(){
    guard loaded,!busy else{return}
    guard snapshot.service.ready else{info="请在设置中登录 Google 后同步";return}
    online()
 }
 func online(){
    guard loaded,snapshot.service.ready else{return}
    if busy{again=true;return}
    busy=true;info="正在同步…"
    Task{
        defer{
            busy=false
            if again{again=false;online()}
        }
        do{
            if try await store.sync(snapshot.service,progress:{text in await self.updateProgress(text)}){await reload()}
            info=snapshot.count>0 ? "待上传 \(snapshot.count) 条":snapshot.conflicts.isEmpty ? "已同步 · "+Date.now.formatted(date:.omitted,time:.shortened) : "请处理同步冲突"
        }catch{if snapshot.count>0{await reload()};info="同步待重试 · "+error.localizedDescription}
        for var b in snapshot.all where ["pending","library","wish"].contains(b["status"]) && b["title"].isEmpty && !b["isbn"].isEmpty{
           if edit?.id==b.id || (retryAfter[b.id] ?? .distantPast)>Date(){continue}
           retryAfter[b.id]=Date().addingTimeInterval(600)
           do{
              b=try await snapshot.service.match(b)
              guard !b["title"].isEmpty,edit?.id != b.id else{continue}
              try await store.save([b]);await reload();again=true
           }catch{info="待补全 · "+error.localizedDescription;if error is URLError{retryAfter[b.id]=nil;break}}
        }
    }
 }
 func commit(_ records:[Book],completion:@escaping ()->Void={}){
    Task{
        do{
            try await store.save(records)
            await reload();completion()
            try? await Task.sleep(for:.seconds(1));online()
        }catch{self.error=error.localizedDescription}
    }
 }
 func scan(_ raw:String){
    guard let code=isbn13(raw) else{error="ISBN 校验失败";return}
    let duplicates=snapshot.all.filter{isbn13($0["isbn"])==code && $0["status"] != "trash"}
    if duplicates.count>1{page="library";query=code;detail=nil;info="同 ISBN 有多条记录，请先选择对应分册";return}
    if let existing=duplicates.first{
        if existing["status"]=="pending"{page="pending";info="此 ISBN 已暂存"}
        else{duplicate=existing}
        return
    }
    var b=Book("pending");b["isbn"]=code;b.raw["entered"]=nowMS()
    commit([b]){self.page="pending";self.info="已暂存 · 等待确认"}
 }
 func addCopy(_ book:Book)->Book{
    var b=book;b["status"]="library";b.trades.append(trade(b.volumes));b.raw["entered"]=nowMS();return b
 }
 func moveToWish(_ books:[Book]){
    let items=books.filter{$0["status"]=="pending"}.map{book in
        var copy=book
        copy["status"]="wish"
        return copy
    }
    guard !items.isEmpty else{return}
    commit(items){
        self.selected.subtract(items.map(\.id))
        if self.page=="pending",items.contains(where:{$0.id==self.detail}){self.detail=nil}
        self.info="已加入想买 · "+String(items.count)+" 条"
    }
 }
 func confirm(){
    let items=shown.filter{selected.contains($0.id)}.map(addCopy)
    if !items.isEmpty{commit(items){self.selected=[]}}
 }
 func remove(_ book:Book){
    var b=book
    b.toggleTrash()
    commit([b]){self.detail=nil}
 }
 func ask(_ force:Bool=false){
    let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
    guard !q.isEmpty else{return}
    let list=snapshot.all.filter{$0["status"]==page}
    if !force && (isbn13(q) != nil || list.contains(where:{$0.title==q || $0["author"]==q}) || !["推荐","哪些","关于","帮我","适合","为什么","类似","列出"].contains(where:{q.contains($0)})){return}
    guard !checking else{return}
    if smart != nil{clearSmart()}
    guard snapshot.service.ready else{aiText="请在设置中登录 Google · 当前显示本地结果";return}
    checking=true
    aiText="正在智能查询 · 当前显示本地结果"
    searchTask=Task{
       defer{if !Task.isCancelled{checking=false}}
       do{
          let candidates=await Task.detached(priority:.userInitiated){
             let plan=SearchPlan(SearchPlan.subject(q))
             let hits=Array(list.lazy.filter{!plan.q.isEmpty && plan.test($0)}.prefix(30))
             return plan.q.isEmpty && q.contains("推荐") ? Array(list.prefix(30)):hits
          }.value
          try Task.checkCancellation()
          let result=try await snapshot.service.searchAI(["query":q,"task":q.contains("推荐") && !candidates.isEmpty ? "recommend":"search","books":candidates.map(\.aiInfo)])
          try Task.checkCancellation()
          let answer=SmartResult(result,candidates:candidates)
          guard !answer.ids.isEmpty || !answer.keywords.isEmpty else{
            aiText="未获得匹配书目 · 当前显示本地结果";return
          }
          smart=answer
          refresh()
       }catch{
          if !Task.isCancelled{aiText=searchFailure(error)+" · 当前显示本地结果"}
       }
    }
 }
}
@main struct Whale:App{
 @State var model=Model()
 var body:some Scene{
    Window("白鲸 · Moby Dick",id:"main"){Shelf(m:model).environment(model).frame(minWidth:860,minHeight:600)}
       .defaultSize(width:1180,height:780)
 }
}
