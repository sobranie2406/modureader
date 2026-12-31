package com.modu.ink

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.graphics.*
import android.graphics.drawable.BitmapDrawable
import android.util.Base64
import android.net.Uri
import android.os.*
import android.view.*
import android.webkit.*
import android.widget.*
import com.modu.reader.EinkRefresh
import java.io.File
import java.util.concurrent.Executors
import org.json.JSONArray
import org.json.JSONObject

class MainActivity : Activity() {
    private val prefs by lazy { getSharedPreferences("library", MODE_PRIVATE) }
    private val books by lazy { File(filesDir, "books").apply { mkdirs() } }
    private val font by lazy { File(filesDir, "font") }
    private val refresh by lazy { EinkRefresh(this) }
    private val ocr by lazy { Ocr(filesDir) }
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var web: WebView? = null
    private var book: Book? = null
    private var toc = JSONArray()
    private var position = JSONObject()
    private var selection: JSONObject? = null
    private lateinit var footer: TextView
    private var turns = 0
    private val fullRefresh = Runnable {
        if (web != null && hasWindowFocus() && !isFinishing && !isDestroyed && prefs.getInt("interval", 10) > 0) {
            turns = 0
            refresh.request()
        }
    }
    private var currentTab = 0
    private var query = ""
    private val speech by lazy { Narrator(this, ::js, ::message) }
    @Volatile private var generation = 0
    private var ocrNext = false
    private val page get() = position.optJSONObject("pdfRegion")?.optInt("page")
        ?: (position.optInt("currentChapter", 1) - 1)
    private val id get() = book!!.id

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val root = findViewById<View>(android.R.id.content)
        root.setOnApplyWindowInsetsListener { v, i ->
            v.setPadding(i.systemWindowInsetLeft, i.systemWindowInsetTop,
                i.systemWindowInsetRight, i.systemWindowInsetBottom)
            i
        }
        home()
        if (savedInstanceState == null) accept(intent)
        else savedInstanceState.getString("book")?.let { name ->
            library().find { it.id == name }?.let(::open)
        }
    }

    override fun onSaveInstanceState(out: Bundle) {
        out.putString("book", book?.id)
        super.onSaveInstanceState(out)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        accept(intent)
    }

    private fun accept(intent: Intent) {
        if (intent.action == Intent.ACTION_VIEW) intent.data?.let { uri ->
            if (uri.scheme == "content" && checkCallingOrSelfUriPermission(uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION) == android.content.pm.PackageManager.PERMISSION_GRANTED)
                import(listOf(uri), 1)
            else message("请从书架选择要导入的文件")
        }
    }

    private fun message(text: String) = Toast.makeText(this, text, Toast.LENGTH_SHORT).show()
    private fun dp(n: Int) = (n * resources.displayMetrics.density).toInt()
    private fun column() = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
    private fun label(text: String, size: Int = 17) = TextView(this).apply {
        this.text = text
        textSize = size.toFloat()
        setTextColor(Color.BLACK)
        setBackgroundColor(Color.WHITE)
        gravity = Gravity.CENTER_VERTICAL
        setPadding(dp(12), dp(10), dp(12), dp(10))
    }
    private fun button(text: String, click: () -> Unit) = label(text).apply {
        gravity = Gravity.CENTER
        minHeight = dp(48)
        setOnClickListener { click() }
    }
    private fun row(vararg items: Pair<String, () -> Unit>) = LinearLayout(this).apply {
        items.forEach { (title, action) -> addView(button(title, action), LinearLayout.LayoutParams(0,-2,1f)) }
    }
    private fun LinearLayout.fill(view: View) = addView(view, LinearLayout.LayoutParams(-1,0,1f))
    private fun options(title: String, items: List<Pair<String, () -> Unit>>) {
        if (items.isEmpty()) return message("暂无内容")
        AlertDialog.Builder(this).setTitle(title)
            .setItems(items.map { it.first }.toTypedArray()) { _, i -> items[i].second() }
            .setNegativeButton("取消", null).show()
    }
    private fun input(title: String, value: String = "", save: (String) -> Unit) {
        val edit = EditText(this).apply { setText(value) }
        AlertDialog.Builder(this).setTitle(title).setView(edit)
            .setPositiveButton("确定") { _, _ -> save(edit.text.toString().trim()) }
            .setNegativeButton("取消", null).show()
    }
    private fun library() = books.listFiles().orEmpty().mapNotNull { file ->
        val title = prefs.getString("name:" + file.nameWithoutExtension, null)
        if (title == null || file.extension == "tmp") null else Book(file, title)
    }
    private fun home(tab: Int = currentTab) {
        leave()
        currentTab = tab
        val root = column()
        val list = ListView(this).apply {
            divider = android.graphics.drawable.ColorDrawable(Color.BLACK)
            dividerHeight = 1
            isVerticalFadingEdgeEnabled = false
            overScrollMode = View.OVER_SCROLL_NEVER
            setSelector(android.graphics.drawable.ColorDrawable(Color.TRANSPARENT))
        }
        val actions = mutableListOf<Pair<String, () -> Unit>>()
        var shown = emptyList<Book>()
        if (tab == 2) {
            root.addView(label("设置", 22))
            actions.addAll(settings())
        } else {
            root.addView(row("默读" to { home(0) }, "搜索" to {
                input("搜索书名，留空显示全部", query) { query = it; home() }
            }, "＋ 导入" to { pick(1) }))
            shown = library().filter { it.title.contains(query, true) &&
                (tab == 0 || prefs.contains("time:" + it.id)) }
                .sortedByDescending { prefs.getLong("time:" + it.id, 0) }
            shown.forEach { item ->
                val percent = prefs.getInt("percent:" + item.id, 0)
                actions.add("${item.title}　$percent%" to { open(item) })
            }
            if (shown.isEmpty()) root.addView(label(if (query.isNotEmpty()) "未找到相关书籍" else
                if (tab == 0) "点「＋ 导入」选择本地书籍" else "暂无阅读记录"))
        }
        list.adapter = object : BaseAdapter() {
            override fun getCount() = actions.size
            override fun getItem(i: Int) = actions[i].first
            override fun getItemId(i: Int) = i.toLong()
            override fun getView(i: Int, old: View?, parent: ViewGroup) = label(getItem(i)).apply {
                minHeight = dp(56)
                if (tab != 2 && prefs.getBoolean("covers", false)) {
                    val thumb = File(cacheDir, shown[i].id + ".jpg")
                    if (thumb.exists()) BitmapFactory.decodeFile(thumb.path)?.let {
                        val icon = BitmapDrawable(resources,it)
                        icon.setBounds(0,0,dp(40),dp(56))
                        compoundDrawablePadding = dp(10)
                        setCompoundDrawables(icon,null,null,null)
                    }
                }
            }
        }
        list.setOnItemClickListener { _, _, i, _ -> actions[i].second() }
        if (tab != 2) list.setOnItemLongClickListener { _, _, i, _ ->
            val item = shown[i]
            AlertDialog.Builder(this).setTitle(item.title).setMessage("移除本地副本？保留原文件、笔记和进度。")
                .setPositiveButton("移除") { _, _ ->
                    if (item.file.delete()) home() else message("移除失败")
                }.setNegativeButton("取消", null).show()
            true
        }
        root.fill(list)
        root.addView(row("书架" to { home(0) }, "历史" to { home(1) }, "设置" to { home(2) }))
        setContentView(root)
    }

    private fun pick(type: Int) {
        val choose = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*").putExtra(Intent.EXTRA_ALLOW_MULTIPLE, type != 2)
        try { startActivityForResult(choose, type) }
        catch (_: android.content.ActivityNotFoundException) { message("未找到系统文件选择器") }
    }
    override fun onActivityResult(request: Int, result: Int, data: Intent?) {
        super.onActivityResult(request, result, data)
        if (result != RESULT_OK || data == null) return
        val uris = data.clipData?.let { clip -> List(clip.itemCount) { clip.getItemAt(it).uri } }
            ?: listOfNotNull(data.data)
        if (uris.isNotEmpty()) import(uris, request)
    }
    private fun task(onError: () -> Unit = {}, run: () -> (() -> Unit)) {
        worker.execute {
            val done = try { run() } catch (e: Exception) {
                val text = e.message?.take(100) ?: "操作失败，请检查文件"
                { onError(); message(text) }
            } catch (_: OutOfMemoryError) {
                { onError(); message("内存不足，请关闭其他应用后重试") }
            }
            main.post { if (!isDestroyed && !isFinishing) done() }
        }
    }
    private fun import(uris: List<Uri>, type: Int) {
        message("正在导入…")
        task {
            when (type) {
                2 -> {
                    val uri = uris.first()
                    val tmp = File(filesDir, "font.part")
                    require(contentResolver.name(uri).substringAfterLast('.').lowercase() in listOf("ttf","otf","ttc"))
                    copyFile(requireNotNull(contentResolver.openInputStream(uri)), tmp, 64L shl 20)
                    Typeface.createFromFile(tmp)
                    check(tmp.renameTo(font))
                    prefs.edit().putBoolean("font", true).apply()
                }
                3 -> uris.forEach { u -> ocr.install(requireNotNull(contentResolver.openInputStream(u))) }
                else -> for (uri in uris) {
                    val item = importBook(contentResolver, books, uri)
                    prefs.edit().putString("name:" + item.id, item.title).apply()
                }
            }
            val complete = { query = ""; home(if (type == 1) 0 else 2); message("导入完成") }
            complete
        }
    }
    private fun settings(): List<Pair<String, () -> Unit>> = buildList {
        add("书架封面　" + state("covers") to { toggle("covers") })
        add("导入字体（TTF / OTF / TTC）" to { pick(2) })
        if (font.exists()) add("使用导入字体　" + state("font") to { toggle("font") })
        add("OCR 模型　" + (if (ocr.ready) "已安装" else "未安装") to { models() })
        add("系统朗读速度　${speed()}×" to {
            choose("speed", "朗读速度（%）", listOf(75, 100, 125, 150, 175, 200))
        })
        if (refresh.supported()) add("自动全刷　" + interval() to { intervals() })
        else add("全刷由设备系统管理" to { message("设备未提供支持的全刷接口") })
    }

    private fun state(key: String) = if (prefs.getBoolean(key, false)) "开" else "关"
    private fun interval() = prefs.getInt("interval", 10).let { if (it == 0) "关闭" else "每 $it 页" }
    private fun intervals() = choose("interval", "全刷间隔（页）", listOf(0,5,10,20,30))
    private fun speed() = prefs.getInt("speed", 100) / 100f
    private fun toggle(key: String) {
        prefs.edit().putBoolean(key, !prefs.getBoolean(key,false)).apply()
        redraw()
    }
    private fun choose(key: String, title: String, values: List<Int>) = options(title, values.map { value ->
        (if (value == 0 && key == "interval") "关闭" else value.toString()) to {
            prefs.edit().putInt(key,value).apply()
            if (key == "interval") {
                turns = 0
                main.removeCallbacks(fullRefresh)
                if (book == null) home()
            } else redraw()
        }
    })
    private fun redraw() = book?.let(::open) ?: home()

    private fun leave() {
        if (web == null) return
        stop()
        generation++
        main.removeCallbacks(fullRefresh)
        val old = web
        web = null
        (old?.parent as? ViewGroup)?.removeView(old)
        old?.destroy()
        book = null
        worker.execute { ocr.close() }
    }

    private fun open(item: Book) {
        leave()
        book = item
        position = JSONObject()
        turns = 0
        selection = null
        toc = JSONArray()
        prefs.edit().putLong("time:$id", System.currentTimeMillis()).apply()
        val root = column()
        val browser = WebView(this)
        web = browser
        browser.setBackgroundColor(Color.WHITE)
        browser.settings.apply {
            javaScriptEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            cacheMode = WebSettings.LOAD_NO_CACHE
            setSupportZoom(false)
        }
        browser.overScrollMode = View.OVER_SCROLL_NEVER
        browser.webViewClient = BookClient(item, font)
        browser.addJavascriptInterface(object {
            @JavascriptInterface fun post(s: String) {
                if (s.length > 1024 * 1024) return
                main.post {
                    if (web === browser && !isDestroyed) {
                        val event = runCatching { JSONObject(s) }.getOrNull() ?: return@post
                        handle(event)
                    }
                }
            }
        }, "Ink")
        root.fill(browser)
        footer = button("加载中…　点此打开菜单") { menu() }.apply {
            textSize = 14f
            minHeight = dp(34)
            setPadding(0,dp(4),0,dp(4))
        }
        root.addView(footer)
        setContentView(root)
        val settings = JSONObject()
            .put("convertChineseMode", prefs.getString("chinese:$id", "none"))
            .put("tocMode", prefs.getString("toc:$id", "auto"))
            .put("cover", prefs.getBoolean("covers",false) && !File(cacheDir,"$id.jpg").exists())
            .put("font", font.exists() && prefs.getBoolean("font", false))
            .put("vertical", prefs.getBoolean("vertical", false)).put("crop", prefs.getBoolean("crop", false))
            .put("margin", prefs.getInt("margin", 6)).put("spacing", prefs.getInt("spacing", 16))
            .put("size", prefs.getInt("size", 22))
        browser.loadUrl(Uri.parse("$ORIGIN/index.html").buildUpon()
            .appendQueryParameter("url", JSONObject.quote("/book/${item.file.name}"))
            .appendQueryParameter("settings", settings.toString())
            .appendQueryParameter("initialCfi", JSONObject.quote(prefs.getString("pos:$id", ""))).build().toString())
    }

    private fun js(code: String) { web?.evaluateJavascript(code, null) }
    private fun handle(event: JSONObject) {
        val data = event.optJSONObject("data")
        when (event.optString("event")) {
            "error" -> message(event.optString("data"))
            "cover" -> {
                val image = event.optString("data")
                val file = File(cacheDir,"$id.jpg")
                if (image.length in 10..65536) worker.execute {
                    runCatching {
                        val bytes = Base64.decode(image,Base64.DEFAULT)
                        val info = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                        BitmapFactory.decodeByteArray(bytes,0,bytes.size,info)
                        if (info.outWidth in 1..100 && info.outHeight in 1..150) file.writeBytes(bytes)
                    }
                }
            }
            "ready" -> js("renderAnnotations(${marks()})")
            "toc" -> toc = event.optJSONArray("data") ?: JSONArray()
            "selection" -> selection = data
            "clear" -> selection = null
            "results" -> links("搜索结果", event.optJSONArray("data") ?: JSONArray())
            "speech" -> if (data != null) speech.receive(data.optInt("id"), data.optString("text"))
            "tap" -> {
                val x = event.optDouble("data")
                if (x in 0.4..0.6) menu()
                else if (x in 0.0..1.0) {
                    val forward = (x > 0.6) != prefs.getBoolean("rtl:$id", false)
                    stop()
                    js("inkTurn($forward)")
                }
            }
            "position" -> if (data != null) relocate(data)
        }
    }
    private val percent get() = (position.optDouble("percentage",0.0) * 100).toInt().coerceIn(0,100)
    private fun showProgress() {
        footer.text = if (book!!.pdf) "${page+1} / ${position.optInt("totalChapters")}"
            else "${position.optInt("chapterCurrentPage")} / ${position.optInt("chapterTotalPages")}　·　$percent%"
    }
    private fun relocate(next: JSONObject) {
        val previous = position
        position = next
        val cfi = next.optString("cfi")
        if (cfi.isNotBlank()) prefs.edit().putString("pos:$id", cfi).putInt("percent:$id", percent).apply()
        showProgress()
        val changed = previous.optInt("currentChapter") != next.optInt("currentChapter") ||
            (!book!!.pdf && previous.optInt("chapterCurrentPage") != next.optInt("chapterCurrentPage"))
        if (changed) generation++
        val every = prefs.getInt("interval", 10)
        if (changed && previous.length() > 0 && next.optBoolean("readingAction") &&
            every > 0 && refresh.supported() && ++turns >= every) {
            main.removeCallbacks(fullRefresh)
            main.postDelayed(fullRefresh, 350)
        }
        if (ocrNext && changed) {
            ocrNext = false
            val target = generation
            web?.postVisualStateCallback(target.toLong(), object : WebView.VisualStateCallback() {
                override fun onComplete(requestId: Long) {
                    if (generation == target && web != null) recognize(true)
                }
            })
        }
    }

    override fun onPause() {
        main.removeCallbacks(fullRefresh)
        super.onPause()
    }

    private fun menu() {
        options(book!!.title, buildList {
            add("返回书架" to { home(0) })
            add("目录" to { links("目录", toc) })
            if (book!!.file.extension == "epub") {
                add("目录识别" to {
                    val modes = mapOf("auto" to "自动识别", "original" to "仅用书内目录",
                        "zh" to "按中文章节重建", "en" to "按英文章节重建")
                    val current = prefs.getString("toc:$id", "auto")
                    options("本书目录识别", modes.map { (mode, name) ->
                        (if (mode == current) "✓ $name" else name) to {
                            if (current != mode) {
                                prefs.edit().putString("toc:$id", mode).apply()
                                redraw()
                            }
                        }
                    })
                })
            }
            add("本书左侧点按翻下一页　" + state("rtl:$id") to {
                prefs.edit().putBoolean("rtl:$id", !prefs.getBoolean("rtl:$id", false)).apply()
            })
            add("书签与笔记" to { notes() })
            add("搜索正文" to { input("书内搜索") { if (it.isNotBlank()) js("inkSearch(${JSONObject.quote(it)})") } })
            add("排版" to { layout() })
            add("OCR 文字重排" to { stop(); recognize(false) })
            add("系统朗读" to { narration() })
            add("WebDAV · 手动同步本书" to { sync() })
            if (refresh.supported()) {
                add("立即全刷" to { main.removeCallbacks(fullRefresh); turns = 0; if (!refresh.request()) message("请使用系统全刷") })
                add("自动全刷　" + interval() to { intervals() })
            }
        })
    }

    private fun layout() {
        if (book!!.pdf) options("PDF", listOf(
            "自动裁边　" + state("crop") to { toggle("crop") },
            "缩放" to { options("缩放", listOf(1, 1.5, 2, 3).map { z -> "$z×" to { js("zoomPdfReadingView($z,true)") } }) }
        )) else options("排版", listOf(
            "字号　${prefs.getInt("size",22)}" to { choose("size","字号",(14..42 step 2).toList()) },
            "行距　${prefs.getInt("spacing",16)/10f}" to { choose("spacing","行距（十分之一倍）",listOf(12,14,16,18,20,22,24)) },
            "页边距" to { choose("margin","页边距（%）",listOf(0,3,6,9,12,15)) },
            "简繁转换" to {
                val current = prefs.getString("chinese:$id", "none")
                val modes = mapOf("none" to "原文", "t2s" to "简体", "s2t" to "繁体")
                options("本书简繁转换", modes.map { (mode, name) ->
                    (if (mode == current) "✓ $name" else name) to {
                        if (mode != current) {
                            prefs.edit().putString("chinese:$id", mode).apply()
                            redraw()
                        }
                    }
                })
            },
            "竖排　" + state("vertical") to { toggle("vertical") }))
    }
    private fun links(title: String, list: JSONArray) {
        options(title, (0 until list.length()).map { i ->
            val row = list.getJSONArray(i)
            row.getString(0) to { stop(); js("goToHref(${JSONObject.quote(row.getString(1))})") }
        })
    }
    private fun marks() = JSONArray(prefs.getString("marks:$id","[]"))
    private fun saveMarks(items: JSONArray) {
        prefs.edit().putString("marks:$id", items.toString()).apply()
        js("replaceReadingAnnotations($items)")
    }
    private fun notes(filter: String = "") {
        val list = marks()
        val selected = selection
        fun save(cfi: String, note: String, type: String) {
            if (cfi.isBlank()) return
            list.put(JSONObject().put("value",cfi).put("note",note).put("id",System.currentTimeMillis())
                .put("type",type).put("color","#000000"))
            saveMarks(list)
        }
        options("书签与笔记", buildList {
            if (list.length() > 0) add("搜索书签与笔记" to { input("搜索本书书签与笔记", filter) { notes(it) } })
            if (filter.isNotEmpty()) add("显示全部" to { notes() })
            add("添加书签" to { save(position.optString("cfi"), footer.text.toString(),"bookmark") })
            if (selected != null) {
                val text = selected.optString("text").take(500)
                add("划线并记笔记" to { input("笔记",text) { save(selected.optString("cfi"), it, "underline") } })
                add("外部词典" to {
                    try { startActivity(Intent(Intent.ACTION_PROCESS_TEXT).setType("text/plain")
                        .putExtra(Intent.EXTRA_PROCESS_TEXT,text).putExtra(Intent.EXTRA_PROCESS_TEXT_READONLY,true)) }
                    catch (_: android.content.ActivityNotFoundException) { message("没有可用的词典") }
                })
            }
            for (i in 0 until list.length()) {
                val entry = list.getJSONObject(i)
                val note = entry.getString("note")
                if (!note.contains(filter, ignoreCase = true)) continue
                add(note to { options("书签与笔记", listOf(
                    "编辑备注" to { input("编辑备注", note) {
                        if (it.isNotBlank()) {
                            entry.put("note", it)
                            saveMarks(list)
                        }
                    } },
                    "跳转" to { stop(); js("goToCfi(${JSONObject.quote(entry.getString("value"))})") },
                    "删除" to { list.remove(i); saveMarks(list) })) })
            }
        })
    }
    private fun models() = options("PP-OCRv4 中英文", listOf(
        "下载轻量模型（约 15 MiB）" to {
            message("正在下载 OCR 模型")
            task { ocr.download(); { message("模型已就绪"); if (book == null) home() } }
        },
        "离线导入检测和识别 ONNX 文件" to { if (book == null) pick(3) else message("请在书架的设置中导入") }))
    private fun sync() {
        val current = book ?: return
        val url = EditText(this).apply {
            hint = "HTTPS 目录地址"
            setText(prefs.getString("davFolder",""))
        }
        val user = EditText(this).apply { hint = "用户名" }
        val password = EditText(this).apply {
            hint = "密码（不保存）"
            inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD
        }
        val form = column().apply {
            addView(label("仅限墨水屏版之间同步进度、书签和笔记。请使用已有目录。"))
            addView(url)
            addView(user)
            addView(password)
        }
        fun transfer(upload: Boolean) {
            val folder = url.text.toString().trim()
            val account = user.text.toString()
            val secret = password.text.toString()
            val data = if (upload) JSONObject().put("id",id)
                .put("position",position.optString("cfi")).put("marks",marks()) else null
            task {
                val incoming = transferReadingData(folder,account,secret,current.id,data)
                val done = {
                    prefs.edit().putString("davFolder",folder).apply()
                    if (incoming != null && current == book) {
                        AlertDialog.Builder(this).setTitle("用下载的记录替换本书进度和笔记？")
                            .setNegativeButton("取消",null)
                            .setPositiveButton("替换") { _, _ ->
                                prefs.edit().putString("pos:$id",incoming.getString("position"))
                                    .putString("marks:$id",incoming.getJSONArray("marks").toString()).apply()
                                open(current)
                            }.show()
                    } else if (upload) message("上传完成")
                    Unit
                }
                done
            }
        }
        AlertDialog.Builder(this).setTitle("WebDAV").setView(form)
            .setPositiveButton("覆盖上传") { _,_ -> transfer(true) }
            .setNegativeButton("下载") { _,_ -> transfer(false) }
            .setNeutralButton("取消",null).show()
    }

    private fun narration() = options("系统朗读",listOf(
        "从正文开始" to { stop(); speech.start(speed()) },
        "从 OCR 开始" to { stop(); recognize(true) },
        "暂停 / 继续" to { speech.pauseOrResume() },
        "停止" to { stop() }))
    private fun stop() {
        generation++
        ocrNext = false
        if (book != null && position.length() > 0) showProgress()
        speech.stop()
    }
    private fun recognize(read: Boolean) {
        if (!ocr.ready) { models(); return }
        val item = book ?: return
        val request = ++generation
        val number = page
        val view = web ?: return
        val location = position.optString("cfi")
        if (location.isBlank() || view.width <= 0 || view.height <= 0) return
        val shot = if (item.pdf) null else capture(view)
        footer.text = "正在识别…"
        task(onError = {
            if (request == generation) stop()
        }) {
            val text = ocr.read(item, number, location, shot) { request != generation }
            val done = {
                if (request == generation) {
                    showProgress()
                    if (text.isBlank()) {
                        stop()
                        message("本页没有识别到文字")
                    }
                    else if (read) {
                        val more = page + 1 < position.optInt("totalChapters") ||
                            position.optInt("chapterCurrentPage") < position.optInt("chapterTotalPages")
                        speech.read(text, speed()) {
                            if (more) {
                                ocrNext = true
                                js("inkTurn(true)")
                            } else stop()
                        }
                        if (item.pdf && more) worker.execute {
                            runCatching { ocr.read(item, number + 1, "", null) { generation != request } }
                        }
                    } else showText(text)
                }
            }
            done
        }
    }
    private fun capture(view: WebView): Bitmap {
        val scale = minOf(1f, 1600f / maxOf(view.width, view.height))
        val b = Bitmap.createBitmap((view.width*scale).toInt(),(view.height*scale).toInt(),Bitmap.Config.ARGB_8888)
        Canvas(b).apply { drawColor(Color.WHITE); scale(scale,scale); view.draw(this) }
        return b
    }
    private fun showText(text: String) {
        val content = label(text, prefs.getInt("size",22))
        content.setLineSpacing(0f,prefs.getInt("spacing",16)/10f)
        val scroll = object : ScrollView(this) {
            override fun onInterceptTouchEvent(event: MotionEvent) = false
        }.apply { addView(content) }
        val dialog = AlertDialog.Builder(this).setView(scroll)
            .setPositiveButton("朗读") { _,_ -> recognize(true) }
            .setNegativeButton("关闭",null).show()
        content.setOnClickListener { dialog.dismiss() }
        content.setOnTouchListener { _, e ->
            if (e.action == MotionEvent.ACTION_UP) {
                val step = (scroll.height - content.lineHeight).coerceAtLeast(1)
                if (e.x < content.width * .4) scroll.scrollBy(0, -step)
                else if (e.x > content.width * .6) scroll.scrollBy(0, step) else content.performClick()
            }
            true
        }
    }
    @Deprecated("Android 7 hardware back button")
    override fun onBackPressed() {
        val current = web ?: return super.onBackPressed()
        current.evaluateJavascript("window.inkBack && inkBack()") { if (web === current && it != "true") home() }
    }
    override fun onDestroy() {
        leave()
        speech.close()
        worker.shutdown()
        super.onDestroy()
    }
}
