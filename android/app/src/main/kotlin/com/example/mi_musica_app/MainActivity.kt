package com.example.mi_musica_app

import android.os.Handler
import android.os.Looper
import com.ryanheise.audioservice.AudioServiceActivity
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

class MainActivity : AudioServiceActivity() {
    private val channelName = "mi_musica/yt_dlp"
    private val lyricsChannelName = "mi_musica/lyrics_notification"
    private val executor = Executors.newCachedThreadPool()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val activeDownloads = AtomicInteger(0)

    @Volatile
    private var isYtDlpInitialized = false

    @Volatile
    private var isBatchSessionActive = false

    private val initLock = Any()

    private val stopServiceRunnable = Runnable {
        if (!isBatchSessionActive && activeDownloads.get() <= 0) {
            DownloadForegroundService.stop(applicationContext)
        }
    }

    private fun ensureInitialized() {
        if (isYtDlpInitialized) return
        synchronized(initLock) {
            if (!isYtDlpInitialized) {
                YoutubeDL.getInstance().init(applicationContext)
                isYtDlpInitialized = true
            }
        }
    }

    private fun scheduleServiceStopIfIdle() {
        mainHandler.removeCallbacks(stopServiceRunnable)
        // Margen de 4 segundos para no apagar el servicio entre canción y canción de un lote
        mainHandler.postDelayed(stopServiceRunnable, 4000L)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Canal 1: Notificación personalizada de letra sincronizada
        val lyricsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, lyricsChannelName)
        LyricsNotificationManager.onActionFromNotification = { actionName ->
            mainHandler.post {
                lyricsChannel.invokeMethod("onAction", actionName)
            }
        }

        lyricsChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "showOrUpdate" -> {
                    val songHeader = call.argument<String>("songHeader") ?: "B.S.I.D.E."
                    val prevLine = call.argument<String>("prevLine") ?: ""
                    val currentLine = call.argument<String>("currentLine") ?: ""
                    val nextLine = call.argument<String>("nextLine") ?: ""
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: false

                    LyricsNotificationManager.showOrUpdate(
                        applicationContext,
                        songHeader = songHeader,
                        prevLine = prevLine,
                        currentLine = currentLine,
                        nextLine = nextLine,
                        isPlaying = isPlaying
                    )
                    result.success(true)
                }

                "hide" -> {
                    LyricsNotificationManager.hide(applicationContext)
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }

        // Canal 2: Motor de descargas yt-dlp
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "beginBackgroundSession" -> {
                    isBatchSessionActive = true
                    mainHandler.removeCallbacks(stopServiceRunnable)
                    val total = call.argument<Int>("total") ?: 1
                    DownloadForegroundService.startOrUpdate(
                        applicationContext,
                        "Preparando descarga de $total canciones...",
                        total,
                        -1
                    )
                    result.success(true)
                }

                "endBackgroundSession" -> {
                    isBatchSessionActive = false
                    if (activeDownloads.get() <= 0) {
                        scheduleServiceStopIfIdle()
                    }
                    result.success(true)
                }

                "download" -> {
                    val songId = call.argument<String>("songId")
                    val queryOrUrl = call.argument<String>("queryOrUrl")
                    val outputPath = call.argument<String>("outputPath")
                    val songTitle = call.argument<String>("songTitle") ?: "Descargando canción..."

                    if (songId == null || queryOrUrl == null || outputPath == null) {
                        result.error("INVALID_ARGS", "Faltan argumentos para la descarga", null)
                        return@setMethodCallHandler
                    }

                    mainHandler.removeCallbacks(stopServiceRunnable)
                    val currentActive = activeDownloads.incrementAndGet()
                    DownloadForegroundService.startOrUpdate(
                        applicationContext,
                        songTitle,
                        currentActive,
                        -1
                    )

                    executor.execute {
                        try {
                            ensureInitialized()

                            val request = YoutubeDLRequest(queryOrUrl)
                            request.addOption("-f", "ba[ext=m4a]/ba")
                            request.addOption("-o", outputPath)
                            request.addOption("--no-playlist")
                            request.addOption("--no-part")
                            request.addOption("--force-overwrites")
                            request.addOption("--no-warnings")

                            YoutubeDL.getInstance().execute(request, songId) { progress, _, _ ->
                                if (progress >= 0f) {
                                    DownloadForegroundService.updateProgressThrottled(
                                        songTitle,
                                        activeDownloads.get().coerceAtLeast(1),
                                        progress.toInt().coerceIn(0, 100)
                                    )
                                    runOnUiThread {
                                        channel.invokeMethod(
                                            "onProgress",
                                            mapOf(
                                                "songId" to songId,
                                                "progress" to (progress / 100.0)
                                            )
                                        )
                                    }
                                }
                            }

                            runOnUiThread { result.success(true) }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("YT_DLP_ERROR", e.message ?: "Error desconocido", null)
                            }
                        } finally {
                            val remaining = activeDownloads.decrementAndGet().coerceAtLeast(0)
                            if (remaining == 0 && !isBatchSessionActive) {
                                scheduleServiceStopIfIdle()
                            } else if (remaining > 0) {
                                DownloadForegroundService.startOrUpdate(
                                    applicationContext,
                                    "Continuando descargas...",
                                    remaining,
                                    -1
                                )
                            }
                        }
                    }
                }

                "cancel" -> {
                    val songId = call.argument<String>("songId")
                    if (songId != null) {
                        executor.execute {
                            try {
                                YoutubeDL.getInstance().destroyProcessById(songId)
                            } catch (_: Exception) {
                            }
                        }
                    }
                    result.success(true)
                }

                "update" -> {
                    executor.execute {
                        try {
                            ensureInitialized()
                            val status = YoutubeDL.getInstance().updateYoutubeDL(applicationContext)
                            runOnUiThread { result.success(status?.name ?: "DONE") }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("UPDATE_ERROR", e.message ?: "Error al actualizar", null)
                            }
                        }
                    }
                }

                else -> result.notImplemented()
            }
        }
    }
}