package com.example.inch_light

import android.app.Activity
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

internal class NoteImageExport(private val activity: Activity) : MethodChannel.MethodCallHandler {
    companion object {
        const val REQUEST = 3401
        private const val SHARE_LIFETIME_MS = 24L * 60 * 60 * 1000
    }

    private data class PendingSave(val image: ByteArray, val result: MethodChannel.Result)

    private var pending: PendingSave? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "saveImage" && call.method != "shareImage") {
            result.notImplemented()
            return
        }
        val bytes = call.argument<ByteArray>("bytes")
        if (bytes == null || bytes.isEmpty()) {
            result.error("image", "图片为空", null)
            return
        }
        try {
            if (call.method == "saveImage") {
                if (pending != null) {
                    result.error("busy", "请先完成当前保存", null)
                    return
                }
                val name =
                    (call.argument<String>("name") ?: "笔记")
                        .replace(Regex("[^\\p{L}\\p{N}_ -]"), "_")
                        .take(64)
                        .ifBlank { "笔记" }
                val intent =
                    Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "image/png"
                        putExtra(Intent.EXTRA_TITLE, "$name.png")
                    }
                pending = PendingSave(bytes, result)
                activity.startActivityForResult(intent, REQUEST)
            } else {
                share(bytes)
                result.success(true)
            }
        } catch (error: Exception) {
            if (pending?.result === result) pending = null
            result.error("export", error.message, null)
        }
    }

    private fun share(bytes: ByteArray) {
        val directory = File(activity.cacheDir, "note_exports").apply { mkdirs() }
        val cutoff = System.currentTimeMillis() - SHARE_LIFETIME_MS
        directory.listFiles()?.filter { it.lastModified() < cutoff }?.forEach { it.delete() }
        val image = File.createTempFile("note_", ".png", directory)
        image.writeBytes(bytes)
        val uri =
            FileProvider.getUriForFile(activity, "${activity.packageName}.note_exports", image)
        val intent =
            Intent(Intent.ACTION_SEND).apply {
                type = "image/png"
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        activity.startActivity(Intent.createChooser(intent, "导出长图"))
    }

    fun onResult(resultCode: Int, data: Intent?) {
        val save = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            save.result.success(false)
            return
        }
        try {
            val stream = activity.contentResolver.openOutputStream(uri) ?: error("无法打开保存位置")
            stream.use { it.write(save.image) }
            save.result.success(true)
        } catch (error: Exception) {
            save.result.error("save", error.message, null)
        }
    }
}
