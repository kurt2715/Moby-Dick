package local.mobydick.lab

import android.app.Activity
import android.database.sqlite.SQLiteDatabase
import android.os.Bundle
import android.view.inputmethod.EditorInfo
import android.widget.*
import java.util.concurrent.Executors
import java.time.Year

class Shelf : Activity() {
    private val worker = Executors.newSingleThreadExecutor()
    @Volatile private var generation = 0
    private val db = lazy {
        SQLiteDatabase.create(null).apply {
            for (file in listOf("schema","seed","bench"))
                sql(file).split(";").filter { it.isNotBlank() }.forEach { execSQL(it) }
        }
    }
    private fun sql(name:String) = assets.open("$name.sql").bufferedReader().use { it.readText() }
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        title = "白鲸 · Moby Dick"
        val input = EditText(this).apply {
            setSingleLine()
            hint = "搜索书名、作者或 ISBN"
            imeOptions = EditorInfo.IME_ACTION_SEARCH
        }
        val status = TextView(this)
        val results = ListView(this)
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(32,24,32,24)
            addView(input)
            addView(status)
            addView(results)
        })
        fun search(q:String, submitted:Boolean) {
            val id = ++generation
            worker.execute {
                if (id != generation) return@execute
                val rows = ArrayList<String>()
                var mode = ""
                db.value.rawQuery(sql("search"), arrayOf(q,Year.now().toString())).use { cursor ->
                    while (cursor.moveToNext()) {
                        mode = cursor.getString(0)
                        if (!cursor.isNull(1)) rows.add(cursor.getString(2)+" · "+cursor.getString(3))
                    }
                }
                runOnUiThread {
                    if (id != generation) return@runOnUiThread
                    status.text = "万册实验库 · 最多 80 条 · " + when(mode) {
                        "enhance" -> if(submitted) "Gemini 尚未连接" else "提交以识别复杂查询"
                        "filter" -> "本地条件查询"
                        else -> "本地搜索"
                    }
                    results.adapter = ArrayAdapter(this,android.R.layout.simple_list_item_1,rows)
                }
            }
        }
        input.addTextChangedListener(object:android.text.TextWatcher{
            override fun afterTextChanged(s:android.text.Editable?) = search(s.toString(),false)
            override fun beforeTextChanged(s:CharSequence?,a:Int,b:Int,c:Int) {}
            override fun onTextChanged(s:CharSequence?,a:Int,b:Int,c:Int) {}
        })
        input.setOnEditorActionListener { _,_,_ -> search(input.text.toString(),true); true }
        search("",false)
    }
    override fun onDestroy() {
        generation++
        worker.execute { if (db.isInitialized()) db.value.close() }
        worker.shutdown()
        super.onDestroy()
    }
}
