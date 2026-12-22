package casa.trama.trama

import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val queue = Executors.newSingleThreadExecutor()
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "casa.trama/files")
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "count" -> result.success(streams(intent).size)
                "discard" -> { setIntent(Intent()); result.success(null) }
                "pending" -> {
                    val items = streams(intent)
                    setIntent(Intent())
                    queue.execute {
                        val copies = mutableListOf<File>()
                        try {
                            require(items.size in 1..40)
                            for (uri in items) {
                                var label = "file"
                                contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                                    if (it.moveToFirst()) label = it.getString(0) ?: label
                                }
                                val clean = label.substringAfterLast('/').replace('\\','_').trim('.',' ').take(150)
                                val folder = File(cacheDir,"import-" + UUID.randomUUID())
                                check(folder.mkdir())
                                val file = File(folder,clean.ifEmpty { "file" })
                                copies.add(file)
                                contentResolver.openInputStream(uri)!!.use { input ->
                                    file.outputStream().use { input.copyTo(it) }
                                }
                            }
                            runOnUiThread { result.success(copies.map { it.absolutePath }) }
                        } catch (_: Exception) {
                            copies.forEach { it.delete() }
                            runOnUiThread { result.error("import",null,null) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun streams(intent: Intent): List<Uri> {
        return try {
            val items = when (intent.action) {
                Intent.ACTION_SEND -> listOfNotNull(intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
                Intent.ACTION_SEND_MULTIPLE -> intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty()
                else -> emptyList()
            }
            items.filter { it.scheme == "content" && !it.authority.isNullOrEmpty() }
        } catch (_: Exception) { emptyList() }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        channel?.invokeMethod("incoming", null)
    }
}
