package dev.bloknot.blobnot

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import androidx.documentfile.provider.DocumentFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException

/**
 * Storage Access Framework bridge (`bloknot/saf`). A "SAF vault" is a
 * persisted tree Uri; note paths inside it are relative, '/'-separated.
 */
class MainActivity : FlutterActivity() {
    private val channel = "bloknot/saf"
    private var pendingResult: MethodChannel.Result? = null
    private val openTreeRequest = 42
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, channel)
            .setMethodCallHandler { call, result ->
                val tree = call.argument<String>("tree")
                val path = call.argument<String>("path")
                when (call.method) {
                    "pickTree" -> pickTree(result)
                    // Fast, in-memory check — fine to answer synchronously.
                    "hasPermission" -> result.success(hasPermission(tree))
                    "listMarkdown" -> runIo(result) { listMarkdown(tree!!) }
                    "listFolder" -> runIo(result) { listFolder(tree!!, path!!) }
                    "listDirs" -> runIo(result) { listDirs(tree!!) }
                    "readFile" -> runIo(result) { readFile(tree!!, path!!) }
                    "lastModified" -> runIo(result) {
                        findFile(tree!!, path!!)?.lastModified() ?: 0L
                    }
                    "writeFile" -> runIo(result) {
                        writeText(tree!!, path!!, call.argument<String>("content")!!)
                    }
                    "writeBytes" -> runIo(result) {
                        writeBytes(tree!!, path!!, call.argument<ByteArray>("bytes")!!)
                    }
                    "delete" -> runIo(result) { delete(tree!!, path!!) }
                    "rename" -> runIo(result) {
                        rename(tree!!, path!!, call.argument<String>("newPath")!!)
                    }
                    "mkdir" -> runIo(result) {
                        ensureDir(tree!!, path!!)
                            ?: throw IOException("Cannot create folder $path")
                    }
                    "openUrl" -> result.success(openUrl(path))
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Runs [block] on a background thread. SAF/ContentResolver calls are
     * blocking I/O — often network-backed for a cloud-synced folder like
     * Google Drive — so running them on the main thread can freeze the UI
     * for many seconds and trigger an ANR (Android force-closes the app).
     */
    private fun <T> runIo(result: MethodChannel.Result, block: () -> T) {
        scope.launch {
            val outcome = runCatching { withContext(Dispatchers.IO) { block() } }
            outcome.fold(
                onSuccess = { result.success(encodable(it)) },
                onFailure = { result.error("saf_error", it.message, null) },
            )
        }
    }

    /**
     * The channel codec only knows a fixed set of types. Handing it anything
     * else — Kotlin's [Unit] from a write, a [DocumentFile] from mkdir —
     * throws IllegalArgumentException on the main thread and takes the whole
     * app down, so map those to values it can carry.
     */
    private fun encodable(value: Any?): Any? = when (value) {
        is Unit -> null
        is DocumentFile -> value.uri.toString()
        else -> value
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }

    private fun pickTree(result: MethodChannel.Result) {
        pendingResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
            )
        }
        startActivityForResult(intent, openTreeRequest)
    }

    override fun onActivityResult(request: Int, code: Int, data: Intent?) {
        super.onActivityResult(request, code, data)
        if (request != openTreeRequest) return
        val res = pendingResult ?: return
        pendingResult = null
        val uri = data?.data
        if (code == Activity.RESULT_OK && uri != null) {
            contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            )
            res.success(uri.toString())
        } else {
            res.success(null)
        }
    }

    /** Opens a web or mail address in the phone's own app for it. */
    private fun openUrl(address: String?): Boolean {
        val uri = Uri.parse(address ?: return false)
        if (uri.scheme?.lowercase() !in setOf("http", "https", "mailto")) return false
        return try {
            startActivity(Intent(Intent.ACTION_VIEW, uri))
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    private fun hasPermission(tree: String?): Boolean {
        if (tree == null) return false
        val uri = Uri.parse(tree)
        return contentResolver.persistedUriPermissions.any {
            it.uri == uri && it.isReadPermission && it.isWritePermission
        }
    }

    private fun root(tree: String): DocumentFile? =
        DocumentFile.fromTreeUri(this, Uri.parse(tree))

    /** Reserved folders that are not shown as notes/projects. */
    private val reserved = setOf("_archive", "_templates", "_hot", "attachments", ".history")

    private fun listMarkdown(tree: String): List<Map<String, Any>> {
        val out = mutableListOf<Map<String, Any>>()
        val r = root(tree) ?: return out
        fun walk(dir: DocumentFile, prefix: String, depth: Int) {
            for (child in dir.listFiles()) {
                val name = child.name ?: continue
                if (child.isDirectory) {
                    if (name.startsWith(".") || name in reserved) continue
                    walk(child, "$prefix$name/", depth + 1)
                } else if (name.lowercase().endsWith(".md")) {
                    out.add(
                        mapOf(
                            "relPath" to "$prefix$name",
                            "modified" to child.lastModified()
                        )
                    )
                }
            }
        }
        walk(r, "", 0)
        return out
    }

    /** Shallow list of `.md` files in one folder (e.g. `_archive`,
     *  `_templates`) that [listMarkdown] deliberately skips. `relDir` empty =
     *  vault root. */
    private fun listFolder(tree: String, relDir: String): List<Map<String, Any>> {
        val out = mutableListOf<Map<String, Any>>()
        val dir = if (relDir.isEmpty()) root(tree) else findDir(tree, relDir)
        dir ?: return out
        for (child in dir.listFiles()) {
            val name = child.name ?: continue
            if (!child.isDirectory && name.lowercase().endsWith(".md")) {
                out.add(mapOf("relPath" to name, "modified" to child.lastModified()))
            }
        }
        return out
    }

    /** First-level subfolder names, minus dot- and reserved folders. */
    private fun listDirs(tree: String): List<String> {
        val r = root(tree) ?: return emptyList()
        return r.listFiles()
            .filter { it.isDirectory }
            .mapNotNull { it.name }
            .filter { !it.startsWith(".") && it !in reserved }
    }

    private fun findDir(tree: String, relDir: String): DocumentFile? {
        var cur = root(tree) ?: return null
        for (part in relDir.split("/").filter { it.isNotEmpty() }) {
            cur = cur.findFile(part)?.takeIf { it.isDirectory } ?: return null
        }
        return cur
    }

    private fun findFile(tree: String, relPath: String): DocumentFile? {
        var cur = root(tree) ?: return null
        val parts = relPath.split("/").filter { it.isNotEmpty() }
        for ((i, part) in parts.withIndex()) {
            cur = cur.findFile(part) ?: return null
            if (i < parts.size - 1 && !cur.isDirectory) return null
        }
        return cur
    }

    private fun ensureDir(tree: String, relDir: String): DocumentFile? {
        var cur = root(tree) ?: return null
        for (part in relDir.split("/").filter { it.isNotEmpty() }) {
            cur = cur.findFile(part)?.takeIf { it.isDirectory }
                ?: cur.createDirectory(part) ?: return null
        }
        return cur
    }

    private fun createFile(tree: String, relPath: String): DocumentFile? {
        val parts = relPath.split("/").filter { it.isNotEmpty() }
        val parent = if (parts.size > 1) {
            ensureDir(tree, parts.dropLast(1).joinToString("/"))
        } else {
            root(tree)
        } ?: return null
        val name = parts.last()
        parent.findFile(name)?.let { return it }
        return parent.createFile("text/markdown", name)
    }

    private fun readFile(tree: String, relPath: String): String {
        val f = findFile(tree, relPath) ?: return ""
        val input = contentResolver.openInputStream(f.uri)
            ?: throw IOException("Cannot read $relPath")
        return input.use { it.readBytes().toString(Charsets.UTF_8) }
    }

    private fun writeText(tree: String, relPath: String, content: String) =
        writeBytes(tree, relPath, content.toByteArray(Charsets.UTF_8))

    // A change that did not happen must be reported: the app takes silence for
    // success, drops its own copy of the text, and — when moving a note to the
    // archive or the trash — deletes the original.

    private fun writeBytes(tree: String, relPath: String, bytes: ByteArray) {
        val f = findFile(tree, relPath) ?: createFile(tree, relPath)
            ?: throw IOException("Cannot create $relPath")
        // "wt" truncates before writing.
        val output = contentResolver.openOutputStream(f.uri, "wt")
            ?: throw IOException("Cannot write $relPath")
        output.use { it.write(bytes) }
    }

    /** A file that is already gone counts as deleted. */
    private fun delete(tree: String, relPath: String) {
        val f = findFile(tree, relPath) ?: return
        if (!f.delete()) throw IOException("Cannot delete $relPath")
    }

    private fun rename(tree: String, relPath: String, newRelPath: String) {
        val f = findFile(tree, relPath) ?: throw IOException("$relPath not found")
        val newName = newRelPath.split("/").last()
        if (!f.renameTo(newName)) throw IOException("Cannot rename $relPath")
    }
}
