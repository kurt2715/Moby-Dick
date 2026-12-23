import SwiftUI
import UniformTypeIdentifiers

private final class SaveLock{var active=false}
struct Editor:View{
 @State private var saving=SaveLock()
 @Environment(Model.self) var m
 @State var b:Book
 @State var working=false
 @State var message=""
 @State var suggestions=[String:String]()
 @State var confirm=false
 func field(_ key:String)->Binding<String>{
    Binding(get:{b[key]},set:{b[key]=$0})
 }
 func tradeField(_ i:Int,_ k:String)->Binding<String>{
    Binding(get:{b.trades[i][k] as? String ?? ""},set:{b.trades[i][k]=$0})
 }
 var body:some View{
    VStack(alignment:.leading){
        HStack{Text("图书资料").font(.title2.bold());Spacer();Button("取消"){if !saving.active{m.edit=nil}}.keyboardShortcut(.cancelAction);Button("保存"){save()}.keyboardShortcut(.defaultAction).disabled(working)}
        if !message.isEmpty{Text(message).foregroundStyle(.secondary)}
        ScrollView{Form{
            Section("封面与书目"){
                HStack{
                    Jacket(title:b.title,sources:b.sources,width:100)
                    VStack(alignment:.leading,spacing:10){
                       TextField("ISBN",text:field("isbn"))
                       TextField("豆瓣条目",text:field("douban"))
                       TextField("封面网址",text:field("url"))
                       HStack{
                         Button("豆瓣查询"){fetch()}
                         Button("获取图片"){urlImage()}
                         Button("上传封面"){upload()}
                         Button("AI 补全"){ask()}
                       }
                    }
                }
            }
            if !suggestions.isEmpty{
              Section("AI 修改建议 · 仅应用到当前草稿"){
                ForEach(suggestions.keys.sorted(),id:\.self){k in
                    let label=editable.first(where:{$0.0==k})?.1 ?? "说明"
                    HStack{Text(label+"："+(suggestions[k] ?? ""));Spacer();Button("采用"){b[k]=suggestions.removeValue(forKey:k) ?? b[k]}}
                }
              }
            }
            Section("书籍信息"){
                ForEach(editable.filter{$0.0 != "isbn"},id:\.0){key,label in TextField(label,text:field(key))}
                Stepper("每套 \(b.volumes) 册",value:Binding(get:{b.volumes},set:{n in
                    if m.snapshot.all.first(where:{$0.id==b.id})==nil && b.trades.count==1 && b.trades[0]["count"] as? Int==b.volumes{b.trades[0]["count"]=n}
                    b.raw["volumes"]=n
                }),in:1...9999)
                if b["status"] != "wish"{Picker("阅读状态",selection:field("state")){ForEach(states,id:\.self){Text($0)}}}
                TextField("说明",text:field("description"),axis:.vertical).lineLimit(3...20)
            }
            if b["status"]=="library"{transactions}
        }.formStyle(.columns).padding(.horizontal,4)}.disabled(working)
    }.padding(20).frame(width:710).frame(maxHeight:655)
    #if UI_ACCEPTANCE
    .onAppear{Acceptance.shared.saveDraft = {save()}}
    #endif
 }
 var transactions:some View{
    Section("流转记录 · 按册填写"){
        ForEach(b.trades.indices,id:\.self){i in
            VStack{
                HStack{
                    TextField("日期",text:tradeField(i,"date"))
                    Picker("方向",selection:tradeField(i,"kind")){ForEach(directions,id:\.self){Text($0)}}
                    TextField("册数",value:Binding(get:{b.trades[i]["count"] as? Int ?? 1},set:{b.trades[i]["count"]=$0}),format:.number).frame(width:95)
                }
                HStack{TextField("平台",text:tradeField(i,"platform"));TextField("交易对方",text:tradeField(i,"party"))}
            }
        }
        HStack{Button("添加记录"){b.trades.append(trade(b.volumes))};Spacer();Text(b.stock)}
    }
 }
 func upload(){
    let picker=NSOpenPanel();picker.allowedContentTypes=[.image]
    if picker.runModal() == .OK,let url=picker.url{
        do{try b.attach(Data(contentsOf:url),"本地上传");message="封面已预览，保存后生效"}catch{message=error.localizedDescription}
    }
 }
 func urlImage(){
    guard let url=secureURL(b["url"]) else{message="请提供 HTTPS 图片网址";return}
    working=true;message="正在下载"
    Task{defer{working=false};do{try b.attach(await download(url),"网址");message="封面已预览"}catch{message=error.localizedDescription}}
 }
 func fetch(){
    working=true;message="正在核对豆瓣条目…"
    Task{
        defer{working=false}
        do{
            var draft=b
            if !draft["douban"].isEmpty{draft["coverKey"]=""}
            let result=try await m.snapshot.service.match(draft)
            if result["coverKey"].isEmpty && !b["coverKey"].isEmpty{
               var retained=result;retained["coverKey"]=b["coverKey"];b=retained
            }else{b=result}
            message="查询完成，保存前请核对资料"
        }catch{message=error.localizedDescription}
    }
 }
 func ask(){
    working=true;message="正在获取 AI 建议…"
    Task{defer{working=false};do{
        let result=try await m.snapshot.service.request("ai",["task":"enrich","query":"补全书目、分类、标签和说明","books":[b.aiInfo]])
        let fields=result["suggestion"] as? Row ?? [:]
        suggestions.removeAll()
        for key in editable.map(\.0)+["description"]{
            if let value=fields[key] as? String,!value.isEmpty,value != b[key]{suggestions[key]=value}
        }
        message=suggestions.isEmpty ? "暂无新建议":"请核对下方建议并选择采用"
    }catch{message=error.localizedDescription}}
 }
 func save(){
    var b=self.b
    let old=b.token.isEmpty && b.rev==0 ? nil : m.snapshot.all.first{$0.id==b.id}
    guard !b["title"].isEmpty || isbn13(b["isbn"]) != nil else{message="请填写书名或有效 ISBN";return}
    if old?["isbn"] != b["isbn"] && !b["isbn"].isEmpty {
        guard let isbn=isbn13(b["isbn"]) else{message="请核对 ISBN";return}
        guard !m.snapshot.all.contains(where:{$0.id != b.id && $0["status"] != "trash" && isbn13($0["isbn"])==isbn})else{message="已有相同 ISBN，请编辑其流转记录";return}
        b["isbn"]=isbn
    }
    guard b.count>=0 else{message="出库数量不能超过现存";return}
    for (i,t) in b.trades.enumerated(){
        let n=t["count"] as? Int ?? 0
        let previous=(old?.trades ?? [])
        if n<=0 || (n%b.volumes != 0 && !(i<previous.count && previous[i]["count"] as? Int==n && old?.volumes==b.volumes)){message="请按整套册数填写";return}
    }
    if b.entered==0 && old==nil || (old?.count ?? 0)<b.count {b.raw["entered"]=nowMS()}
    guard !saving.active else{return}
    saving.active=true
    let value=b
    Task{
        defer{saving.active=false}
        let progress=Task{
            try? await Task.sleep(for:.milliseconds(80))
            if !Task.isCancelled && saving.active{working=true}
        }
        defer{progress.cancel()}
        do{
            m.snapshot=try await m.store.saveDraft(value)
            #if UI_ACCEPTANCE
            Acceptance.shared.committed()
            #endif
            if m.page != value["status"]{m.page=value["status"]}
            m.detail=value.id
            m.deferCatalogRefresh()
            m.edit=nil
            // Commit the updated detail immediately after the successful transaction.
            if let window=NSApp.keyWindow {
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
            }
            m.online()
        }catch{message=error.localizedDescription;working=false}
    }
 }
}
struct SettingsPanel:View{
 @Environment(Model.self) var m
 @AppStorage("mode") var mode="跟随系统"
 @State var update=""
 var body:some View{
    Form{
       Section("白鲸 · Moby Dick"){
          Picker("外观",selection:$mode){ForEach(["跟随系统","浅色","深色"],id:\.self){Text($0)}}
          Text("本机 \(m.snapshot.all.count) 条记录，待上传 \(m.snapshot.count) 条")
          Button("打开数据目录"){NSWorkspace.shared.open(baseDir)}
       }
       Section("同步与 Gemini"){
          Text(m.snapshot.service.ready ? "Google 已登录" : "登录 Google 后启用同步、豆瓣和 Gemini。本地功能可离线使用。")
          HStack{
             Button(m.signing ? "请在浏览器中授权…" : m.snapshot.service.ready ? "退出 Google" : "登录 Google"){m.login()}.disabled(m.signing || m.busy)
             Button("立即同步"){m.online()}.disabled(!m.snapshot.service.ready || m.busy)
             Text(m.info)
          }
       }
       if !m.snapshot.conflicts.isEmpty{
          Section("同步冲突 · 请核对后决定保留哪份"){
            ForEach(m.snapshot.conflicts.keys.sorted(),id:\.self){id in
               let local=m.snapshot.all.first{$0.id==id}
               let conflict=m.snapshot.conflicts[id] ?? ""
               let remote=(try? parse(conflict)["body"] as? String) ?? ""
               DisclosureGroup(local?.title ?? id){
                   Text("本机 "+((try? stringify(local?.raw ?? [:])) ?? "")).textSelection(.enabled)
                   Text("云端 "+remote).textSelection(.enabled)
                   HStack{ForEach([true,false],id:\.self){keep in Button(keep ? "保留本机":"采用云端"){Task{do{try await m.store.resolve(id,conflict,local:keep);await m.reload()}catch{m.error=error.localizedDescription}}}}}
               }
            }
          }
       }
       Section("应用更新"){
         Button("检查 GitHub Releases"){Task{
            do{let bytes=try await download(URL(string:"https://api.github.com/repos/kurt2715/Moby-Dick/releases/latest")!)
                let json=try parse(String(decoding:bytes,as:UTF8.self));update="最新正式版本 "+(json["tag_name"] as? String ?? "")
            }catch{update="暂未发现正式版本，或网络不可用"}
         }}
         Text(update)
         Link("查看发布记录",destination:URL(string:"https://github.com/kurt2715/Moby-Dick/releases")!)
       }
    }.formStyle(.grouped)
 }
}
