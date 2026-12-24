package local.mobydick.app

import android.database.sqlite.SQLiteDatabase
import java.time.LocalDate

// Derived data only. Maintain both indexes in the same transaction as a save,
// a conflict resolution or a remote update. No account or sync state is copied.
internal fun SQLiteDatabase.ensureCatalog():Boolean {
 if(!runCatching{rawQuery("select json_extract('{}','$.status')",null).use{it.moveToFirst()}}.getOrDefault(false))return false
 val fields="""json_extract(body,'$.status'),json_extract(body,'$.state'),
     cast(json_extract(body,'$.volumes') as integer),json_extract(body,'$.isbn'),
     coalesce((select sum(cast(json_extract(t.value,'$.count') as integer)*
       case when json_extract(t.value,'$.kind') in ('买入','受赠') then 1 else -1 end)
       from json_each(body,'$.trades') t),0)"""
 val flow="""json_extract(t.value,'$.date'),json_extract(t.value,'$.kind'),json_extract(t.value,'$.platform')"""
 beginTransaction()
 try{
  if(!rawQuery("select 1 from sqlite_master where type='table' and name='catalog_v1'",null).use{it.moveToFirst()}){
   execSQL("create table catalog_v1(id text primary key,status text,state text,volumes integer,isbn text,stock integer) without rowid")
   execSQL("create table flows_v1(book text,date text,kind text,platform text)")
   execSQL("insert into catalog_v1 select id,$fields from books")
   execSQL("insert into flows_v1 select b.id,$flow from books b,json_each(b.body,'$.trades') t")
   execSQL("create index by_scope_v1 on catalog_v1(status,state)")
   execSQL("create index by_flow_v1 on flows_v1(book)")
   execSQL("create index by_isbn_v1 on catalog_v1(isbn)")
   val clear="delete from catalog_v1 where id=old.id;delete from flows_v1 where book=old.id;"
   val add="""insert into catalog_v1 select new.id,${fields.replace("body","new.body")};
     insert into flows_v1 select new.id,$flow from json_each(new.body,'$.trades') t;"""
   execSQL("create trigger catalog_add_v1 after insert on books begin $add end")
   execSQL("create trigger catalog_edit_v1 after update of body on books begin $clear $add end")
   execSQL("create trigger catalog_delete_v1 after delete on books begin $clear end")
  }
  setTransactionSuccessful()
 }finally{endTransaction()}
 return true
}

internal data class CatalogQuery(val condition:String,val args:Array<String>)

internal fun catalogQuery(status:String,selected:String,term:String,result:SmartResult?,related:List<String>):CatalogQuery{
 val args=mutableListOf(status)
 val clauses=mutableListOf("status=?")
 when(selected){
  "全部"->Unit
  "现存"->clauses.add("stock>0")
  "曾经拥有"->clauses.add("stock=0")
  "多册"->clauses.add("volumes>1")
  else->{clauses.add("state=?");args.add(selected)}
 }
 fun words(values:List<String>){
  clauses.add(values.joinToString(" OR ","(",")"){"instr(search,?)>0"})
  args.addAll(values)
 }
 when{
  result!=null && result.ids.isNotEmpty()->{
   clauses.add(result.ids.joinToString(",","id in (",")"){"?"})
   args.addAll(result.ids)
  }
  result!=null && result.words.isNotEmpty()->words(result.words)
  result!=null->clauses.add("0")
  related.isNotEmpty()->words(related)
  term.isBlank()->Unit
  else->{
   val trades=listOf("京东","淘宝","当当","去年","今年","买","受赠","卖出","赠出").filter{it in term}
   val unread="未读" in term || "没读" in term
   if(!unread && trades.isEmpty())words(listOf(isbn(term)?:term))
   else{
    // Keep a literal title match even when the title contains words like 买.
    val semantic=mutableListOf<String>()
    args.add(term)
    var rest=term
    if(unread){
     semantic.add("coalesce(nullif(state,''),'未读')='未读'")
     rest=rest.replace(Regex("未读|还?没读(过)?"),"")
    }
    if(trades.isNotEmpty()){
     val match=trades.map{t->
      rest=rest.replace(t,"")
      when(t){
       "今年","去年"->{args.add((LocalDate.now().year-if(t=="去年")1 else 0).toString());"substr(date,1,4)=?"}
       "买","受赠","卖出","赠出"->{args.add(t);"instr(kind,?)>0"}
       else->{args.add(t);"instr(platform,?)>0"}
      }
     }
     semantic.add("id in (select book from flows_v1 where "+match.joinToString(" and ")+")")
    }
    rest=rest.replace(Regex("[的在我了书购 ]"),"")
    if(rest.isNotBlank()){semantic.add("instr(search,?)>0");args.add(rest)}
    clauses.add("(instr(search,?)>0 or ("+semantic.joinToString(" and ")+"))")
   }
  }
 }
 return CatalogQuery(clauses.joinToString(" and "),args.toTypedArray())
}
