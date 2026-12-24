import SwiftUI
import Vision

private final class ShelfMemory {var y:CGFloat=0}

private struct ShelfAnchor:NSViewRepresentable {
    let memory:ShelfMemory
    final class Probe:NSView {
        var memory:ShelfMemory?
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            guard window != nil, let scroll=enclosingScrollView,let memory else{return}
            let clip=scroll.contentView
            let target=memory.y
            if target>0{
                DispatchQueue.main.async{[weak self] in
                    guard self?.window != nil else{return}
                    clip.scroll(to:NSPoint(x:0,y:target))
                    scroll.reflectScrolledClipView(clip)
                }
            }
            NotificationCenter.default.removeObserver(self)
            NotificationCenter.default.addObserver(self,selector:#selector(scrolled),name:NSView.boundsDidChangeNotification,object:clip)
        }
        @objc func scrolled(){
            guard window != nil,let scroll=enclosingScrollView else{return}
            memory?.y=max(0,scroll.contentView.bounds.origin.y)
        }
    }
    func makeNSView(context:Context)->Probe{let v=Probe();v.memory=memory;return v}
    func updateNSView(_ view:Probe,context:Context){view.memory=memory}
}

struct Shelf:View{
 static let icon: NSImage = {
    guard let url=Bundle.main.url(forResource:"Whale",withExtension:"icns"),
          let artwork=NSImage(contentsOf:url) else{return NSApplication.shared.applicationIconImage}
    return artwork
 }()
 @Bindable var m:Model
 @Environment(\.scenePhase) var phase
 @AppStorage("mode") var mode="跟随系统"
 @AppStorage("grid") var grid=true
 @State private var memory=ShelfMemory()
 @State private var expanded=false
 @State private var limit=240
 @State private var code=""
 @State private var pullArmed=false
 @FocusState private var focused:Bool
 var body:some View{
    NavigationSplitView{
      VStack(alignment:.leading){
        HStack{
            Image(nsImage:Self.icon).resizable().scaledToFit().frame(width:46,height:46)
                .onAppear{NSApplication.shared.applicationIconImage=Self.icon}
            VStack(alignment:.leading){Text("白鲸").font(.title.bold());Text("MOBY DICK").font(.caption2).tracking(2)}
        }.padding()
        List(selection:Binding<String?>(get:{m.page},set:{if let s=$0{m.page=s;m.detail=nil}})){
            Section("图书馆"){
                ForEach(["library","wish","pending","trash"],id:\.self){k in
                    Label(pages[k]!,systemImage:symbols[k]!).tag(k)
                }
            }
            Section("系统"){Label("设置",systemImage:"gearshape").tag("settings")}
        }.listStyle(.sidebar)
        Text(m.info).font(.caption).foregroundStyle(.secondary).padding()
      }.navigationSplitViewColumnWidth(min:160,ideal:190,max:230)
    }detail:{
      VStack(spacing:0){
         if m.page != "settings"{
            HStack{
                TextField("书名、作者、ISBN 或自然语言",text:$m.query)
                    .textFieldStyle(.roundedBorder).controlSize(.large).focused($focused)
                    .onSubmit{m.detail=nil;m.ask()}
                Button{m.detail=nil;m.ask(true)}label:{Label("智能查询",systemImage:"sparkles")}.disabled(m.checking)
                Menu("识别入库"){
                    Button("录入 ISBN"){m.addCode=true}.keyboardShortcut("i")
                    Button("条码图片 · 离线"){m.importImage("barcode")}
                    Button("封面图片 · 联网"){m.importImage("cover")}
                    Button("版权页图片 · 联网"){m.importImage("copyright")}
                }.fixedSize()
                Button(m.page=="wish" ? "新增想买":"新增图书"){m.edit=Book(m.page=="wish" ? "wish":"library")}
                    .keyboardShortcut("n").buttonStyle(.borderedProminent)
            }.padding().disabled(!m.loaded)
            Divider()
         }
         if m.page=="settings"{SettingsPanel()}
         else if let detail=m.current{Details(book:detail)}
         else{catalog}
      }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
    .onChange(of:[m.page,m.query,m.filter,String(grid)]){_,_ in
        memory=ShelfMemory()
    }
    .tint(.teal)
    .modifier(WhaleAppearance(mode:mode))
    .task{
        #if UI_ACCEPTANCE
        Task { await Acceptance.shared.run(m) }
        #endif
        await m.start()
        while !Task.isCancelled{
            do{try await Task.sleep(for:.seconds(90))}catch{return}
            if !m.busy && NSApplication.shared.isActive && m.snapshot.service.ready{m.online()}
        }
    }
    .onChange(of:phase){_,phase in if phase == .active{m.online()}}
    .disabled(m.edit != nil)
    .accessibilityHidden(m.edit != nil)
    .overlay{
        if let book=m.edit {
            ZStack{
                Color.black.opacity(0.25).ignoresSafeArea()
                Editor(b:book).id(book.id).environment(m)
                  .background(.background,in:RoundedRectangle(cornerRadius:16))
                  .overlay(RoundedRectangle(cornerRadius:16).stroke(.secondary.opacity(0.25)))
                  .padding(14)
            }
        }
    }
    .sheet(isPresented:$m.addCode){isbnForm}
    .alert("白鲸",isPresented:Binding(get:{!m.error.isEmpty},set:{if !$0{m.error=""}})){Button("知道了"){m.error=""}}message:{Text(m.error)}
    .confirmationDialog("本机已有此 ISBN",isPresented:Binding(get:{m.duplicate != nil},set:{if !$0{m.duplicate=nil}}),presenting:m.duplicate){b in
       Button("查看已有图书"){m.page=b["status"];m.detail=b.id}
       Button("增加一份并编辑入库记录"){m.edit=m.addCopy(b)}
       Button("跳过",role:.cancel){}
    }message:{b in Text(b.title+" · "+b.stock+"，默认跳过")}
    .background(Button("搜索"){focused=true}.keyboardShortcut("f").hidden())
 }
 var isbnForm:some View{
    VStack(alignment:.leading,spacing:16){
        Text("ISBN 入库").font(.title2.bold())
        TextField("输入条形码或粘贴 ISBN",text:$code)
        Text("暂存至待确认，联网后自动查询资料。").foregroundStyle(.secondary)
        HStack{Button("取消"){m.addCode=false};Spacer();Button("查重并暂存"){m.addCode=false;m.scan(code);code=""}.keyboardShortcut(.defaultAction).disabled(isbn13(code)==nil)}
    }.padding(28).frame(width:420)
 }
 var catalog:some View{
    VStack(alignment:.leading,spacing:14){
       HStack{
          Text(m.page=="library" ? "我的藏书":pages[m.page]!).font(.title.bold())
          Text("\(m.shown.count) 条").foregroundStyle(.secondary)
          if m.page=="library"{Text("现存 \(m.amount) 册").foregroundStyle(.secondary)}
          Spacer()
          if m.page=="library"{
             Button{m.manualSync()}label:{Image(systemName:"arrow.clockwise").symbolEffect(.rotate,isActive:m.busy)}
               .help("同步藏书，也可在列表顶部下拉").keyboardShortcut("r").disabled(m.busy)
          }
          Button{m.newest.toggle()}label:{HStack{Text("入库时间");Image(systemName:m.newest ? "arrow.down":"arrow.up")}}.help(m.newest ? "最新在前":"最早在前")
          Picker("",selection:$grid){Image(systemName:"square.grid.2x2").tag(true);Image(systemName:"list.bullet").tag(false)}.pickerStyle(.segmented).frame(width:85)
       }
       if m.page=="library"{
                Picker("",selection:$m.filter){ForEach(["全部","现存","曾经拥有","多册"]+states,id:\.self){Text($0)}}.pickerStyle(.segmented).labelsHidden().frame(height:28)
       }
       if !m.aiText.isEmpty{
          HStack(alignment:.top,spacing:10){
             Image(systemName:"sparkles").foregroundStyle(.teal)
             if expanded{
                 ExpandedAnswer(text:m.aiText)
             }else{
                 Text(m.aiText).textSelection(.enabled).lineLimit(2).frame(maxWidth:.infinity,alignment:.leading)
             }
             if m.aiText.count>40{Button(expanded ? "收起":"展开"){expanded.toggle()}.buttonStyle(.plain)}
             Button{m.clearSmart()}label:{Image(systemName:"xmark")}.buttonStyle(.plain).help("返回本地查询")
          }.padding(10).background(.teal.opacity(0.08),in:RoundedRectangle(cornerRadius:9))
          .onChange(of:m.aiText){_,_ in expanded=false}
       }
       if m.page=="pending"{
          HStack{
            Button("选择已补全"){m.selected=Set(m.shown.filter{!$0["title"].isEmpty}.map(\.id))}
            Button("取消选择"){m.selected=[]}
            Spacer()
            Button("所选加入想买"){m.moveToWish(m.shown.filter{m.selected.contains($0.id)})}.disabled(m.selected.isEmpty)
            Button("确认所选入库"){m.confirm()}.disabled(m.selected.isEmpty).buttonStyle(.borderedProminent)
          }
       }
        ScrollView{
         LazyVGrid(columns:grid && m.page != "pending" ? [GridItem(.adaptive(minimum:158),spacing:12)] : [GridItem(.flexible())],spacing:18){
             if grid && m.page != "pending" {
                ForEach(Array(m.shown.prefix(limit).enumerated()),id:\.element.id){index,b in
                    tile(b).onAppear{
                        if index%5==0{
                            let next=Array(m.shown.dropFirst(index+10).prefix(5))
                            Task{await Images.shared.prefetch(next)}
                        }
                    }
                }
             }else{
                ForEach(m.shown.prefix(limit)){b in line(b)}
             }
             if limit<m.shown.count {
                Color.clear.frame(height:1).onAppear{limit+=120}
             }
         }.padding(.vertical,8).background(ShelfAnchor(memory:memory))
        }
        .scrollBounceBehavior(.always,axes:.vertical)
        .onScrollGeometryChange(for:Bool.self){geometry in
            geometry.contentOffset.y+geometry.contentInsets.top < -48
        } action:{_,pulled in
            if pulled && m.detail==nil && m.page=="library" && m.edit==nil && !pullArmed{
                pullArmed=true
                m.manualSync()
            }
        }
        .onScrollPhaseChange{_,phase in if phase == .idle{pullArmed=false}}
        .overlay{
            if m.shown.isEmpty{ContentUnavailableView(m.loaded ? "没有匹配的图书":"正在读取本地书库",systemImage:"books.vertical").allowsHitTesting(false)}
        }
        .id(m.page+String(grid))
        .onChange(of:m.query){_,_ in limit=240}
        .onChange(of:m.page){_,_ in limit=240;pullArmed=false}
    }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).padding(22)
    #if UI_ACCEPTANCE
    .background(UIMarker(value:"list/\(m.page)/\(m.shown.count)/\(m.shown.first?.id ?? "-")"))
    #endif
 }
 func tile(_ b:Book)->some View{
    Button{m.detail=b.id}label:{
        VStack(alignment:.leading,spacing:5){
            Jacket(title:b.title,sources:b.sources,width:136,status:readingStamp(b))
                .padding(.bottom,5)
            Text(b.title).font(.headline)
            Text(b["author"]).foregroundStyle(.secondary)
            if m.page=="wish"{credits(b)}
            else{Text(b.stock).foregroundStyle(.teal)}
            Text(b["isbn"]).font(.caption).foregroundStyle(.secondary)
        }.lineLimit(1).frame(width:136,alignment:.leading)
    }.buttonStyle(.plain)
 }
 func credits(_ b:Book)->some View{
    VStack(alignment:.leading){Text("译者  "+(b["translator"].isEmpty ? "待核对":b["translator"]));Text("出版社  "+(b["publisher"].isEmpty ? "待核对":b["publisher"]))}.font(.caption)
 }
 func readingStamp(_ b:Book)->String{
    guard (m.page=="library" || (m.page=="trash" && b.previousSection=="library")),states.contains(b["state"]) else{return ""}
    return b["state"]
 }
 func line(_ b:Book)->some View{
    HStack(spacing:12){
        if m.page=="pending"{
            Toggle("选择",isOn:Binding(get:{m.selected.contains(b.id)},set:{yes in if yes{m.selected.insert(b.id)}else{m.selected.remove(b.id)}})).labelsHidden()
        }
        Button{m.detail=b.id}label:{
            HStack(spacing:14){
                Jacket(title:b.title,sources:b.sources,width:46)
                VStack(alignment:.leading,spacing:5){
                    Text(b.title).font(.headline).lineLimit(2)
                    Text(b["isbn"]).font(.caption).foregroundStyle(.secondary)
                }.frame(minWidth:130,maxWidth:.infinity,alignment:.leading)
                VStack(alignment:.leading,spacing:5){
                    Text(b["author"].isEmpty ? "待核对":b["author"])
                    if !b["translator"].isEmpty || m.page=="pending" || m.page=="wish"{
                        Text("译者  "+(b["translator"].isEmpty ? "待核对":b["translator"])).font(.caption).foregroundStyle(.secondary)
                    }
                }.frame(minWidth:90,maxWidth:155,alignment:.leading)
                Text(b["publisher"].isEmpty ? "出版社待核对":b["publisher"])
                    .frame(minWidth:95,maxWidth:178,alignment:.leading)
                if m.page=="library" || m.page=="trash"{
                    Text(b.stock).foregroundStyle(.teal).frame(width:110,alignment:.trailing)
                }
            }.lineLimit(2).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
        if m.page=="pending"{
           VStack{Button("编辑"){m.edit=b};Button("移除"){m.remove(b)}}
        }
    }.frame(maxWidth:.infinity).padding(.horizontal,6)
 }

}
private struct StockBadge:View{
    let book:Book
    @Environment(\.colorScheme) private var scheme
    var body:some View{
        let count=book.count
        let available=count>0
        let dark=scheme == .dark
        let sets=book.volumes>1 && available && count % book.volumes==0
        let unit=sets ? "套" : book.volumes>1 ? "册":"本"
        let number=sets ? count/book.volumes:count
        let former=count==0 && book.trades.contains{["买入","受赠"].contains($0["kind"] as? String ?? "") && ($0["count"] as? Int ?? 0)>0}
        let note=sets ? "共 \(count) 册" : former ? "曾经拥有" : count<0 ? "请核对记录" : ""
        let deep=available ? Color(red:0.02,green:0.32,blue:0.33):Color(red:0.53,green:0.26,blue:0.06)
        let pale=available ? Color(red:0.59,green:0.95,blue:0.86):Color(red:1,green:0.83,blue:0.56)
        HStack(spacing:10){
            Image(systemName:"books.vertical.fill").font(.title2)
                .foregroundStyle(dark ? deep:pale)
            VStack(spacing:1){
                HStack(alignment:.firstTextBaseline,spacing:6){
                    Text("现存")
                    Text(String(number)).font(.system(size:29,weight:.bold,design:.rounded)).monospacedDigit()
                    Text(unit)
                }.font(.system(size:14,weight:.semibold))
                if !note.isEmpty{Text(note).font(.callout.weight(.medium))}
            }
        }
        .foregroundStyle(dark ? deep:Color.white)
        .padding(.horizontal,15).padding(.vertical,7)
        .background(dark ? pale:deep,in:RoundedRectangle(cornerRadius:13,style:.continuous))
        .fixedSize()
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("现存 \(number) \(unit) "+note)
    }
}

struct Details:View{
 @Environment(\.colorScheme) private var appearance
 private static let mark:NSImage? = {
    guard let file=Bundle.main.url(forResource:"douban",withExtension:"png"),
          let source=NSImage(contentsOf:file)?.cgImage(forProposedRect:nil,context:nil,hints:nil),
          let space=CGColorSpace(name:CGColorSpace.sRGB),
          let context=CGContext(data:nil,width:source.width,height:source.height,bitsPerComponent:8,
             bytesPerRow:4*source.width,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
          let bytes=context.data?.assumingMemoryBound(to:UInt8.self) else{return nil}
    context.draw(source,in:CGRect(x:0,y:0,width:source.width,height:source.height))
    // Convert the indexed PNG to an alpha template against its original matte.
    for i in stride(from:0,to:source.width*source.height*4,by:4){
        let distance=max(237-Int(bytes[i]),244-Int(bytes[i+1]),237-Int(bytes[i+2]))
        bytes[i+3]=UInt8(Int(bytes[i+3])*min(110,max(0,distance))/110)
        bytes[i]=0
        bytes[i+1]=0
        bytes[i+2]=0
    }
    guard let mask=context.makeImage() else{return nil}
    let image=NSImage(cgImage:mask,size:.zero)
    image.isTemplate=true
    return image
 }()
 @Environment(Model.self) var m
 let book:Book
 var body:some View{
    VStack(spacing:0){
        HStack{
            Button{m.detail=nil}label:{Label("返回",systemImage:"chevron.left")}
            Spacer()
            if m.page=="pending"{Button("加入想买"){m.moveToWish([book])}}
            if m.page=="pending" || m.page=="wish"{Button("确认入库"){m.edit=m.addCopy(book)}}
            Button(m.page=="trash" ? "恢复":"移至回收站"){m.remove(book)}
            if m.page != "trash"{Button("编辑"){m.edit=book}.buttonStyle(.borderedProminent).keyboardShortcut("e")}
        }.padding(.horizontal,28).padding(.vertical,16)
        Divider()
        ScrollView{
          VStack(alignment:.leading,spacing:18){
        HStack(spacing:12){
            Text(book.title).font(.title.bold()).lineLimit(2).multilineTextAlignment(.leading).help(book.title)
            Spacer(minLength:0)
            if m.page=="library"{StockBadge(book:book)}
        }
        HStack(alignment:.top,spacing:36){
            Jacket(title:book.title,sources:book.sources,width:185,status:m.page=="library" && states.contains(book["state"]) ? book["state"]:"")
            VStack(alignment:.leading,spacing:10){
                ForEach(columns,id:\.0){k,label in field(label,book[k])}
                if let url=doubanSubject(book["douban"]),let image=Self.mark{
                    Link(destination:url){
                        Image(nsImage:image).renderingMode(.template).resizable().scaledToFit().frame(width:82,height:16)
                            .foregroundStyle(appearance == .dark ? Color(red:0.46,green:0.86,blue:0.76):Color(red:0.07,green:0.46,blue:0.36))
                            .padding(.vertical,4).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("在豆瓣读书打开"+book.title).help("打开豆瓣读书").padding(.leading,84)
                }
                if book.volumes>1{field("分册","每套 \(book.volumes) 册")}
                if !book["included"].isEmpty{field("附带书",book["included"])}
            }
        }.padding(.top,12)
        if !book["category"].isEmpty || !book["tags"].isEmpty{Text(book["category"]+"   "+book["tags"]).foregroundStyle(.secondary)}
        if !book["description"].trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{Text("说明").font(.headline);Text(book["description"]).textSelection(.enabled)}
        if !book.trades.isEmpty{
            HStack{
                Text("流转记录").font(.title3.bold())
                Spacer()
                Text("\(book.trades.count) 笔").foregroundStyle(.secondary)
            }
            VStack(spacing:0){
                tradeRow("日期","类型","数量","","",header:true)
                ForEach(book.trades.indices.reversed(),id:\.self){i in
                    Divider()
                    let t=book.trades[i]
                    let n=t["count"] as? Int ?? 0
                    let amount=book.volumes>1 && n%book.volumes==0 ? "\(n/book.volumes) 套 · \(n) 册":"\(n) 册"
                    tradeRow(t["date"] as? String ?? "",t["kind"] as? String ?? "",amount,t["platform"] as? String ?? "",t["party"] as? String ?? "")
                }
            }.background(.quaternary.opacity(0.35),in:RoundedRectangle(cornerRadius:10))
        }
      }.padding(28).frame(maxWidth:920)
      #if UI_ACCEPTANCE
      .background(UIMarker(value:"book/"+book.title))
      #endif
        }
    }
 }
 func tradeRow(_ date:String,_ kind:String,_ amount:String,_ platform:String,_ party:String,header:Bool=false)->some View{
    let tint:Color=header ? .secondary:([ "买入","受赠"].contains(kind) ? .teal:.orange)
    return HStack(alignment:.center,spacing:12){
        Text(date.isEmpty ? "—":date).monospacedDigit().frame(width:100,alignment:.leading)
        Text(kind).fontWeight(.semibold).foregroundStyle(tint).frame(width:56,alignment:.leading)
        Text(amount).monospacedDigit().frame(width:112,alignment:.leading)
        if header{Text("补充信息").frame(maxWidth:.infinity,alignment:.leading)}
        else if let attr=tradeAttribute(kind){
            let value=attr.key=="platform" ? platform:party
            Text(attr.label).foregroundStyle(.secondary)
            Text(value.isEmpty ? "—":value).frame(maxWidth:.infinity,alignment:.leading)
        }else{Spacer()}
    }.font(header ? .caption.bold():.body).foregroundStyle(header ? Color.secondary:Color.primary)
     .padding(.horizontal,16).padding(.vertical,header ? 10:14)
 }
 func field(_ label:String,_ value:String)->some View{
    HStack(alignment:.firstTextBaseline,spacing:8){
        Text(label+":").foregroundStyle(.secondary).frame(width:76,alignment:.trailing)
        Text(value.isEmpty ? "待核对":value).multilineTextAlignment(.leading)
            .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
    }
      .contextMenu{
        if !value.isEmpty {Button("复制"+label){NSPasteboard.general.clearContents();NSPasteboard.general.setString(value,forType:.string)}}
      }
 }
}

private struct WhaleAppearance:ViewModifier {
    let mode:String
    func body(content:Content)->some View {
        content.onChange(of:mode,initial:true){_,value in
            switch value {
            case "深色": NSApp.appearance=NSAppearance(named:.darkAqua)
            case "浅色": NSApp.appearance=NSAppearance(named:.aqua)
            default: NSApp.appearance=nil
            }
        }
    }
}

struct ExpandedAnswer:View {
    let text:String
    var body:some View {
        Text(text).fixedSize(horizontal:false,vertical:true)
            .frame(maxWidth:.infinity,alignment:.leading).hidden()
            .frame(maxHeight:160,alignment:.top).fixedSize(horizontal:false,vertical:true)
            .overlay(alignment:.topLeading){
                ScrollView{Text(text).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}
                    .scrollBounceBehavior(.basedOnSize)
            }
    }
}
