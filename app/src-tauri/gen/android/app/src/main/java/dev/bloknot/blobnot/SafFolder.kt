package dev.bloknot.blobnot

import android.content.ContentResolver
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import java.io.IOException

/** A file or folder as its parent's listing describes it; [size] is null when that is not told. */
class Entry(val uri: Uri, val name: String, val isDir: Boolean, val modified: Long, val size: Long?)

/** A note in a listing; [relPath] starts at the listed folder. */
class NoteEntry(val relPath: String, val modified: Long, val uri: String)

/**
 * The folder the user picked, usually one of Google Drive. Paths in it are
 * '/'-separated. Every call may wait for the network.
 *
 * A change that did not happen must be reported: the program takes silence for
 * success and, when it moves a note, deletes the original.
 */
class SafFolder(private val resolver: ContentResolver, tree: String) {
    private val root: Uri = Uri.parse(tree).let {
        DocumentsContract.buildDocumentUriUsingTree(it, DocumentsContract.getTreeDocumentId(it))
    }

    /**
     * Everything in [dir], asked for in one query: a cloud folder answers slowly.
     * A folder that cannot be listed is an error, not an empty folder.
     */
    private fun children(dir: Uri): List<Entry> {
        val query = DocumentsContract.buildChildDocumentsUriUsingTree(dir, DocumentsContract.getDocumentId(dir))
        val columns = arrayOf(
            Document.COLUMN_DOCUMENT_ID,
            Document.COLUMN_DISPLAY_NAME,
            Document.COLUMN_MIME_TYPE,
            Document.COLUMN_LAST_MODIFIED,
            Document.COLUMN_SIZE,
        )
        val cursor = resolver.query(query, columns, null, null, null) ?: throw IOException("Cannot list the folder")
        return cursor.use {
            // By name: a provider may answer with columns of its own choice.
            val id = it.getColumnIndexOrThrow(Document.COLUMN_DOCUMENT_ID)
            val name = it.getColumnIndexOrThrow(Document.COLUMN_DISPLAY_NAME)
            val type = it.getColumnIndexOrThrow(Document.COLUMN_MIME_TYPE)
            val time = it.getColumnIndex(Document.COLUMN_LAST_MODIFIED)
            val size = it.getColumnIndex(Document.COLUMN_SIZE)
            val out = mutableListOf<Entry>()
            while (it.moveToNext()) {
                out.add(
                    Entry(
                        DocumentsContract.buildDocumentUriUsingTree(dir, it.getString(id)),
                        it.getString(name) ?: continue,
                        it.getString(type) == Document.MIME_TYPE_DIR,
                        if (time < 0 || it.isNull(time)) 0L else it.getLong(time),
                        if (size < 0 || it.isNull(size)) null else it.getLong(size),
                    )
                )
            }
            out
        }
    }

    /** Finds a file or folder; null when it is not there. */
    private fun locate(path: String): Entry? {
        var at = Entry(root, "", true, 0L, null)
        for (part in parts(path)) {
            if (!at.isDir) return null
            at = children(at.uri).firstOrNull { it.name == part } ?: return null
        }
        return at
    }

    private fun parts(path: String) = path.split("/").filter { it.isNotEmpty() }

    private fun isNote(entry: Entry) = !entry.isDir && entry.name.lowercase().endsWith(".md")

    private fun isListed(entry: Entry) = entry.isDir && !entry.name.startsWith(".") && entry.name !in RESERVED

    private fun note(entry: Entry, path: String) = NoteEntry(path, entry.modified, entry.uri.toString())

    /** The folder's own name; null when the provider does not say. */
    fun name(): String? =
        resolver.query(root, arrayOf(Document.COLUMN_DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        }

    fun listNotes(): List<NoteEntry> {
        val out = mutableListOf<NoteEntry>()
        fun walk(dir: Uri, prefix: String) {
            for (child in children(dir)) {
                if (isListed(child)) walk(child.uri, "$prefix${child.name}/")
                if (isNote(child)) out.add(note(child, "$prefix${child.name}"))
            }
        }
        walk(root, "")
        return out
    }

    /** The notes directly in [path], a reserved folder too; none when it is not there. */
    fun listFolder(path: String): List<NoteEntry> {
        val dir = locate(path)?.takeIf { it.isDir } ?: return emptyList()
        return children(dir.uri).filter(::isNote).map { note(it, it.name) }
    }

    fun listDirs(): List<String> = children(root).filter(::isListed).map { it.name }

    /** [uri] is the file's address from a listing; it saves looking the file up. */
    fun read(path: String, uri: String?): ByteArray {
        if (uri != null) {
            // Moved or replaced since the listing: look it up after all.
            runCatching { readBytes(Uri.parse(uri)) }.onSuccess { return it }
        }
        val file = locate(path) ?: return ByteArray(0)
        return readBytes(file.uri)
    }

    private fun readBytes(uri: Uri): ByteArray {
        val input = resolver.openInputStream(uri) ?: throw IOException("Cannot read the file")
        return input.use { it.readBytes() }
    }

    /** Whether the file is there and not known to be empty: a cloud may give nothing for one it did not fetch. */
    fun hasText(path: String): Boolean = locate(path)?.let { it.size != 0L } ?: false

    fun lastModified(path: String): Long = locate(path)?.modified ?: 0L

    fun write(path: String, text: String) {
        val file = locate(path)?.uri ?: createFile(path)
        // "wt" truncates before writing.
        val output = resolver.openOutputStream(file, "wt") ?: throw IOException("Cannot write the file")
        output.use { it.write(text.toByteArray(Charsets.UTF_8)) }
    }

    private fun createFile(path: String): Uri {
        val name = parts(path).last()
        return create(createDir(path.substringBeforeLast('/', "")), "text/markdown", name)
    }

    private fun create(dir: Uri, type: String, name: String): Uri =
        DocumentsContract.createDocument(resolver, dir, type, name) ?: throw IOException("Cannot create $name")

    /** Makes the folders of [path] that are not there yet; gives the last one. */
    fun createDir(path: String): Uri = parts(path).fold(root) { dir, part ->
        children(dir).firstOrNull { it.isDir && it.name == part }?.uri ?: create(dir, Document.MIME_TYPE_DIR, part)
    }

    /** What is already gone counts as deleted. A folder has to be empty. */
    fun delete(path: String) {
        val entry = locate(path) ?: return
        if (entry.uri == root) throw IOException("The vault itself cannot be deleted")
        if (entry.isDir && children(entry.uri).isNotEmpty()) throw IOException("The folder has other files in it")
        if (!DocumentsContract.deleteDocument(resolver, entry.uri)) throw IOException("Cannot delete the file")
    }

    /** Android renames in place: only the last part of [newPath] counts. */
    fun rename(path: String, newPath: String) {
        val entry = locate(path) ?: throw IOException("The file is not there")
        DocumentsContract.renameDocument(resolver, entry.uri, parts(newPath).last())
            ?: throw IOException("Cannot rename the file")
    }

    private companion object {
        /** Folders whose notes are not listed with the rest. */
        val RESERVED = setOf("_archive", "_templates", "_hot", "attachments", ".history")
    }
}
