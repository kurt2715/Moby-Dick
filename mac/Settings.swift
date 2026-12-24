import SwiftUI

struct SettingsPanel:View{
 @Environment(Model.self) var m
 @AppStorage("mode") var mode="跟随系统"
 @State var update=""
 @State private var downloadURL:URL?
 @Environment(\.colorScheme) private var scheme
 @State private var signingOut=false
 @State private var checking=false
 private var dark:Bool{scheme == .dark}
 private var accent:Color{dark ? Color(red:0.31,green:0.89,blue:0.86):Color(red:0.0,green:0.38,blue:0.41)}
 private var ready:Bool{m.snapshot.service.ready}
 private var banner:some View{
    ZStack{
        Canvas{ctx,size in
            for i in 0..<12{
                var path=Path()
                for x in stride(from:0.0,through:size.width,by:2){
                    let u=x/size.width
                    let y=size.height*0.67+Double(i)*3.1+sin(u*10+Double(i)*0.1)*15+cos(u*17)*6
                    let point=CGPoint(x:x,y:y)
                    if x==0{path.move(to:point)}else{path.addLine(to:point)}
                }
                ctx.stroke(path,with:.color(accent.opacity(0.20)),lineWidth:0.65)
            }
        }.mask(LinearGradient(colors:[.clear,.clear,.black,.black,.clear],startPoint:.leading,endPoint:.trailing))
        HStack{
            VStack(alignment:.leading,spacing:7){
                Text("白鲸").font(.custom("Songti SC",size:48).weight(.bold)).tracking(4)
                Text("MOBY DICK").font(.custom("Baskerville",size:18)).tracking(5)
                Text(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "未知版本")
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary).padding(.top,4)
            }
            Spacer()
            Image(nsImage:Shelf.icon).resizable().scaledToFit().frame(width:192,height:192).accessibilityHidden(true)
        }.padding(.horizontal,24)
    }.frame(height:204)
 }
 private func row<Content:View>(_ symbol:String,_ title:String,@ViewBuilder trailing:()->Content)->some View{
    HStack(spacing:15){
        Image(systemName:symbol).foregroundStyle(accent).font(.system(size:18)).frame(width:26)
        Text(title).font(.system(size:15))
        Spacer()
        trailing()
    }.padding(.horizontal,19).frame(minHeight:59)
 }
 private var syncCard:some View{
    HStack(spacing:14){
        Image(systemName:!ready ? "icloud.slash":m.busy ? "arrow.triangle.2.circlepath.icloud":m.info.hasPrefix("已同步") ? "checkmark.icloud":"icloud")
            .font(.system(size:25)).foregroundStyle(accent)
        VStack(alignment:.leading,spacing:5){
            Text("Google 同步").font(.system(size:16,weight:.medium))
            Text(ready ? m.info:"未登录 · 本地模式").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Text("本机 \(m.snapshot.all.count) 条 · 待上传 \(m.snapshot.count) 条 · 冲突 \(m.snapshot.conflicts.count) 条")
              .font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Button(m.busy ? "同步中…" : ready ? "立即同步":"登录 Google"){
            if ready{m.manualSync()}else{m.login()}
        }.foregroundStyle(accent).buttonStyle(.plain).fontWeight(.semibold).disabled(m.busy || m.signing)
    }.padding(20).background(accent.opacity(0.075),in:RoundedRectangle(cornerRadius:16))
        .overlay(RoundedRectangle(cornerRadius:16).stroke(accent.opacity(0.15)))
 }
 var body:some View{
  ScrollView{
   VStack(alignment:.leading,spacing:0){
    Text("设置").font(.title.bold())
    banner
    syncCard.padding(.bottom,8)
    row("person","Google 账号"){
        Button(m.signing ? "请在浏览器中授权…" : ready ? "已登录  ›":"未登录  ›"){
            if ready{signingOut=true}else{m.login()}
        }.buttonStyle(.plain).foregroundStyle(.secondary).disabled(m.signing || m.busy)
        .confirmationDialog("退出 Google 账号？",isPresented:$signingOut){
            Button("退出登录并停止同步",role:.destructive){m.login()}
        }message:{Text("本地书库将保留。重新登录后可恢复同步、豆瓣和 Gemini。")}
    }
    Divider()
    row("paintbrush","外观"){
        Picker("外观",selection:$mode){ForEach(["跟随系统","浅色","深色"],id:\.self){Text($0)}}.labelsHidden().pickerStyle(.segmented).frame(width:240)
    }
    Divider()
    row("folder","数据目录"){
        Button("打开文件夹"){NSWorkspace.shared.open(baseDir)}.buttonStyle(.plain).foregroundStyle(accent)
    }
    Divider()
    row("arrow.triangle.2.circlepath","检查更新"){
        Button(checking ? "正在检查…" : "检查 GitHub 更新  ›"){
            checking=true
            Task{
                defer{checking=false}
                downloadURL=nil
                do{
                    let bytes=try await download(URL(string:"https://api.github.com/repos/kurt2715/Moby-Dick/releases/latest")!)
                    let json=try parse(String(decoding:bytes,as:UTF8.self))
                    guard let tag=json["tag_name"] as? String,
                          let current=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String else{throw Failure("版本信息不完整")}
                    if newerVersion(tag,than:current){
                        update="可更新到 "+tag
                        let prefix="https://github.com/kurt2715/Moby-Dick/releases/download/"+tag+"/"
                        let urls=(json["assets"] as? [Row] ?? []).compactMap{$0["browser_download_url"] as? String}
                        downloadURL=urls.first{$0.hasPrefix(prefix) && $0.hasSuffix(".dmg")}.flatMap{URL(string:$0)}
                    }else{update="已是最新版本 · "+current}
                }catch{update="暂未发现正式版本，或网络不可用"}
            }
        }.disabled(checking).buttonStyle(.plain).foregroundStyle(accent)
    }
    Divider()
    if !update.isEmpty{
        HStack{Text(update);Spacer();if let downloadURL{Link("下载 Mac 版",destination:downloadURL)};Link("查看发布记录",destination:URL(string:"https://github.com/kurt2715/Moby-Dick/releases")!)}
            .padding().foregroundStyle(.secondary)
    }
       if !m.snapshot.conflicts.isEmpty{
          VStack(alignment:.leading,spacing:12){
            Text("同步冲突 · 请核对后决定保留哪份").font(.headline).padding(.top)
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
   }.frame(maxWidth:760).padding(.horizontal,40).padding(.vertical,24).frame(maxWidth:.infinity)
  }.background(dark ? Color(red:0.028,green:0.085,blue:0.13):Color(red:0.98,green:0.98,blue:0.965))
   .tint(accent)
 }
}
