package com.anistream.anistream_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

class DownloadForegroundService : Service() {
    data class TaskState(
        val episodeId: String,
        val animeTitle: String,
        val episodeLabel: String,
        @Volatile var resolution: String,
        val localFilePath: String,
        val urls: List<String>,
        val userAgent: String,
        @Volatile var status: String = "queued",
        @Volatile var receivedBytes: Long = 0L,
        @Volatile var totalBytes: Long = 0L,
        @Volatile var errorMessage: String? = null,
    ) {
        fun toMap(): Map<String, Any?> = mapOf(
            "episodeId" to episodeId,
            "status" to status,
            "receivedBytes" to receivedBytes,
            "totalBytes" to totalBytes,
            "resolution" to resolution,
            "errorMessage" to errorMessage,
        )
    }

    companion object {
        private const val ACTION_ENQUEUE = "com.anistream.anistream_app.ACTION_ENQUEUE_DOWNLOAD"
        private const val EXTRA_EPISODE_ID = "episodeId"

        private const val CHANNEL_ID = "anistream_downloads"
        private const val CHANNEL_NAME = "Unduhan Episode"
        private const val NOTIFICATION_PROGRESS_ID = 1001
        private const val NOTIFICATION_DONE_ID = 1002
        private const val WAKELOCK_TAG = "anistream:download_wakelock"
        private const val WAKELOCK_TIMEOUT_MS = 60L * 60L * 1000L
        private const val MAX_REDIRECTS = 5
        private const val BUFFER_SIZE = 32 * 1024
        private const val MIN_VALID_BYTES = 1024L

        private val tasks = ConcurrentHashMap<String, TaskState>()
        private val cancelFlags = ConcurrentHashMap<String, AtomicBoolean>()
        private val activeConnections = ConcurrentHashMap<String, HttpURLConnection>()
        private val completedInBatch = AtomicInteger(0)
        private val mainHandler = Handler(Looper.getMainLooper())

        @Volatile
        var eventListener: ((Map<String, Any?>) -> Unit)? = null

        @Volatile
        private var runningInstance: DownloadForegroundService? = null

        fun enqueue(
            context: Context,
            episodeId: String,
            animeTitle: String,
            episodeLabel: String,
            resolution: String,
            localFilePath: String,
            urls: List<String>,
            userAgent: String,
        ) {
            val state = TaskState(
                episodeId = episodeId,
                animeTitle = animeTitle,
                episodeLabel = episodeLabel,
                resolution = resolution,
                localFilePath = localFilePath,
                urls = urls,
                userAgent = userAgent,
                status = "queued",
            )
            cancelFlags[episodeId] = AtomicBoolean(false)
            tasks[episodeId] = state
            emitEvent(state.toMap())

            val intent = Intent(context, DownloadForegroundService::class.java).apply {
                action = ACTION_ENQUEUE
                putExtra(EXTRA_EPISODE_ID, episodeId)
            }
            context.startForegroundService(intent)
        }

        fun cancelTask(episodeId: String) {
            cancelFlags[episodeId]?.set(true)
            activeConnections.remove(episodeId)?.let { conn ->
                try {
                    conn.disconnect()
                } catch (_: Exception) {
                }
            }
            val removed = tasks.remove(episodeId)
            if (removed != null) {
                deleteQuietly("${removed.localFilePath}.part")
            }
            emitEvent(
                mapOf(
                    "episodeId" to episodeId,
                    "status" to "cancelled",
                ),
            )
            runningInstance?.onQueueChanged()
        }

        fun cancelAll() {
            val keys = tasks.keys.toList()
            for (episodeId in keys) {
                cancelFlags[episodeId]?.set(true)
                activeConnections.remove(episodeId)?.let { conn ->
                    try {
                        conn.disconnect()
                    } catch (_: Exception) {
                    }
                }
                tasks.remove(episodeId)?.let { task ->
                    deleteQuietly("${task.localFilePath}.part")
                }
                emitEvent(
                    mapOf(
                        "episodeId" to episodeId,
                        "status" to "cancelled",
                    ),
                )
            }
            runningInstance?.onQueueChanged()
        }

        fun getTaskSnapshots(): List<Map<String, Any?>> {
            return tasks.values.map { it.toMap() }
        }

        private fun emitEvent(payload: Map<String, Any?>) {
            val listener = eventListener ?: return
            mainHandler.post {
                try {
                    listener(payload)
                } catch (_: Exception) {
                }
            }
        }

        private fun deleteQuietly(path: String) {
            if (path.isEmpty()) return
            try {
                val file = File(path)
                if (file.exists()) {
                    file.delete()
                }
            } catch (_: Exception) {
            }
        }
    }

    private val executor = Executors.newFixedThreadPool(2)
    private var wakeLock: PowerManager.WakeLock? = null
    private val notificationLock = Any()

    override fun onCreate() {
        super.onCreate()
        runningInstance = this
        ensureNotificationChannel()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Must enter foreground synchronously on every startForegroundService call.
        ensureNotificationChannel()
        startForegroundCompat(buildProgressNotification())

        val episodeId = intent?.getStringExtra(EXTRA_EPISODE_ID)
        if (!episodeId.isNullOrEmpty() && tasks.containsKey(episodeId)) {
            acquireWakeLock()
            executor.submit { runDownload(episodeId) }
        } else {
            onQueueChanged()
        }

        return START_NOT_STICKY
    }

