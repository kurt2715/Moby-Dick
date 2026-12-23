import Foundation

struct SearchPlan:Sendable {
    let q:String, isbn:String?, date:String, platform:String, action:String, keywords:String
    let unread:Bool
    init(_ input:String){
        let simple=input.applyingTransform(StringTransform("Traditional-Simplified"),reverse:false) ?? input
        let text=simple.lowercased()
        q=text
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
