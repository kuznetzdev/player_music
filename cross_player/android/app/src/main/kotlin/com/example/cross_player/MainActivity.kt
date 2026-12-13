package com.example.cross_player

import android.net.Uri
import android.database.ContentObserver
import android.provider.MediaStore
import android.media.MediaMetadataRetriever
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.app.Activity
import android.util.Log
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.ArrayDeque
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pendingPicker: MethodChannel.Result? = null

    private var folderObserver: ContentObserver? = null

    private fun watchFolders(channel: MethodChannel, folders: List<String>) {
        stopWatching()
        if (folders.isEmpty()) return
        val observer = object : ContentObserver(main) {
            override fun onChange(selfChange: Boolean) {
                if (folderObserver === this) channel.invokeMethod("foldersChanged", null)
            }
        }
        folderObserver = observer
        val sources = folders.map(Uri::parse).toMutableSet()
        sources.add(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI)
        if (Build.VERSION.SDK_INT >= 29) {
            for (volume in MediaStore.getExternalVolumeNames(this)) {
                sources.add(MediaStore.Audio.Media.getContentUri(volume))
            }
        }
        for (uri in sources) {
            try {
                contentResolver.registerContentObserver(uri, true, observer)
            } catch (error: SecurityException) {
                Log.w(TAG, "Provider does not allow change notifications")
            }
        }
    }

    private fun stopWatching() {
        folderObserver?.let { contentResolver.unregisterContentObserver(it) }
        folderObserver = null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (!flutterEngine.plugins.has(WidgetPlugin::class.java)) flutterEngine.plugins.add(WidgetPlugin())
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATE_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method != "install") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            io.execute {
                try {
                    val apk = validateUpdate()
                    main.post {
                        try {
                            result.success(launchUpdateInstaller(apk))
                        } catch (error: Exception) {
                            Log.w(TAG, "Unable to start verified update installer", error)
                            result.error("update_install_failed", "Unable to start the Android installer", null)
                        }
                    }
                } catch (error: Exception) {
                    Log.w(TAG, "Unable to validate update APK", error)
                    main.post {
                        result.error("update_install_failed", "Unable to validate the Android update", null)
                    }
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METADATA_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method != "read") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val path = call.argument<String>("path")
            if (path.isNullOrBlank()) {
                result.error("invalid_argument", "path is required", null)
                return@setMethodCallHandler
            }
            io.execute {
                val metadata = try {
                    readMetadata(path)
                } catch (error: Exception) {
                    Log.w(TAG, "Unable to read track metadata", error)
                    emptyMap<String, Any>()
                }
                main.post { result.success(metadata) }
            }
        }
        val media = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        media.setMethodCallHandler { call, result ->
            if (call.method == "watchFolders") {
                watchFolders(media, call.argument<List<String>>("folders").orEmpty())
                result.success(null)
                return@setMethodCallHandler
            }
            if (call.method == "pickFolder" || call.method == "pickFiles") {
                if (pendingPicker != null) {
                    result.error("picker_busy", "A picker is already open", null)
                    return@setMethodCallHandler
                }
                val folder = call.method == "pickFolder"
                val intent = Intent(if (folder) Intent.ACTION_OPEN_DOCUMENT_TREE else Intent.ACTION_OPEN_DOCUMENT).apply {
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                    if (!folder) {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "audio/*"
                        putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                    }
                }
                try {
                    pendingPicker = result
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, if (folder) PICK_FOLDER else PICK_FILES)
                } catch (error: Exception) {
                    pendingPicker = null
                    result.error("picker_failed", "Unable to open the document picker", null)
                }
                return@setMethodCallHandler
            }
            if (call.method != "listFolder" && call.method != "cacheFile") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val uriText = call.argument<String>("uri")
            if (uriText.isNullOrBlank()) {
                result.error("invalid_argument", "uri is required", null)
                return@setMethodCallHandler
            }
            val uri = Uri.parse(uriText)
            if (uri.scheme != "content") {
                result.error("invalid_argument", "A content URI is required", null)
                return@setMethodCallHandler
            }
            val name = if (call.method == "cacheFile") call.argument<String>("name") else null
            if (call.method == "cacheFile" && name.isNullOrBlank()) {
                result.error("invalid_argument", "name is required", null)
                return@setMethodCallHandler
            }
            val cacheName = name.orEmpty()

            io.execute {
                try {
                    val value: Any = if (call.method == "listFolder") listFolder(uri) else cacheFile(uri, cacheName)
                    main.post { result.success(value) }
                } catch (error: Exception) {
                    Log.w(TAG, "${call.method} failed for content URI", error)
                    main.post { result.error("media_io", "Unable to access the selected media", null) }
                }
            }
        }
    }

    @Deprecated("Activity result API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_FOLDER && requestCode != PICK_FILES) return
        val result = pendingPicker ?: return
        pendingPicker = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(null)
            return
        }
        try {
            val uris = if (data.clipData != null) {
                val clip = data.clipData!!
                (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
            } else listOfNotNull(data.data)
            if (uris.isEmpty()) throw IOException("No selected documents")
            for (uri in uris) {
                require(uri.scheme == "content") { "A content URI is required" }
                contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            if (requestCode == PICK_FOLDER) {
                require(uris.size == 1 && DocumentsContract.isTreeUri(uris[0]))
                result.success(uris[0].toString())
            } else {
                val items = uris.map { uri ->
                    val name = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                        if (cursor.moveToFirst()) cursor.getString(0) else null
                    }?.takeIf(String::isNotBlank) ?: throw IOException("Document name unavailable")
                    mapOf("name" to name, "uri" to uri.toString())
                }
                result.success(items)
            }
        } catch (error: Exception) {
            Log.w(TAG, "Unable to retain selected documents", error)
            result.error("media_permission", "Unable to retain access to selected media", null)
        }
    }

    override fun onDestroy() {
        stopWatching()
        io.shutdownNow()
        super.onDestroy()
    }

    private fun readMetadata(path: String): Map<String, Any> {
        val retriever = MediaMetadataRetriever()
        try {
            if (path.startsWith("content://")) {
                retriever.setDataSource(this, Uri.parse(path))
            } else {
                require(File(path).isAbsolute) { "An absolute file path is required" }
                retriever.setDataSource(path)
            }
            val result = mutableMapOf<String, Any>()
            fun addText(name: String, key: Int) {
                val value = retriever.extractMetadata(key)?.trim()
                if (!value.isNullOrEmpty()) result[name] = value.take(MAX_METADATA_TEXT_LENGTH)
            }
            addText("title", MediaMetadataRetriever.METADATA_KEY_TITLE)
            addText("artist", MediaMetadataRetriever.METADATA_KEY_ARTIST)
            addText("album", MediaMetadataRetriever.METADATA_KEY_ALBUM)
            try {
                val artwork = retriever.embeddedPicture
                if (artwork != null && artwork.size <= MAX_ARTWORK_BYTES) result["artwork"] = artwork
            } catch (error: RuntimeException) {
                Log.w(TAG, "Unable to read embedded artwork", error)
            }
            return result
        } finally {
            retriever.release()
        }
    }

    private fun listFolder(treeUri: Uri): List<Map<String, String>> {
        require(DocumentsContract.isTreeUri(treeUri)) { "A SAF tree URI is required" }
        val result = mutableListOf<Map<String, String>>()
        val visited = mutableSetOf<String>()
        val pending = ArrayDeque<String>()
        pending.add(DocumentsContract.getTreeDocumentId(treeUri))
        val resolver = contentResolver

        while (pending.isNotEmpty()) {
            val parentId = pending.removeFirst()
            if (!visited.add(parentId)) continue
            val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentId)
            resolver.query(childrenUri, arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE
            ), null, null, null)?.use { cursor ->
                if (cursor.extras.getBoolean(DocumentsContract.EXTRA_LOADING) ||
                    cursor.extras.containsKey(DocumentsContract.EXTRA_ERROR)) {
                    throw IOException("Incomplete folder listing")
                }
                val idColumn = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameColumn = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val mimeColumn = cursor.getColumnIndexOrThrow(DocumentsContract.Document.COLUMN_MIME_TYPE)
                while (cursor.moveToNext()) {
                    val id = cursor.getString(idColumn) ?: continue
                    val displayName = cursor.getString(nameColumn)?.takeIf(String::isNotBlank) ?: continue
                    val mime = cursor.getString(mimeColumn).orEmpty()
                    if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                        if (id !in visited) pending.addLast(id)
                    } else if (isAudio(displayName, mime)) {
                        val childUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, id)
                        result.add(mapOf("name" to displayName, "uri" to childUri.toString()))
                    }
                }
            } ?: throw IOException("Unable to list SAF document")
        }
        return result.sortedWith(compareBy({ it.getValue("uri").lowercase() }, { it.getValue("uri") }))
    }

    private fun isAudio(name: String, mime: String): Boolean {
        if (mime.startsWith("audio/", ignoreCase = true)) return true
        val extension = name.substringAfterLast('.', "").lowercase()
        if (extension == "mp4") return false
        return extension in AUDIO_EXTENSIONS
    }

    private fun cacheFile(uri: Uri, suppliedName: String): String {
        val extension = suppliedName.substringAfterLast('.', "")
            .filter { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' }
            .take(10)
            .lowercase()
            .takeIf(String::isNotEmpty)
        val key = MessageDigest.getInstance("SHA-256")
            .digest(uri.toString().toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }
        val suffix = extension?.let { ".$it" } ?: ""
        val directory = File(cacheDir, "picked_media").apply { mkdirs() }
        val destination = File(directory, "$key$suffix")
        val temporary = File(directory, "$key$suffix.part")
        try {
            contentResolver.openInputStream(uri)?.use { input ->
                temporary.outputStream().use { output -> input.copyTo(output) }
            } ?: throw IOException("Unable to open selected document")
            if (!temporary.renameTo(destination)) throw IOException("Unable to finalize cached media")
        } finally {
            temporary.delete()
        }
        markUsedAndPrune(directory, destination)
        return destination.absolutePath
    }

    private fun validateUpdate(): File {
        val apk = File(cacheDir, "volna-updates/update.apk")
        require(apk.isFile && apk.length() > 0) { "Verified update APK is missing" }

        val archive = packageManager.getPackageArchiveInfo(
            apk.absolutePath,
            packageInfoFlags()
        ) ?: throw IOException("Update APK is invalid")
        require(archive.packageName == packageName) { "Update package does not match this app" }

        val installed = packageManager.getPackageInfo(
            packageName,
            packageInfoFlags()
        )
        val installedVersion = versionCode(installed)
        val updateVersion = versionCode(archive)
        require(updateVersion > installedVersion) { "Update APK is not newer than the installed app" }
        require(hasMatchingSigner(installed, archive)) { "Update APK signing certificate does not match the installed app" }
        return apk
    }

    private fun launchUpdateInstaller(apk: File): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            startActivity(Intent(
                android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName")
            ))
            return "permissionRequired"
        }

        val uri = androidx.core.content.FileProvider.getUriForFile(
            this,
            "$packageName.update-provider",
            apk
        )
        startActivity(Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        })
        return "launched"
    }

    private fun hasMatchingSigner(installed: android.content.pm.PackageInfo, archive: android.content.pm.PackageInfo): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val installedSigners = installed.signingInfo?.signingCertificateHistory
                ?.map { sha256(it.toByteArray()) }?.toSet().orEmpty()
            val updateSigners = archive.signingInfo?.apkContentsSigners
                ?.map { sha256(it.toByteArray()) }?.toSet().orEmpty()
            val currentSigners = installed.signingInfo?.apkContentsSigners
                ?.map { sha256(it.toByteArray()) }?.toSet().orEmpty()
            return installedSigners.isNotEmpty() && updateSigners.isNotEmpty() &&
                if (updateSigners.size > 1) currentSigners == updateSigners else updateSigners.single() in installedSigners
        }
        @Suppress("DEPRECATION")
        val installedSigners = installed.signatures?.map { sha256(it.toByteArray()) }?.toSet().orEmpty()
        @Suppress("DEPRECATION")
        val updateSigners = archive.signatures?.map { sha256(it.toByteArray()) }?.toSet().orEmpty()
        return installedSigners.isNotEmpty() && installedSigners == updateSigners
    }

    private fun versionCode(info: android.content.pm.PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }

    private fun packageInfoFlags(): Int = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        PackageManager.GET_SIGNING_CERTIFICATES
    } else {
        @Suppress("DEPRECATION")
        PackageManager.GET_SIGNATURES
    }

    private fun sha256(bytes: ByteArray): String = MessageDigest.getInstance("SHA-256")
        .digest(bytes).joinToString("") { "%02x".format(it) }

    private fun markUsedAndPrune(directory: File, activeFile: File) {
        try {
            if (!activeFile.setLastModified(System.currentTimeMillis())) {
                Log.w(TAG, "Unable to update media cache usage time")
            }
            val files = directory.listFiles() ?: run {
                Log.w(TAG, "Unable to inspect media cache")
                return
            }
            val oldFiles = files
                .filter { it.isFile && CACHE_FILE_PATTERN.matches(it.name) && it != activeFile }
                .sortedByDescending(File::lastModified)
            oldFiles.drop(MAX_CACHED_FILES - 1).forEach { file ->
                if (!file.delete()) Log.w(TAG, "Unable to remove an old media cache file")
            }
        } catch (error: Exception) {
            Log.w(TAG, "Unable to prune media cache", error)
        }
    }

    companion object {
        private const val PICK_FOLDER = 47821
        private const val PICK_FILES = 47822
        private const val MAX_ARTWORK_BYTES = 5 * 1024 * 1024
        private const val MAX_METADATA_TEXT_LENGTH = 4096
        private const val METADATA_CHANNEL = "dev.kuznetz.volna/metadata"
        private const val CHANNEL = "dev.kuznetz.volna/media"
        private const val UPDATE_CHANNEL = "volna/update_install"
        private const val TAG = "VolnaMedia"
        private const val MAX_CACHED_FILES = 4
        private val CACHE_FILE_PATTERN = Regex("[0-9a-f]{64}(?:\\.[a-z0-9]{1,10})?")
        private val AUDIO_EXTENSIONS = setOf(
            "aac", "aif", "aiff", "alac", "amr", "flac", "m4a", "mka",
            "mp3", "oga", "ogg", "opus", "wav", "wave", "wma"
        )
    }
}
