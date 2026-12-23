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
