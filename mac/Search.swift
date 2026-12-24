import Foundation

struct SearchPlan:Sendable {
    let q:String, isbn:String?, date:String, platform:String, action:String, keywords:String
    let unread:Bool
    let related:[String]
    static func subject(_ text:String)->String{
        var term=text
        for word in ["请帮我","帮我","列出","查找","查询","所有","哪些","我有","关于","推荐","一下","的书籍","的书","？","?"]{
            term=term.replacingOccurrences(of:word,with:"")
        }
        return term.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    init(_ input:String){
        let simple=input.applyingTransform(StringTransform("Traditional-Simplified"),reverse:false) ?? input
        let text=simple.lowercased()
        q=text
        related=Self.subject(text)=="工具书" ? ["工具书","词典","辞典","字典","百科全书","年鉴","图鉴","辞海","手册","词汇表"] : []
        isbn=isbn13(text)
        var rest=text
        unread=rest.contains("未读") || rest.contains("没读")
        for token in ["未读","还没读","没读"]{rest=rest.replacingOccurrences(of:token,with:"")}
        var year=""
        for (term,offset) in [("今年",0),("去年",1),("前年",2)] where rest.contains(term){
            year=String(Calendar.current.component(.year,from:Date())-offset)
            rest=rest.replacingOccurrences(of:term,with:"")
        }
        date=year
        platform=["京东","当当","淘宝","多抓鱼"].first{rest.contains($0)} ?? ""
        action=["受赠","赠出","卖出","买"].first{rest.contains($0)} ?? ""
        for token in [platform,"购买",action] where !token.isEmpty{rest=rest.replacingOccurrences(of:token,with:"")}
        if rest != text{
            for t in ["图书","的","书","我","在","了"]{rest=rest.replacingOccurrences(of:t,with:"")}
        }
        keywords=rest
    }
    func test(_ b:Book)->Bool{
        if q.isEmpty{return true}
        if let isbn{let code=b["isbn"];return code==isbn || (code.count != 13 && isbn13(code)==isbn)}
        if b.aliases.range(of:q,options:.literal) != nil{return true}
        if !related.isEmpty && related.contains(where:{b.title.contains($0)||b["category"].contains($0)||b["tags"].contains($0)}){return true}
        if keywords==q{return false}
        if unread && !["","未读"].contains(b["state"]){return false}
        if !date.isEmpty || !platform.isEmpty || !action.isEmpty{
          guard b.trades.contains(where:{r in
            let str=r["date"] as? String ?? "",site=r["platform"] as? String ?? "",kind=r["kind"] as? String ?? ""
            return str.hasPrefix(date) && (platform.isEmpty || site.contains(platform)) && kind.hasPrefix(action)
          }) else{return false}
        }
        return keywords.isEmpty || b.aliases.range(of:keywords,options:.literal) != nil
    }
}
