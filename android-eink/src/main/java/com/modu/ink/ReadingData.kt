package com.modu.ink

import android.util.Base64
import org.json.JSONObject
import java.net.URL
import javax.net.ssl.HttpsURLConnection

// Explicit per-book export/import between Ink installations. Never upload
// source files or send a password to a redirected address.
internal fun transferReadingData(folder: String, user: String, password: String,
                                 id: String, upload: JSONObject?): JSONObject? {
    val base = URL(folder.trimEnd('/') + "/")
    require(base.protocol == "https" && base.userInfo == null && base.query == null &&
        base.ref == null && base.host.isNotEmpty()) { "请填写已有的 HTTPS WebDAV 目录" }
    val connection = URL(base,"modu-ink-$id.json").openConnection() as HttpsURLConnection
    try {
        connection.instanceFollowRedirects = false
        connection.connectTimeout = 15000
        connection.readTimeout = 15000
        connection.useCaches = false
        if (user.isNotEmpty()) {
            val encoded = Base64.encodeToString("$user:$password".toByteArray(), Base64.NO_WRAP)
            connection.setRequestProperty("Authorization","Basic $encoded")
        }
        val max = 2 * 1024 * 1024
        if (upload != null) {
            val bytes = upload.toString().toByteArray()
            require(bytes.size <= max)
            connection.requestMethod = "PUT"
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "application/json")
            connection.setFixedLengthStreamingMode(bytes.size)
            connection.outputStream.use { it.write(bytes) }
        }
        check(connection.responseCode in 200..299) { "WebDAV 返回 ${connection.responseCode}" }
        if (upload != null) return null
        val data = connection.inputStream.bufferedReader().use { input ->
            val chars = CharArray(4096)
            val buffer = StringBuilder()
            while (true) {
                val n = input.read(chars)
                if (n < 0) break
                require(buffer.length + n <= max)
                buffer.append(chars,0,n)
            }
            JSONObject(buffer.toString())
        }
        require(data.getString("id") == id && data.getString("position").startsWith("epubcfi("))
        val marks = data.getJSONArray("marks")
        require(marks.length() <= 5000)
        for (i in 0 until marks.length()) {
            val mark = marks.getJSONObject(i)
            require(mark.getString("value").startsWith("epubcfi("))
            require(mark.getString("type") in listOf("bookmark","underline"))
            mark.getString("note")
            mark.put("color","#000000")
        }
        return data
    } finally { connection.disconnect() }
}
