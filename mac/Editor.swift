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
 @State var beforeLookup:Book?
 @State private var deleting:Int?
 func field(_ key:String)->Binding<String>{
    Binding(get:{b[key]},set:{b[key]=$0})
 }
 func tradeField(_ i:Int,_ k:String)->Binding<String>{
    Binding(get:{b.trades.indices.contains(i) ? b.trades[i][k] as? String ?? "":""},set:{if b.trades.indices.contains(i){b.trades[i][k]=$0}})
 }
 var body:some View{
    VStack(alignment:.leading){
        HStack{Button("取消"){if !saving.active{m.edit=nil}}.keyboardShortcut(.cancelAction);Spacer();Button("保存"){save()}.keyboardShortcut(.defaultAction).disabled(working)}
        Text(b.rev==0 && b.token.isEmpty ? "新增图书":"编辑图书").font(.title2.bold()).padding(.top,6)
        if !message.isEmpty{Text(message).foregroundStyle(.secondary)}
        if let previous=beforeLookup{
            HStack{
                Text("仅更新当前草稿，核对后再保存。").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("撤回本次获取"){b=previous;beforeLookup=nil;message=""}
            }
        }
        ScrollView{VStack(alignment:.leading,spacing:11){
            HStack(alignment:.center,spacing:20){
                Jacket(title:b.title,sources:b.sources,width:104)
                VStack(alignment:.leading,spacing:10){
                    lookupField("ISBN","isbn",.isbn)
                    lookupField("豆瓣链接","douban",.subject)
                    HStack{
                        Text("封面网址").frame(width:65,alignment:.leading)
                        TextField("https://",text:field("url"))
                        Button("获取图片"){urlImage()}
                    }
                    HStack{
                        Button("上传封面"){upload()}
                        Button("AI 补全"){ask()}
                        if !b["source"].isEmpty{Text("来源 · "+b["source"]).font(.caption).foregroundStyle(.secondary)}
                    }
                }
            }.padding(14).background(.quaternary.opacity(0.35),in:RoundedRectangle(cornerRadius:12))
            if !suggestions.isEmpty{
              Section("AI 修改建议 · 仅应用到当前草稿"){
                ForEach(suggestions.keys.sorted(),id:\.self){k in
                    let label=editable.first(where:{$0.0==k})?.1 ?? "说明"
                    HStack{Text(label+"："+(suggestions[k] ?? ""));Spacer();Button("采用"){b[k]=suggestions.removeValue(forKey:k) ?? b[k]}}
                }
              }
            }
            Text("书籍信息").font(.headline)
            formField("书名","title")
            HStack(spacing:18){formField("作者","author");formField("国家","country")}
            HStack(spacing:18){formField("译者","translator");formField("出版社","publisher")}
            HStack(spacing:18){formField("出版日期","published");formField("分类","category")}
            HStack(spacing:18){formField("标签","tags");formField("附带书","included")}
            HStack{
                Stepper("每套 \(b.volumes) 册",value:Binding(get:{b.volumes},set:{n in
                    if m.snapshot.all.first(where:{$0.id==b.id})==nil && b.trades.count==1 && b.trades[0]["count"] as? Int==b.volumes{b.trades[0]["count"]=n}
                    b.raw["volumes"]=n
                }),in:1...9999)
                Spacer()
                if b["status"] != "wish"{
                    Picker("阅读状态",selection:field("state")){
                        if !states.contains(b["state"]){Text("保留历史状态").tag(b["state"])}
                        ForEach(states,id:\.self){Text($0)}
                    }.frame(width:205)
                }
            }
            if b["status"]=="library"{transactions}
            HStack(alignment:.top){
                Text("说明").frame(width:65,alignment:.leading)
                TextField("选填",text:field("description"),axis:.vertical).lineLimit(2...20)
            }
        }.textFieldStyle(.roundedBorder).padding(.horizontal,4).padding(.vertical,8)}.disabled(working)
    }.padding(20).frame(width:710).frame(maxHeight:710)
    .alert("删除这条流转记录？",isPresented:Binding(get:{deleting != nil},set:{if !$0{deleting=nil}}),presenting:deleting){index in
        Button("取消",role:.cancel){}
        Button("删除",role:.destructive){
            do{try b.deleteTrade(at:index);message="流转记录已从草稿中删除，保存后生效。"}
            catch{message=error.localizedDescription}
        }
    }message:{index in
        if b.trades.indices.contains(index){
            let row=b.trades[index]
            Text((row["date"] as? String ?? "")+" · "+(row["kind"] as? String ?? "")+" "+String(row["count"] as? Int ?? 1)+" 册")
        }
    }
    #if UI_ACCEPTANCE
    .onAppear{Acceptance.shared.saveDraft = {save()}}
    #endif
 }
 func lookupField(_ label:String,_ key:String,_ source:LookupSource)->some View{
    HStack{
        Text(label).frame(width:65,alignment:.leading)
        TextField(source == .isbn ? "ISBN-10 或 ISBN-13":"粘贴豆瓣图书链接",text:field(key))
        Button("资料及封面"){fetch(source,coverOnly:false)}.help("根据"+label+"获取图书资料和封面")
        Button("仅封面"){fetch(source,coverOnly:true)}.help("只替换封面，保留图书资料")
    }
 }
 func formField(_ title:String,_ key:String)->some View{
    HStack{Text(title).frame(width:65,alignment:.leading);TextField("",text:field(key)).accessibilityLabel(title)}
 }
 var transactions:some View{
    VStack(alignment:.leading,spacing:12){
        HStack{
            Text("流转记录").font(.headline)
            Text(b.stock).foregroundStyle(.teal).fontWeight(.medium)
            Spacer()
            Button{b.trades.append(trade(b.volumes))}label:{Label("添加记录",systemImage:"plus")}
        }
        VStack(spacing:8){
            HStack(spacing:10){
                Text("日期").frame(width:114,alignment:.leading)
                Text("类型").frame(width:95,alignment:.leading)
                Text("册数").frame(width:60,alignment:.trailing)
                Text("补充信息").frame(maxWidth:.infinity,alignment:.leading)
                Color.clear.frame(width:30,height:1)
            }.font(.caption.bold()).foregroundStyle(.secondary)
            ForEach(b.trades.indices,id:\.self){i in
                Divider()
                HStack(spacing:10){
                    TextField("年-月-日",text:tradeField(i,"date")).monospacedDigit().frame(width:114)
                    Picker("类型",selection:tradeField(i,"kind")){ForEach(directions,id:\.self){Text($0)}}.labelsHidden().frame(width:95)
                    TextField("册数",value:Binding(get:{b.trades.indices.contains(i) ? b.trades[i]["count"] as? Int ?? 1:1},set:{if b.trades.indices.contains(i){b.trades[i]["count"]=$0}}),format:.number).multilineTextAlignment(.trailing).frame(width:60)
                    if let attr=tradeAttribute(b.trades[i]["kind"] as? String ?? ""){
                        Text(attr.label).foregroundStyle(.secondary)
                        TextField("选填",text:tradeField(i,attr.key)).accessibilityLabel(attr.label).frame(maxWidth:.infinity).id(attr.key)
                    }else{Spacer()}
                    Button(role:.destructive){deleting=i}label:{Image(systemName:"trash")}.frame(width:30).help("删除此条记录").accessibilityLabel("删除流转记录")
                }
            }
        }.padding(14).background(.quaternary.opacity(0.35),in:RoundedRectangle(cornerRadius:10))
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
 func fetch(_ source:LookupSource,coverOnly:Bool){
    working=true;message="正在查询豆瓣…"
    Task{
        defer{working=false}
        do{
            let result=try await m.snapshot.service.match(b,source:source,coverOnly:coverOnly)
            let attached=result["coverKey"] != b["coverKey"]
            beforeLookup=b
            b=result
            if attached{
                message=coverOnly ? "封面已预览，保存后上传。":"已获取图书资料和封面，保存后上传。"
            }else{message="未取得新封面，已保留原封面。请核对资料或手动上传。"}
        }catch is URLError{message="无法连接网络，未更改草稿。请检查网络后重试。"}
        catch{message="查询失败 · "+error.localizedDescription}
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
        let prior=(t["id"] as? String).flatMap{key in previous.first{$0["id"] as? String==key}} ?? (i<previous.count ? previous[i]:nil)
        if n<=0 || (n%b.volumes != 0 && !(prior?["count"] as? Int==n && old?.volumes==b.volumes)){message="请按整套册数填写";return}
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
          LabeledContent("当前版本",value:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "未知")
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