    override fun onDestroy() {
        runningInstance = null
        releaseWakeLock()
        executor.shutdownNow()
        super.onDestroy()
    }

    private fun runDownload(episodeId: String) {
        val task = tasks[episodeId] ?: return
        val cancelFlag = cancelFlags[episodeId] ?: AtomicBoolean(false)
        if (cancelFlag.get()) {
            onQueueChanged()
            return
        }

        task.status = "downloading"
        task.errorMessage = null
        emitEvent(task.toMap())
        updateProgressNotification()

        val partPath = "${task.localFilePath}.part"
        val partFile = File(partPath)
        val finalFile = File(task.localFilePath)
        var downloaded = false

        try {
            finalFile.parentFile?.let { parent ->
                if (!parent.exists()) {
                    parent.mkdirs()
                }
            }

            for (rawUrl in task.urls) {
                if (cancelFlag.get()) return
                var conn: HttpURLConnection? = null
                try {
                    deleteQuietly(partPath)
                    conn = openWithRedirects(rawUrl, task.userAgent, cancelFlag)
                    if (conn == null || cancelFlag.get()) {
                        conn?.disconnect()
                        return
                    }
                    activeConnections[episodeId] = conn

                    val code = conn.responseCode
                    if (code !in 200..299) {
                        continue
                    }

                    val contentLength = conn.contentLengthLong
                    task.totalBytes = if (contentLength > 0L) contentLength else 0L
                    task.receivedBytes = 0L

                    var lastEmitMs = 0L
                    var lastNotifMs = 0L
                    var lastPct = -1

                    conn.inputStream.use { input ->
                        FileOutputStream(partFile).use { output ->
                            val buffer = ByteArray(BUFFER_SIZE)
                            var received = 0L
                            while (true) {
                                if (cancelFlag.get()) {
                                    return
                                }
                                val read = input.read(buffer)
                                if (read == -1) break
                                output.write(buffer, 0, read)
                                received += read
                                task.receivedBytes = received

                                val nowMs = System.currentTimeMillis()
                                val pct = if (task.totalBytes > 0L) {
                                    ((received * 100L) / task.totalBytes).toInt()
                                } else {
                                    -1
                                }
                                val shouldEmit = nowMs - lastEmitMs >= 350L ||
                                    (pct >= 0 && kotlin.math.abs(pct - lastPct) >= 2) ||
                                    (task.totalBytes > 0L && received >= task.totalBytes)
                                if (shouldEmit) {
                                    lastEmitMs = nowMs
                                    lastPct = pct
                                    emitEvent(task.toMap())
                                }
                                if (nowMs - lastNotifMs >= 650L) {
                                    lastNotifMs = nowMs
                                    updateProgressNotification()
                                }
                            }
                            output.flush()
                        }
                    }

                    if (cancelFlag.get()) {
                        deleteQuietly(partPath)
                        return
                    }

                    val size = partFile.length()
                    if (size <= MIN_VALID_BYTES) {
                        deleteQuietly(partPath)
                        continue
                    }

                    if (finalFile.exists()) {
                        finalFile.delete()
                    }
                    val renamed = partFile.renameTo(finalFile)
                    if (!renamed) {
                        partFile.copyTo(finalFile, overwrite = true)
                        partFile.delete()
                    }

                    task.status = "completed"
                    task.receivedBytes = size
                    task.totalBytes = size
                    task.errorMessage = null
                    completedInBatch.incrementAndGet()
                    emitEvent(task.toMap())
                    downloaded = true
                    break
                } catch (_: Exception) {
                    deleteQuietly(partPath)
                    if (cancelFlag.get()) return
                } finally {
                    activeConnections.remove(episodeId)
                    try {
                        conn?.disconnect()
                    } catch (_: Exception) {
                    }
                }
            }

            if (!downloaded && !cancelFlag.get()) {
                deleteQuietly(partPath)
                task.status = "failed"
                task.errorMessage = "Gagal mengunduh dari semua server. Ketuk coba lagi."
                emitEvent(task.toMap())
            }
        } finally {
            activeConnections.remove(episodeId)
            if (cancelFlag.get()) {
                deleteQuietly(partPath)
            }
            onQueueChanged()
        }
    }

    private fun openWithRedirects(
        startUrl: String,
        userAgent: String,
        cancelFlag: AtomicBoolean,
    ): HttpURLConnection? {
        var currentUrl = URL(startUrl)
        repeat(MAX_REDIRECTS + 1) {
            if (cancelFlag.get()) return null
            val conn = (currentUrl.openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = 20_000
                readTimeout = 120_000
                requestMethod = "GET"
                setRequestProperty("User-Agent", userAgent)
            }
            conn.connect()
            val code = conn.responseCode
            if (code == HttpURLConnection.HTTP_MOVED_PERM ||
                code == HttpURLConnection.HTTP_MOVED_TEMP ||
                code == HttpURLConnection.HTTP_SEE_OTHER ||
                code == 307 ||
                code == 308
            ) {
                val location = conn.getHeaderField("Location")
                conn.disconnect()
                if (location.isNullOrEmpty()) {
                    throw IllegalStateException("Redirect tanpa header Location")
                }
                currentUrl = URL(currentUrl, location)
            } else {
                return conn
            }
        }
        throw IllegalStateException("Terlalu banyak redirect")
    }

