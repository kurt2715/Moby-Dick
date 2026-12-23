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
          let cg=CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceShouldCacheImmediately:true,kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:size,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else{return nil}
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
private final class CachedJackets:@unchecked Sendable {
    let cache=NSCache<NSString,NSImage>()
    init(){cache.countLimit=24;cache.totalCostLimit=7*1024*1024}
    func get(_ source:String,_ size:Int)->NSImage?{cache.object(forKey:"\(source)-\(size)" as NSString)}
}
actor Images {
    static let shared=Images()
    private var api=Service()
    private nonisolated let memory=CachedJackets()
    nonisolated func cached(_ sources:[String],size:Int)->NSImage?{
        guard let source=sources.first(where:{!$0.isEmpty}),source.utf8.count<=512 else{return nil}
        return memory.get(source,size)
    }
    func prefetch(_ books:[Book])async{
        for book in books{
            if Task.isCancelled{return}
            guard let file=coverFile(book["coverKey"]),FileManager.default.fileExists(atPath:file.path) else{continue}
            _=await load(["cover:"+book["coverKey"]],size:300)
        }
    }
    func load(_ sources:[String],size:Int) async -> NSImage? {
        let base=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("MobyDick")
        for ref in sources where !ref.isEmpty {
            if Task.isCancelled{return nil}
            let localCover=ref.hasPrefix("cover:")
            let key="\(ref.utf8.count>512 ? digest(ref) : ref)-\(size)" as NSString
            if let img=memory.cache.object(forKey:key){return img}
            let file=localCover ? base : base.appendingPathComponent(digest(ref))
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
            if let bytes,let img=thumb(bytes,size){memory.cache.setObject(img,forKey:key,cost:size*size*3);return img}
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
    init(title:String,sources:[String],width:CGFloat=120,status:String=""){
        self.title=title;self.sources=sources;self.width=width;self.status=status
        _image=State(initialValue:Images.shared.cached(sources,size:width>160 ? 650:300))
    }
    var body:some View {
        ZStack {
            if let image {Image(nsImage:image).resizable().scaledToFit().background(.black)}
            else {
                LinearGradient(colors:[.indigo,.teal],startPoint:.topLeading,endPoint:.bottomTrailing)
                Text(title).font(.system(size:max(10,width/7),weight:.medium,design:.serif)).foregroundStyle(.white).multilineTextAlignment(.center).padding(7)}
        }
        .frame(width:width,height:width*1.44).clipShape(RoundedRectangle(cornerRadius:5))
        .overlay(alignment:.topTrailing){
            if !status.isEmpty{
                if width<160 {
                    CompactSeal(state:status).offset(x:5,y:-6)
                }else{WhaleSeal(state:status).offset(x:13,y:-14)}
            }
        }
        .task(id:sources){if let cached=Images.shared.cached(sources,size:width>160 ? 650:300){if image !== cached{image=cached};return};image=nil;let loaded=await Images.shared.load(sources,size:width>160 ? 650 : 300);if !Task.isCancelled{image=loaded}}
    }
}

extension Images {
    func configure(_ service:Service){api=service}
}

// Vector artwork preserves a crisp outline over book jackets at every backing scale.
@MainActor private struct CompactSeal:View{
    let state:String
    private static var cache=[String:NSImage]()
    private var artwork:NSImage{
        if let existing=Self.cache[state]{return existing}
        let renderer=ImageRenderer(content:WhaleSeal(state:state).padding(8))
        renderer.scale=2
        let image=renderer.nsImage ?? NSImage()
        Self.cache[state]=image
        return image
    }
    var body:some View{
        Image(nsImage:artwork).resizable().scaledToFit().frame(width:70,height:70)
            .accessibilityLabel("阅读状态，"+state)
    }
}
private struct WhaleSeal:View{
    let state:String
    var ink:Color{
        switch state{
        case "在读":return Color(red:0,green:0.40,blue:0.43)
        case "已读":return Color(red:0.66,green:0.23,blue:0.14)
        default:return Color(red:0.18,green:0.33,blue:0.46)
        }
    }
    var symbol:String{
        switch state{
        case "在读":return "book.fill"
        case "已读":return "star.fill"
        default:return "zzz"
        }
    }
    var body:some View{
        VStack(spacing:-2){
            ZStack(alignment:.top){
                Canvas{ctx,size in
                    ctx.scaleBy(x:size.width/72,y:size.height/50)
                    let navy=Color(red:0.06,green:0.19,blue:0.27)
                    var whale=Path()
                    whale.move(to:CGPoint(x:5,y:33))
                    whale.addQuadCurve(to:CGPoint(x:21,y:19),control:CGPoint(x:5,y:19))
                    whale.addCurve(to:CGPoint(x:52,y:32),control1:CGPoint(x:38,y:17),control2:CGPoint(x:41,y:33))
                    for (x,y,a,b) in [(58,27,57,32),(49,18,50,27),(60,23,57,17),(70,17,63,16),(62,28,70,25)]{
                        whale.addQuadCurve(to:CGPoint(x:x,y:y),control:CGPoint(x:a,y:b))
                    }
                    whale.addCurve(to:CGPoint(x:28,y:48),control1:CGPoint(x:61,y:42),control2:CGPoint(x:44,y:49))
                    whale.addQuadCurve(to:CGPoint(x:5,y:33),control:CGPoint(x:5,y:48))
                    whale.closeSubpath()
                    ctx.stroke(whale,with:.color(.white.opacity(0.9)),style:StrokeStyle(lineWidth:4,lineJoin:.round))
                    ctx.fill(whale,with:.color(.white.opacity(0.87)))
                    var wave=Path()
                    wave.move(to:CGPoint(x:9,y:39))
                    wave.addQuadCurve(to:CGPoint(x:55,y:38),control:CGPoint(x:30,y:49))
                    wave.addQuadCurve(to:CGPoint(x:9,y:39),control:CGPoint(x:29,y:56))
                    ctx.fill(wave,with:.color(.cyan.opacity(0.36)))
                    ctx.stroke(whale,with:.color(navy),style:StrokeStyle(lineWidth:1.8,lineJoin:.round))
                    var face=Path()
                    face.move(to:CGPoint(x:7,y:35))
                    face.addQuadCurve(to:CGPoint(x:16,y:35),control:CGPoint(x:11,y:39))
                    if state=="在读"{
                        ctx.fill(Path(ellipseIn:CGRect(x:18,y:28,width:5,height:5)),with:.color(navy))
                        ctx.fill(Path(ellipseIn:CGRect(x:20,y:29,width:1.7,height:1.7)),with:.color(.white))
                    }else{
                        face.move(to:CGPoint(x:18,y:31))
                        face.addQuadCurve(to:CGPoint(x:24,y:31),control:CGPoint(x:21,y:state=="已读" ? 26:35))
                    }
                    ctx.stroke(face,with:.color(navy),style:StrokeStyle(lineWidth:1.8,lineCap:.round))
                    ctx.fill(Path(ellipseIn:CGRect(x:21,y:34,width:7,height:3.5)),with:.color(.pink.opacity(0.58)))
                }.frame(width:86,height:60)
                Image(systemName:symbol).font(.system(size:13,weight:.black)).foregroundStyle(ink)
                    .padding(4).background(.white.opacity(0.88),in:Capsule()).offset(x:-13,y:1)
            }
            Text(state).font(.system(size:17,weight:.heavy,design:.rounded)).tracking(1)
                .foregroundStyle(ink).padding(.horizontal,10).padding(.vertical,2)
                .background(.white.opacity(0.88),in:Capsule())
                .overlay(Capsule().strokeBorder(ink,lineWidth:1.6))
        }.rotationEffect(.degrees(-9)).accessibilityElement(children:.ignore).accessibilityLabel("阅读状态，"+state)
    }
}
