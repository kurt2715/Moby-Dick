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
                    CompactSeal(state:status).offset(x:4,y:-5)
                }else{CompactSeal(state:status,size:74).offset(x:7,y:-8)}
            }
        }
        .task(id:sources){if let cached=Images.shared.cached(sources,size:width>160 ? 650:300){if image !== cached{image=cached};return};image=nil;let loaded=await Images.shared.load(sources,size:width>160 ? 650 : 300);if !Task.isCancelled{image=loaded}}
    }
}

extension Images {
    func configure(_ service:Service){api=service}
}

// The web reading stamp, drawn at the current screen scale for both appearances.
@MainActor private struct CompactSeal:View {
    let state:String
    var size:CGFloat=54
    @Environment(\.colorScheme) private var scheme
    private static var cache=[String:NSImage]()
    private var artwork:NSImage {
        let key=state+String(describing:size)+(scheme == .dark ? "d":"l")
        if let existing=Self.cache[key]{return existing}
        let renderer=ImageRenderer(content:ReadingStamp(state:state,size:size).padding(3).environment(\.colorScheme,scheme))
        renderer.scale=2
        let image=renderer.nsImage ?? NSImage()
        Self.cache[key]=image
        return image
    }
    var body:some View{
        Image(nsImage:artwork).resizable().scaledToFit().frame(width:size+6,height:size+6).accessibilityLabel("阅读状态，"+state)
    }
}
private struct ReadingStamp:View {
    let state:String
    var size:CGFloat=74
    @Environment(\.colorScheme) private var scheme
    var body:some View{
        let dark=scheme == .dark
        let rgb:Int = switch state {
            case "已读": dark ? 0xff9da8 : 0xa3293a
            case "在读": dark ? 0x89e3c3 : 0x176452
            default: dark ? 0x9fd2ff : 0x245b89
        }
        let ink=Color(red:Double(rgb>>16)/255,green:Double((rgb>>8)&255)/255,blue:Double(rgb&255)/255)
        let angle:Double=state=="已读" ? -10 : (state=="在读" ? -3 : 5)
        let paper=dark ? Color(red:0.06,green:0.12,blue:0.16) : Color.white
        ZStack {
            Circle().fill(paper.opacity(0.78)).overlay(Circle().fill(ink.opacity(0.08)))
            Circle().strokeBorder(ink.opacity(0.86),style:StrokeStyle(lineWidth:size*0.04,lineCap:.round,dash:[0.1,size*0.083])).padding(size*0.025)
            ForEach([0.112,0.15],id:\.self){inset in
                Circle().stroke(ink.opacity(0.7),lineWidth:size*0.016).padding(size*inset)
            }
            Text(state).font(.custom("Songti SC",size:size*0.32).weight(.heavy)).tracking(size*0.021)
                .foregroundStyle(ink).frame(width:size*1.03,height:size*0.43)
                .background(paper.opacity(0.87))
                .overlay(alignment:.top){Rectangle().fill(ink).frame(height:size*0.025)}
                .overlay(alignment:.bottom){Rectangle().fill(ink).frame(height:size*0.025)}
                .rotationEffect(.degrees(-13))
        }.frame(width:size,height:size).rotationEffect(.degrees(angle))
         .accessibilityElement(children:.ignore).accessibilityLabel("阅读状态，"+state)
    }
}