    private fun onQueueChanged() {
        val activeCount = tasks.values.count { it.status == "queued" || it.status == "downloading" }
        if (activeCount > 0) {
            updateProgressNotification()
            return
        }

        val finishedCount = completedInBatch.getAndSet(0)
        releaseWakeLock()
        if (finishedCount > 0) {
            showCompletionNotification(finishedCount)
        }
        mainHandler.post {
            val stillActive = tasks.values.any { it.status == "queued" || it.status == "downloading" }
            if (!stillActive) {
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
    }

    private fun ensureNotificationChannel() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val existing = manager.getNotificationChannel(CHANNEL_ID)
        if (existing == null) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                CHANNEL_NAME,
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Menampilkan progres unduhan episode di latar belakang"
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        }
    }

    private fun startForegroundCompat(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_PROGRESS_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
        } else {
            startForeground(NOTIFICATION_PROGRESS_ID, notification)
        }
    }

    private fun updateProgressNotification() {
        synchronized(notificationLock) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.notify(NOTIFICATION_PROGRESS_ID, buildProgressNotification())
        }
    }

    private fun buildProgressNotification(): Notification {
        val activeTasks = tasks.values.filter { it.status == "queued" || it.status == "downloading" }
        val activeCount = activeTasks.size

        val title: String
        val text: String
        var maxProgress = 0
        var progress = 0
        var indeterminate = true

        if (activeCount == 1) {
            val task = activeTasks.first()
            title = task.animeTitle.ifEmpty { "AniStreamApp" }
            if (task.totalBytes > 0L) {
                val pct = ((task.receivedBytes * 100L) / task.totalBytes).toInt().coerceIn(0, 100)
                maxProgress = 100
                progress = pct
                indeterminate = false
                text = "${task.episodeLabel} • $pct% (${formatBytes(task.receivedBytes)} / ${formatBytes(task.totalBytes)})"
            } else if (task.receivedBytes > 0L) {
                text = "${task.episodeLabel} • ${formatBytes(task.receivedBytes)}"
            } else {
                text = if (task.status == "queued") {
                    "${task.episodeLabel} • Menunggu antrean..."
                } else {
                    "${task.episodeLabel} • Menyiapkan unduhan..."
                }
            }
        } else if (activeCount > 1) {
            title = "Mengunduh $activeCount episode"
            val totalKnown = activeTasks.filter { it.totalBytes > 0L }
            if (totalKnown.isNotEmpty()) {
                val sumReceived = totalKnown.sumOf { it.receivedBytes }
                val sumTotal = totalKnown.sumOf { it.totalBytes }
                val pct = if (sumTotal > 0L) ((sumReceived * 100L) / sumTotal).toInt().coerceIn(0, 100) else 0
                maxProgress = 100
                progress = pct
                indeterminate = false
                text = "$pct% • ${formatBytes(sumReceived)} / ${formatBytes(sumTotal)}"
            } else {
                val sumReceived = activeTasks.sumOf { it.receivedBytes }
                text = if (sumReceived > 0L) {
                    "Mengunduh... ${formatBytes(sumReceived)}"
                } else {
                    "Menyiapkan unduhan..."
                }
            }
        } else {
            title = "AniStreamApp"
            text = "Memproses unduhan..."
        }

        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(text)
            .setProgress(maxProgress, progress, indeterminate)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(createLaunchPendingIntent())
            .build()
    }

    private fun showCompletionNotification(count: Int) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val notification = Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle("Unduhan selesai")
            .setContentText("$count episode siap ditonton offline")
            .setAutoCancel(true)
            .setContentIntent(createLaunchPendingIntent())
            .build()
        manager.notify(NOTIFICATION_DONE_ID, notification)
    }

    private fun createLaunchPendingIntent(): PendingIntent {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun acquireWakeLock() {
        synchronized(notificationLock) {
            if (wakeLock?.isHeld == true) return
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKELOCK_TAG).apply {
                setReferenceCounted(false)
                acquire(WAKELOCK_TIMEOUT_MS)
            }
        }
    }

    private fun releaseWakeLock() {
        synchronized(notificationLock) {
            try {
                wakeLock?.let {
                    if (it.isHeld) {
                        it.release()
                    }
                }
            } catch (_: Exception) {
            }
            wakeLock = null
        }
    }

    private fun formatBytes(bytes: Long): String {
        if (bytes < 1024L) return "$bytes B"
        val kb = bytes / 1024.0
        if (kb < 1024.0) return String.format("%.0f KB", kb)
        val mb = kb / 1024.0
        if (mb < 1024.0) return String.format("%.1f MB", mb)
        val gb = mb / 1024.0
        return String.format("%.2f GB", gb)
    }
}
