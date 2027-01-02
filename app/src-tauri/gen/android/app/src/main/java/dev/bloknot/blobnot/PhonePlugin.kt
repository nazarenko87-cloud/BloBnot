package dev.bloknot.blobnot

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.print.PrintManager
import android.util.Base64
import android.webkit.WebView
import androidx.activity.result.ActivityResult
import androidx.core.view.WindowCompat
import app.tauri.annotation.ActivityCallback
import app.tauri.annotation.Command
import app.tauri.annotation.InvokeArg
import app.tauri.annotation.TauriPlugin
import app.tauri.plugin.Invoke
import app.tauri.plugin.JSArray
import app.tauri.plugin.JSObject
import app.tauri.plugin.Plugin
import org.json.JSONObject
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.util.concurrent.Executors

/** What to do in the folder [tree]; each command says which of the rest it takes. */
@InvokeArg
class FileArgs {
    lateinit var tree: String
    var path: String = ""
    var uri: String? = null
    var text: String = ""
    var newPath: String = ""
}

@InvokeArg
class PageArgs {
    lateinit var name: String
    var text: String = ""
}

@InvokeArg
class BarsArgs {
    lateinit var colour: String
    var isDark: Boolean = false
}

/** What Android alone can do for the program. Every answer is `{ value }`. */
@TauriPlugin
class PhonePlugin(private val activity: Activity) : Plugin(activity) {
    /** As many as the core reads notes at the same time. */
    private val io = Executors.newFixedThreadPool(16)
    private val resolver get() = activity.contentResolver
    private val access = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    private var page: WebView? = null

    override fun load(webView: WebView) {
        page = webView
    }

    private fun answer(invoke: Invoke, value: Any?) =
        invoke.resolve(JSObject().apply { put("value", value ?: JSONObject.NULL) })

    private fun fail(invoke: Invoke, error: Throwable) = invoke.reject(error.message ?: error.toString())

    /** Folder calls may wait for the network, so never on the window's thread. */
    private fun onIo(invoke: Invoke, work: () -> Any?) = io.execute {
        runCatching(work).fold({ answer(invoke, it) }, { fail(invoke, it) })
    }

    private fun inFolder(invoke: Invoke, work: SafFolder.(FileArgs) -> Any?) {
        val args = invoke.parseArgs(FileArgs::class.java)
        onIo(invoke) { SafFolder(resolver, args.tree).work(args) }
    }

    private fun onWindow(invoke: Invoke, work: () -> Unit) = activity.runOnUiThread {
        runCatching(work).fold({ answer(invoke, null) }, { fail(invoke, it) })
    }

    private fun json(notes: List<NoteEntry>) = JSArray().also {
        for (note in notes) {
            it.put(JSObject().apply {
                put("relPath", note.relPath)
                put("modified", note.modified)
                put("uri", note.uri)
            })
        }
    }

    /** The text of a file; one that is not UTF-8 goes over as it is, for the program to make out. */
    private fun content(bytes: ByteArray): Any =
        try {
            Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()
        } catch (_: CharacterCodingException) {
            JSObject().apply { put("base64", Base64.encodeToString(bytes, Base64.NO_WRAP)) }
        }

    @Command
    fun pickTree(invoke: Invoke) {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            .addFlags(access or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        startActivityForResult(invoke, intent, "treePicked")
    }

    @ActivityCallback
    fun treePicked(invoke: Invoke, result: ActivityResult) {
        val uri = result.data?.data?.takeIf { result.resultCode == Activity.RESULT_OK }
        runCatching { uri?.let { resolver.takePersistableUriPermission(it, access) } }
            .fold({ answer(invoke, uri?.toString()) }, { fail(invoke, it) })
    }

    @Command
    fun hasAccess(invoke: Invoke) {
        val uri = Uri.parse(invoke.parseArgs(FileArgs::class.java).tree)
        answer(invoke, resolver.persistedUriPermissions.any {
            it.uri == uri && it.isReadPermission && it.isWritePermission
        })
    }

    @Command
    fun folderName(invoke: Invoke) = inFolder(invoke) { name() }

    @Command
    fun listLevel(invoke: Invoke) = inFolder(invoke) {
        val (notes, dirs) = listLevel(it.uri)
        JSObject().apply {
            put("notes", json(notes))
            put("dirs", json(dirs))
        }
    }

    @Command
    fun listFolder(invoke: Invoke) = inFolder(invoke) { json(listFolder(it.path)) }

    @Command
    fun listDirs(invoke: Invoke) = inFolder(invoke) { JSArray(listDirs()) }

    @Command
    fun readFile(invoke: Invoke) = inFolder(invoke) { content(read(it.path, it.uri)) }

    @Command
    fun hasText(invoke: Invoke) = inFolder(invoke) { hasText(it.path) }

    @Command
    fun lastModified(invoke: Invoke) = inFolder(invoke) { lastModified(it.path) }

    @Command
    fun writeFile(invoke: Invoke) = inFolder(invoke) { write(it.path, it.text); null }

    @Command
    fun deleteFile(invoke: Invoke) = inFolder(invoke) { delete(it.path); null }

    @Command
    fun renameFile(invoke: Invoke) = inFolder(invoke) { rename(it.path, it.newPath); null }

    @Command
    fun createDir(invoke: Invoke) = inFolder(invoke) { createDir(it.path); null }

    @Command
    fun isTrial(invoke: Invoke) = answer(invoke, activity.packageName.endsWith(".trial"))

    /** Asks where to keep a web page and writes it there; gives whether it did. */
    @Command
    fun savePage(invoke: Invoke) {
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("text/html")
            .putExtra(Intent.EXTRA_TITLE, invoke.parseArgs(PageArgs::class.java).name)
        startActivityForResult(invoke, intent, "pagePlaced")
    }

    @ActivityCallback
    fun pagePlaced(invoke: Invoke, result: ActivityResult) {
        val uri = result.data?.data?.takeIf { result.resultCode == Activity.RESULT_OK }
            ?: return answer(invoke, false)
        val text = invoke.parseArgs(PageArgs::class.java).text
        onIo(invoke) {
            val output = resolver.openOutputStream(uri, "wt") ?: throw IOException("Cannot write the file")
            output.use { it.write(text.toByteArray(Charsets.UTF_8)) }
            true
        }
    }

    /** Opens the system's print window, which also saves as PDF. */
    @Command
    fun print(invoke: Invoke) {
        val name = invoke.parseArgs(PageArgs::class.java).name
        onWindow(invoke) {
            val view = page ?: throw IOException("There is no page")
            val manager = activity.getSystemService(Context.PRINT_SERVICE) as PrintManager
            manager.print(name, view.createPrintDocumentAdapter(name), null)
        }
    }

    /** Goes to the background, as the back button does on the first screen. */
    @Command
    fun leave(invoke: Invoke) = onWindow(invoke) { activity.moveTaskToBack(true) }

    /** Paints what is behind the system's bars, with signs that can be seen on it. */
    @Command
    fun setBars(invoke: Invoke) {
        val args = invoke.parseArgs(BarsArgs::class.java)
        onWindow(invoke) {
            val decor = activity.window.decorView
            decor.setBackgroundColor(Color.parseColor(args.colour))
            WindowCompat.getInsetsController(activity.window, decor).apply {
                isAppearanceLightStatusBars = !args.isDark
                isAppearanceLightNavigationBars = !args.isDark
            }
        }
    }
}
