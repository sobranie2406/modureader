package com.modu.ink

import android.app.*
import android.content.Intent
import android.os.Build
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.ArrayDeque

// Keep speech in the system engine. The active reader supplies each next passage.
internal class Narrator(private val context: Activity, private val js: (String) -> Unit,
                        private val message: (String) -> Unit) {
    private var engine: TextToSpeech? = null
    private var initialized = false
    private var ready: (() -> Unit)? = null
    private var active = false
    private var paused = false
    private var session = 0
    private var serial = 0
    private var waiting = false
    private val chunks = ArrayDeque<String>()
    private var pageDone: (() -> Unit)? = null

    private fun prepare(speed: Float, action: () -> Unit) {
        active = true
        paused = false
        val service = Intent(context, SpeechService::class.java)
        if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(service) else context.startService(service)
        ready = {
            engine?.setSpeechRate(speed)
            action()
        }
        if (initialized) { ready?.invoke(); ready = null; return }
        if (engine != null) return
        engine = TextToSpeech(context.applicationContext) { status ->
            context.runOnUiThread {
                if (engine == null) return@runOnUiThread
                if (status != TextToSpeech.SUCCESS) {
                    message("无法启动系统语音，请检查 TTS 引擎")
                    close()
                    return@runOnUiThread
                }
                initialized = true
                engine?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(id: String) {}
                    override fun onDone(id: String) = finish(id, true)
                    @Deprecated("TTS callback")
                    override fun onError(id: String) = finish(id, false)
                })
                ready?.invoke()
                ready = null
            }
        }
    }
    private fun finish(id: String, success: Boolean) {
        context.runOnUiThread {
            if (!active || paused || id != serial.toString()) return@runOnUiThread
            if (!success) {
                message("系统朗读失败，请检查语音包")
                stop()
            } else {
                chunks.poll()
                advance()
            }
        }
    }
    fun start(speed: Float) {
        pageDone = null
        prepare(speed) { request(true) }
    }
    fun read(text: String, speed: Float, after: () -> Unit) {
        pageDone = after
        prepare(speed) { receive(session, text) }
    }
    private fun request(first: Boolean) {
        waiting = true
        js("inkSpeak($session,$first)")
    }
    fun receive(token: Int, text: String) {
        if (!active || token != session) return
        waiting = false
        if (text.isBlank()) { message("朗读结束或没有正文，可尝试 OCR"); stop(); return }
        text.lines().filter { it.isNotBlank() }.forEach { chunks.addAll(it.chunked(800)) }
        advance()
    }
    private fun advance() {
        if (!active || paused || waiting || !initialized) return
        val next = chunks.peek()
        if (next == null) {
            val done = pageDone
            if (done == null) request(false) else { waiting = true; done() }
            return
        }
        val id = (++serial).toString()
        if (engine?.speak(next, TextToSpeech.QUEUE_FLUSH, null, id) != TextToSpeech.SUCCESS)
            finish(id, false)
    }
    fun pauseOrResume() {
        if (!active) { message("尚未开始朗读"); return }
        paused = !paused
        if (paused) { serial++; engine?.stop() } else advance()
    }
    fun stop() {
        session++
        serial++
        if (!active) return
        active = false
        waiting = false
        ready = null
        chunks.clear()
        pageDone = null
        engine?.stop()
        js("window.ttsStop && ttsStop()")
        context.stopService(Intent(context, SpeechService::class.java))
    }
    fun close() {
        stop()
        engine?.shutdown()
        engine = null
        initialized = false
    }
}

class SpeechService : Service() {
    override fun onBind(intent: Intent?) = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel("speech","系统朗读",NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(this,"speech")
        } else Notification.Builder(this)
        val open = Intent(this,MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        startForeground(1, builder.setContentTitle("默读墨水屏 · 系统朗读")
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentIntent(PendingIntent.getActivity(this,0,open,PendingIntent.FLAG_IMMUTABLE))
            .setOngoing(true).build())
        return START_NOT_STICKY
    }
}
