import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import CryptoKit

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

func secureURL(_ text:String) -> URL? {
    guard let url=URL(string:text),url.scheme?.lowercased()=="https",url.host != nil else{return nil}
    return url
}
func thumb(_ data:Data,_ size:Int) -> NSImage? {
    guard let src=CGImageSourceCreateWithData(data as CFData,nil),
          let cg=CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:size,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else{return nil}
    return NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height))
}
func jpeg(_ data:Data,size:Int=840) throws -> Data {
    guard data.count<16_000_000,let source=thumb(data,size),let cg=source.cgImage(forProposedRect:nil,context:nil,hints:nil),let bytes=NSBitmapImageRep(cgImage:cg).representation(using:.jpeg,properties:[.compressionFactor:0.78]) else {throw Failure("无法读取图片，请选择小于 16 MB 的有效图片")}
    return bytes
}
func digest(_ text:String)->String { SHA256.hash(data:Data(text.utf8)).map{String(format:"%02x",$0)}.joined() }
func download(_ url:URL) async throws -> Data {
    var r=URLRequest(url:url,timeoutInterval:15)
    if url.host?.hasSuffix(".doubanio.com")==true {r.setValue("https://book.douban.com/",forHTTPHeaderField:"Referer")}
    let (data,response)=try await URLSession.shared.data(for:r)
    guard (response as? HTTPURLResponse)?.statusCode==200 else{throw Failure("下载失败，请稍后重试或上传图片")}
    return data
}
actor Images {
    static let shared=Images()
    private var api=Service()
    private let cache=NSCache<NSString,NSImage>()
    init(){cache.countLimit=65;cache.totalCostLimit=24*1024*1024}
    func load(_ sources:[String],size:Int) async -> NSImage? {
        let base=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("MobyDick")
        for ref in sources where !ref.isEmpty {
            if Task.isCancelled{return nil}
            let id=digest(ref)
            let key="\(id)-\(size)" as NSString
            if let img=cache.object(forKey:key){return img}
            let file=base.appendingPathComponent(id)
            var bytes:Data?
            if ref.hasPrefix("cover:"),let url=coverFile(String(ref.dropFirst(6))){
                bytes=try? Data(contentsOf:url)
                if bytes==nil && api.ready {
                    if let reply=try? await api.request("coverGet",["key":String(ref.dropFirst(6))]),
                       let s=reply["base64"] as? String,let data=Data(base64Encoded:s),data.count<=185000{
                        try? data.write(to:url,options:.atomic)
                        bytes=data
                    }
                }
            }
            else if ref.hasPrefix("data:image"),let comma=ref.firstIndex(of:","){bytes=Data(base64Encoded:String(ref[ref.index(after:comma)...]))}
            else if let local=try? Data(contentsOf:file){bytes=local}
            else if let url=secureURL(ref),let remote=try? await download(url),let compressed=try? jpeg(remote){
                try? FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
                try? compressed.write(to:file,options:.atomic)
                bytes=compressed
            }
            if let bytes,let img=thumb(bytes,size){cache.setObject(img,forKey:key,cost:size*size*3);return img}
        }
        return nil
    }
}
struct Jacket:View {
    let title:String
    let sources:[String]
    var width:CGFloat=120
    var status:String=""
    @State private var image:NSImage?
    var body:some View {
        ZStack {
            LinearGradient(colors:[.indigo,.teal],startPoint:.topLeading,endPoint:.bottomTrailing)
            if let image {Image(nsImage:image).resizable().scaledToFit().background(.black)}
            else {Text(title).font(.system(size:max(10,width/7),weight:.medium,design:.serif)).foregroundStyle(.white).multilineTextAlignment(.center).padding(7)}
        }
        .frame(width:width,height:width*1.44).clipShape(RoundedRectangle(cornerRadius:5)).shadow(color:.black.opacity(0.2),radius:3,y:2)
        .overlay(alignment:.topTrailing){
            if !status.isEmpty{
                VStack(spacing:-2){Image(systemName:"fish.fill");Text(status).font(.caption).bold()}
                    .padding(4).foregroundStyle(status=="已读" ? Color.red:Color.teal).background(.thinMaterial,in:Circle()).rotationEffect(.degrees(10)).offset(x:6,y:-9)
            }
        }
        .task(id:sources){image=nil;let loaded=await Images.shared.load(sources,size:width>160 ? 650 : 300);if !Task.isCancelled{image=loaded}}
    }
}

extension Images {
    func configure(_ service:Service){api=service}
}
