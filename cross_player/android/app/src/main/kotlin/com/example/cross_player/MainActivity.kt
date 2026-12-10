package com.example.cross_player

import android.net.Uri
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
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

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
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

    override fun onDestroy() {
        io.shutdownNow()
        super.onDestroy()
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
        return result
    }

    private fun isAudio(name: String, mime: String): Boolean {
        if (mime.startsWith("audio/", ignoreCase = true)) return true
        val extension = name.substringAfterLast('.', "").lowercase()
        if (extension == "mp4") return false
        return extension in AUDIO_EXTENSIONS
    }

    private fun cacheFile(uri: Uri, suppliedName: String): String {
        val extension = suppliedName.substringAfterLast('.', "")
            .filter(Char::isLetterOrDigit)
            .take(10)
            .lowercase()
            .takeIf(String::isNotEmpty)
        val key = MessageDigest.getInstance("SHA-256")
            .digest(uri.toString().toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }
        val suffix = extension?.let { ".$it" } ?: ""
        val directory = File(cacheDir, "picked_media").apply { mkdirs() }
        val destination = File(directory, "$key$suffix")
        if (destination.isFile && destination.length() > 0) {
            markUsedAndPrune(directory, destination)
            return destination.absolutePath
        }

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
