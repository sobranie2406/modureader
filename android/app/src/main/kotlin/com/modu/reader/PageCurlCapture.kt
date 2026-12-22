package com.modu.reader

import android.annotation.TargetApi
import android.graphics.Bitmap
import android.graphics.HardwareRenderer
import android.graphics.PixelFormat
import android.graphics.RenderNode
import android.hardware.HardwareBuffer
import android.media.ImageReader
import android.os.Build
import android.view.ViewGroup
import android.webkit.WebView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.ForkJoinPool
import kotlin.math.roundToInt

internal object PageCurlCapture {
    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "com.modu.reader/page_curl")
            .setMethodCallHandler { call, result ->
                if (call.method != "capture") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val id = call.arguments as? Int
                val view = id?.let { engine.platformViewsController.getPlatformViewById(it) }
                // flutter_inappwebview wraps the reader in a PullToRefreshLayout.
                val web = when (view) {
                    is WebView -> view
                    is ViewGroup -> (0 until view.childCount)
                        .mapNotNull { view.getChildAt(it) as? WebView }.singleOrNull()
                    else -> null
                }
                if (Build.VERSION.SDK_INT < 29 || web == null || !web.isAttachedToWindow ||
                    !web.isHardwareAccelerated || web.width <= 0 || web.height <= 0 ||
                    web.width.toLong() * web.height > 8L * 1024 * 1024) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                try {
                    val frame = capture(web)
                    if (frame == null) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    ForkJoinPool.commonPool().execute {
                        val bytes = try {
                            val output = ByteArrayOutputStream()
                            if (frame.compress(Bitmap.CompressFormat.JPEG, 78, output) &&
                                output.size() <= 320 * 1024) output.toByteArray() else null
                        } catch (_: RuntimeException) {
                            null
                        } finally {
                            frame.recycle()
                        }
                        result.success(bytes)
                    }
                } catch (_: RuntimeException) {
                    result.success(null)
                }
            }
    }

    // Software Canvas draws can distort paginated iframes. Record just the
    // requested WebView, never the surrounding Flutter window or its overlays.
    @TargetApi(29)
    private fun capture(web: WebView): Bitmap? {
        val scale = minOf(1f, 1440f / maxOf(web.width, web.height))
        val w = (web.width * scale).roundToInt().coerceAtLeast(1)
        val h = (web.height * scale).roundToInt().coerceAtLeast(1)
        val usage = HardwareBuffer.USAGE_GPU_SAMPLED_IMAGE or HardwareBuffer.USAGE_GPU_COLOR_OUTPUT
        ImageReader.newInstance(w, h, PixelFormat.RGBA_8888, 2, usage).use { reader ->
            val renderer = HardwareRenderer()
            val node = RenderNode("Modu page curl")
            try {
                renderer.setSurface(reader.surface)
                node.setPosition(0, 0, w, h)
                val canvas = node.beginRecording()
                try {
                    canvas.scale(scale, scale)
                    canvas.translate(-web.scrollX.toFloat(), -web.scrollY.toFloat())
                    web.draw(canvas)
                } finally {
                    node.endRecording()
                }
                renderer.setContentRoot(node)
                renderer.createRenderRequest().setWaitForPresent(true).syncAndDraw()
                reader.acquireLatestImage()?.use { image ->
                    image.hardwareBuffer?.use { buffer ->
                        val hardware = Bitmap.wrapHardwareBuffer(buffer, null) ?: return null
                        try {
                            return hardware.copy(Bitmap.Config.ARGB_8888, false)
                        } finally {
                            hardware.recycle()
                        }
                    }
                }
                return null
            } finally {
                renderer.destroy()
                node.discardDisplayList()
            }
        }
    }
}
