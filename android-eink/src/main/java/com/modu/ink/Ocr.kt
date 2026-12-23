package com.modu.ink

import ai.onnxruntime.*
import android.graphics.*
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import java.io.*
import java.net.URL
import java.nio.FloatBuffer
import java.security.MessageDigest
import kotlin.math.*

// Serial worker only. Use the same pinned mobile model, BGR tensors and CTC
// alphabet as OcrModels.v4Mobile and ocr_processing.dart in the full reader.
internal class Ocr(private val root: File) {
    private val hashes = mapOf(
        "det" to "d2a7720d45a54257208b1e13e36a8479894cb74155a5efe29462512d42f49da9",
        "rec" to "48fc40f24f6d2a207a2b1091d3437eb3cc3eb6b676dc3ef9c37384005483683b")
    private val revision = "1cfba2e90fc938db55889873735088de210cc173"
    private val sessions = mutableMapOf<String, OrtSession>()
    private fun file(key: String) = File(root, "$key.onnx")
    val ready get() = hashes.keys.all { file(it).isFile }

    fun install(input: InputStream, expected: String? = null) {
        val tmp = File(root, "model.part")
        try {
            val hash = copyFile(input,tmp, 12L shl 20)
            val name = hashes.entries.firstOrNull { it.value == hash }?.key
            require(name != null && (expected == null || expected == name)) { "需要 PP-OCRv4 中英文原版模型" }
            close()
            check(tmp.renameTo(file(name)))
        } finally { tmp.delete() }
    }
    fun download() {
        for (name in hashes.keys) {
            if (file(name).exists()) continue
            val path = "ch_PP-OCRv4_${name}_infer.onnx"
            val urls = listOf(
                "https://gitee.com/sobranie2406/modu-models/releases/download/ocr-v1/ppocr-v4-mobile-1-$revision-$path",
                "https://huggingface.co/SWHL/RapidOCR/resolve/$revision/PP-OCRv4/$path")
            for (url in urls) {
                try {
                    val connection = URL(url).openConnection()
                    connection.connectTimeout = 15000
                    connection.readTimeout = 30000
                    install(connection.getInputStream(),name)
                    break
                } catch (_: Exception) {
                    if (url == urls.last()) error("下载失败，可离线导入检测、识别模型")
                }
            }
        }
    }
    fun close() {
        sessions.values.forEach { it.close() }
        sessions.clear()
    }
    private fun session(name: String) = sessions.getOrPut(name) {
        OrtSession.SessionOptions().use {
            it.setIntraOpNumThreads(2)
            it.setInterOpNumThreads(1)
            OrtEnvironment.getEnvironment().createSession(file(name).path,it)
        }
    }
    private fun render(book: Book, index: Int): Bitmap {
        val descriptor = ParcelFileDescriptor.open(book.file, ParcelFileDescriptor.MODE_READ_ONLY)
        descriptor.use {
            PdfRenderer(descriptor).use { renderer ->
                renderer.openPage(index).use { page ->
                    val scale = 1600f/max(page.width,page.height)
                    val dst = Bitmap.createBitmap(max(1,(page.width*scale).toInt()),
                        max(1,(page.height*scale).toInt()),Bitmap.Config.ARGB_8888)
                    dst.eraseColor(Color.WHITE)
                    page.render(dst,null,null,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    return dst
                }
            }
        }
    }
    fun read(book: Book, index: Int, cfi: String, image: Bitmap?, cancelled: () -> Boolean): String {
        val key = if (book.pdf) index.toString() else MessageDigest.getInstance("SHA-256")
            .digest(cfi.toByteArray()).joinToString("") { "%02x".format(it) }
        val cache = File(root,"ocr-${book.id}-$key.txt")
        try {
            if (cancelled()) return ""
            if (cache.isFile) return cache.readText()
            val bitmap = image ?: render(book,index)
            val text = try { recognize(bitmap,cancelled) } finally { if (image == null) bitmap.recycle() }
            if (!cancelled() && text.isNotBlank()) {
                val tmp = File(root,"ocr.tmp")
                tmp.writeText(text)
                tmp.renameTo(cache)
            }
            return text
        } finally { image?.recycle() }
    }

    private fun infer(source: Bitmap, w: Int, h: Int, detection: Boolean): FloatArray {
        val scaled = Bitmap.createScaledBitmap(source,w,h,true)
        val pixels = IntArray(w*h)
        scaled.getPixels(pixels,0,w,0,0,w,h)
        if (scaled !== source) scaled.recycle()
        val width = if (detection) w else max(320,w)
        val data = FloatBuffer.allocate(width*h*3)
        val mean = floatArrayOf(.485f,.456f,.406f)
        val deviation = floatArrayOf(.229f,.224f,.225f)
        for (c in 0..2) for (y in 0 until h) for (x in 0 until w) {
            val channel = (pixels[y*w+x] shr (8*c)) and 255
            data.put((c*h+y)*width+x, if (detection) (channel/255f-mean[c])/deviation[c] else channel/127.5f-1)
        }
        val model = session(if (detection) "det" else "rec")
        OnnxTensor.createTensor(OrtEnvironment.getEnvironment(),data,longArrayOf(1,3,h.toLong(),width.toLong())).use { input ->
            model.run(mapOf(model.inputNames.first() to input)).use { outputs ->
                val result = (outputs[0] as OnnxTensor).floatBuffer
                require(result.remaining() in 1..5000000)
                return FloatArray(result.remaining()).also { result.get(it) }
            }
        }
    }

    private fun recognize(source: Bitmap, cancelled: () -> Boolean): String {
        val scale = min(1f,960f/max(source.width,source.height))
        fun aligned(size: Int) = max(1,(size*scale/32).roundToInt())*32
        val w = aligned(source.width)
        val h = aligned(source.height)
        val regions = boxes(infer(source,w,h,true),w,h)
        if (cancelled()) return ""
        val chars = requireNotNull(session("rec").metadata.customMetadata["character"])
        val alphabet = listOf("") + chars.trimEnd('\n').split('\n') + listOf(" ")
        val text = StringBuilder()
        for (rect in regions) {
            if (cancelled()) return ""
            val x = rect.left*source.width/w
            val y = rect.top*source.height/h
            val line = Bitmap.createBitmap(source,x,y,rect.right*source.width/w-x,rect.bottom*source.height/h-y)
            val width = (48*line.width/line.height).coerceIn(8,1024)
            val values = try { infer(line,width,48,false) } finally { if (line !== source) line.recycle() }
            require(values.size % alphabet.size == 0)
            var last = -1
            for (offset in values.indices step alphabet.size) {
                var best = 0
                for (i in 1 until alphabet.size)
                    if (values[offset+i] > values[offset+best]) best = i
                if (best != 0 && best != last && values[offset+best] >= .3f) text.append(alphabet[best])
                last = best
            }
            text.append('\n')
        }
        return text.toString().trim()
    }

    private fun boxes(values: FloatArray, w: Int, h: Int): List<Rect> {
        require(values.size == w*h)
        val queue = IntArray(w*h)
        val boxes = mutableListOf<Rect>()
        for (start in values.indices) {
            if (values[start] < .3f) continue
            var head = 0
            var tail = 1
            var score = values[start]
            values[start] = 0f
            queue[0] = start
            val box = Rect(start%w,start/w,start%w+1,start/w+1)
            while (head < tail) {
                val p = queue[head++]
                val x = p%w
                val y = p/w
                box.union(x,y,x+1,y+1)
                for (yy in max(0,y-1)..min(h-1,y+1)) for (xx in max(0,x-1)..min(w-1,x+1)) {
                    val n = yy*w+xx
                    if (values[n] >= .3f) {
                        queue[tail++] = n
                        score += values[n]
                        values[n] = 0f
                    }
                }
            }
            if (tail < 6 || score/tail < .5f || min(box.width(),box.height()) < 3) continue
            val pad = (box.height()*.55).roundToInt()
            box.inset(-pad,-pad)
            require(box.intersect(0,0,w,h))
            boxes.add(box)
            require(boxes.size <= 300) { "本页文字区域过多" }
        }
        boxes.sortBy { it.top }
        var i = 0
        while (i < boxes.size) {
            val first = boxes[i]
            val start = i++
            while (i < boxes.size && boxes[i].top - first.top < min(first.height(), boxes[i].height())*.4) i++
            boxes.subList(start,i).sortBy { it.left }
        }
        return boxes
    }
}
