package dev.bloknot.blobnot

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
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
                    "readFile" -> runIo(result) {
                        readFile(tree!!, path!!, call.argument<String>("uri"))
                    }
                    "lastModified" -> runIo(result) {
                        locate(tree!!, path!!)?.modified ?: 0L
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

    /** A file or folder as its parent's listing describes it. */
    private class Entry(val uri: Uri, val name: String, val isDir: Boolean, val modified: Long)

    private fun rootUri(tree: String): Uri {
        val uri = Uri.parse(tree)
        val id = if (DocumentsContract.isDocumentUri(this, uri)) {
            DocumentsContract.getDocumentId(uri)
        } else {
            DocumentsContract.getTreeDocumentId(uri)
        }
        return DocumentsContract.buildDocumentUriUsingTree(uri, id)
    }

    /**
     * Everything in [dir], asked for in one query. [DocumentFile] asks again
     * for each name, type and time, which on a cloud folder made opening the
     * vault take thousands of round trips.
     *
     * A folder that cannot be listed is an error, not an empty folder.
     */
    private fun children(dir: Uri): List<Entry> {
        val query = DocumentsContract.buildChildDocumentsUriUsingTree(
            dir, DocumentsContract.getDocumentId(dir)
        )
        val columns = arrayOf(
            Document.COLUMN_DOCUMENT_ID,
            Document.COLUMN_DISPLAY_NAME,
            Document.COLUMN_MIME_TYPE,
            Document.COLUMN_LAST_MODIFIED,
        )
        val cursor = contentResolver.query(query, columns, null, null, null)
            ?: throw IOException("Cannot list the folder")
        return cursor.use {
            // By name: a provider may answer with columns of its own choice.
            val id = it.getColumnIndexOrThrow(Document.COLUMN_DOCUMENT_ID)
            val name = it.getColumnIndexOrThrow(Document.COLUMN_DISPLAY_NAME)
            val type = it.getColumnIndexOrThrow(Document.COLUMN_MIME_TYPE)
            val time = it.getColumnIndex(Document.COLUMN_LAST_MODIFIED)
            val out = mutableListOf<Entry>()
            while (it.moveToNext()) {
                out.add(
                    Entry(
                        DocumentsContract.buildDocumentUriUsingTree(dir, it.getString(id)),
                        it.getString(name) ?: continue,
                        it.getString(type) == Document.MIME_TYPE_DIR,
                        if (time < 0 || it.isNull(time)) 0L else it.getLong(time),
                    )
                )
            }
            out
        }
    }

    /** Finds a file or folder for reading; null when it is not there. */
    private fun locate(tree: String, relPath: String): Entry? {
        var cur = Entry(rootUri(tree), "", true, 0L)
        for (part in relPath.split("/").filter { it.isNotEmpty() }) {
            if (!cur.isDir) return null
            cur = children(cur.uri).firstOrNull { it.name == part } ?: return null
        }
        return cur
    }

    private fun markdown(entry: Entry, relPath: String): Map<String, Any> = mapOf(
        "relPath" to relPath,
        "modified" to entry.modified,
        "uri" to entry.uri.toString(),
    )

    private fun isNote(entry: Entry) =
        !entry.isDir && entry.name.lowercase().endsWith(".md")

    private fun isProject(entry: Entry) =
        entry.isDir && !entry.name.startsWith(".") && entry.name !in reserved

    private fun listMarkdown(tree: String): List<Map<String, Any>> {
        val out = mutableListOf<Map<String, Any>>()
        fun walk(dir: Uri, prefix: String) {
            for (child in children(dir)) {
                if (isProject(child)) walk(child.uri, "$prefix${child.name}/")
                if (isNote(child)) out.add(markdown(child, "$prefix${child.name}"))
            }
        }
        walk(rootUri(tree), "")
        return out
    }

    /** Shallow list of `.md` files in one folder (e.g. `_archive`,
     *  `_templates`) that [listMarkdown] deliberately skips. `relDir` empty =
     *  vault root. */
    private fun listFolder(tree: String, relDir: String): List<Map<String, Any>> {
        val dir = locate(tree, relDir)?.takeIf { it.isDir } ?: return emptyList()
        return children(dir.uri).filter(::isNote).map { markdown(it, it.name) }
    }

    /** First-level subfolder names, minus dot- and reserved folders. */
    private fun listDirs(tree: String): List<String> =
        children(rootUri(tree)).filter(::isProject).map { it.name }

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

    /** [uri] is the file's address from a listing just made; it saves looking
     *  the file up by its path. */
    private fun readFile(tree: String, relPath: String, uri: String?): String {
        if (uri != null) {
            // Moved or replaced since the listing: look it up after all.
            runCatching { readText(Uri.parse(uri), relPath) }.onSuccess { return it }
        }
        val f = locate(tree, relPath) ?: return ""
        return readText(f.uri, relPath)
    }

    private fun readText(uri: Uri, relPath: String): String {
        val input = contentResolver.openInputStream(uri)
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
