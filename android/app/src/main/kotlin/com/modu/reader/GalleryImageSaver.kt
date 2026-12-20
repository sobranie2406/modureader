package com.modu.reader

import android.annotation.TargetApi
import android.content.ContentValues
import android.content.Context
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.IOException

internal object GalleryImageSaver {
    private val invalidName = Regex("""[<>:"/\\|?*\x00-\x1f\x7f]""")

    fun register(context: Context, messenger: BinaryMessenger) {
        MethodChannel(
            messenger, "com.modu.reader/image_gallery", StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            if (call.method != "save") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            var stage = "arguments"
            try {
                val name = call.argument<String>("fileName")
                val image = call.argument<ByteArray>("image")
                require(!name.isNullOrBlank() && !invalidName.containsMatchIn(name) &&
                    name.toByteArray(Charsets.UTF_8).size <= 240)
                require(image != null && image.isNotEmpty())
                val extension = name.substringAfterLast('.', "")
                stage = "image_type"
                val mimeType = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)
                    ?.takeIf { it.startsWith("image/") }
                    ?: throw IllegalArgumentException("Unsupported image type")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    savePendingImage(context, name, mimeType, image) { stage = it }
                } else {
                    stage = "legacy_write"
                    saveLegacyImage(context, name, extension, mimeType, image)
                }
                result.success(true)
            } catch (error: Exception) {
                result.error("IMAGE_SAVE_FAILED", error.javaClass.simpleName, stage)
            }
        }
    }

    @TargetApi(Build.VERSION_CODES.Q)
    private fun savePendingImage(
        context: Context, name: String, mimeType: String, image: ByteArray, stage: (String) -> Unit,
    ) {
        stage("insert")
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, name)
            put(MediaStore.Images.Media.MIME_TYPE, mimeType)
            put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/Modu")
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri = try {
            resolver.insert(collection, values)
        } catch (_: IllegalArgumentException) {
            // Let MediaStore pick its default image directory if it rejects our album path.
            values.remove(MediaStore.Images.Media.RELATIVE_PATH)
            resolver.insert(collection, values)
        } ?: throw IOException("Cannot create image")
        try {
            stage("write")
            val stream = resolver.openOutputStream(uri) ?: throw IOException("Cannot open image")
            stream.use { it.write(image) }
            stage("publish")
            val publish = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
            if (resolver.update(uri, publish, null, null) != 1) throw IOException("Cannot publish image")
        } catch (error: Exception) {
            runCatching { resolver.delete(uri, null, null) }
            throw error
        }
    }

    @Suppress("DEPRECATION")
    private fun saveLegacyImage(
        context: Context, name: String, extension: String, mimeType: String, image: ByteArray,
    ) {
        val pictures = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
        val directory = File(pictures, "Modu")
        if (!directory.mkdirs() && !directory.isDirectory) throw IOException("Cannot create album")
        val requested = File(directory, name)
        val file = if (requested.createNewFile()) requested else {
            File.createTempFile(name.substringBeforeLast('.').padEnd(3, '_') + "_", ".$extension", directory)
        }
        try {
            file.writeBytes(image)
            MediaScannerConnection.scanFile(context, arrayOf(file.path), arrayOf(mimeType), null)
        } catch (error: Exception) {
            runCatching { file.delete() }
            throw error
        }
    }
}
