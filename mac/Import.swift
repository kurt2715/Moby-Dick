import SwiftUI
import Vision
import UniformTypeIdentifiers

extension Model{
 func importImage(_ kind:String){
    let panel=NSOpenPanel()
    panel.allowedContentTypes=[.image]
    guard panel.runModal() == .OK,let url=panel.url else{return}
    info="正在识别…"
    Task{
      do{
        let image=try await Task.detached{try jpeg(Data(contentsOf:url),size:1600)}.value
        if kind=="barcode" {
            let code=try await Task.detached{
                let scan=VNDetectBarcodesRequest()
                scan.symbologies=[.ean13,.qr]
                try VNImageRequestHandler(data:image).perform([scan])
                let text=(scan.results ?? []).compactMap(\.payloadStringValue).joined(separator:" ")
                let candidates=text.components(separatedBy:CharacterSet.decimalDigits.inverted)
                guard let isbn=candidates.compactMap(isbn13).first else{throw Failure("未找到 ISBN 条码")}
                return isbn
            }.value
            scan(code)
            return
        }
        let fields=try await snapshot.service.request("recognize",["kind":kind,"base64":image.base64EncodedString()])
        if let isbn=fields["isbn"] as? String,let code=isbn13(isbn),snapshot.all.contains(where:{isbn13($0["isbn"])==code && $0["status"] != "trash"}){
            scan(code);return
        }
        var b=Book("pending")
        for key in ["title","author","translator","publisher","published","country","isbn"]{b[key]=fields[key] as? String ?? ""}
        if kind=="cover"{try b.attach(image,"本地上传")}
        b.raw["entered"]=nowMS()
        edit=b
        info="请先核对图片识别结果，再保存至待确认"
      }catch{info="识别失败";self.error=error.localizedDescription}
    }
 }
}
struct BatchEdit:View{
 @Environment(Model.self) var m
 @Environment(\.dismiss) var close
 @State var state=""
 @State var category=""
 @State var tag=""
 @State var preview=false
 @State var query=""
 @State var message=""
 @State var working=false
 var books:[Book]{m.shown.filter{m.selected.contains($0.id)}}
 var changes:[Book]{
    books.map{old in
        var b=old
        if !state.isEmpty{b["state"]=state}
        if !category.isEmpty{b["category"]=category}
        if !tag.isEmpty && !b["tags"].components(separatedBy:"、").contains(tag){b["tags"]=[b["tags"],tag].filter{!$0.isEmpty}.joined(separator:"、")}
        return b
    }
 }
 var body:some View{
    VStack(alignment:.leading,spacing:12){
        Text("批量编辑 · \(books.count) 本").font(.title2.bold())
        if !preview{
            HStack{
                TextField("例如：改为已读并增加历史标签",text:$query)
                Button("AI 生成建议"){suggest()}.disabled(query.isEmpty || working)
            }
            if !message.isEmpty{Text(message).foregroundStyle(.secondary)}
            Picker("阅读状态",selection:$state){Text("不变").tag("");ForEach(states,id:\.self){Text($0)}}
            TextField("修改分类，留空不变",text:$category)
            TextField("追加标签，留空不变",text:$tag)
        }
        List(preview ? changes:books){b in
            HStack{Text(b.title);Spacer();Text([b["state"],b["category"],b["tags"]].joined(separator:"  ")).foregroundStyle(.secondary)}
        }
        HStack{
            Button("取消"){close()}
            Spacer()
            if preview{
                Button("返回修改"){preview=false}
                Button("确认应用"){m.commit(changes){m.batch=false;m.selected=[];m.selecting=false}}.buttonStyle(.borderedProminent)
            }else{
                Button("预览修改"){preview=true}.disabled(working || (tag.isEmpty && state.isEmpty && category.isEmpty))
            }
        }
    }.padding(20).frame(width:620,height:540)
 }
 func suggest(){
    working=true
    Task{
      defer{working=false}
      do{
        let result=try await m.snapshot.service.request("ai",["task":"enrich","query":"仅对选中书目统一修改，按用户要求返回 suggestion，未指定字段必须为空。"+query,"books":books.prefix(30).map(\.aiInfo)])
        let fields=result["suggestion"] as? Row ?? [:]
        state=states.first(where:{query.contains($0)}) ?? ""
        category=fields["category"] as? String ?? ""
        tag=fields["tags"] as? String ?? ""
        message="仅发送前 30 条书目信息。请检查以下修改，预览后方可应用。"
      }catch{message=error.localizedDescription}
    }
 }
}
