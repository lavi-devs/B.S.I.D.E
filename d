[1mdiff --git a/android/app/src/main/kotlin/com/example/mi_musica_app/DownloadForegroundService.kt b/android/app/src/main/kotlin/com/example/mi_musica_app/DownloadForegroundService.kt[m
[1mdeleted file mode 100644[m
[1mindex 8997b97..0000000[m
[1m--- a/android/app/src/main/kotlin/com/example/mi_musica_app/DownloadForegroundService.kt[m
[1m+++ /dev/null[m
[36m@@ -1,191 +0,0 @@[m
[31m-package com.example.mi_musica_app[m
[31m-[m
[31m-import android.app.Notification[m
[31m-import android.app.NotificationChannel[m
[31m-import android.app.NotificationManager[m
[31m-import android.app.PendingIntent[m
[31m-import android.app.Service[m
[31m-import android.content.Context[m
[31m-import android.content.Intent[m
[31m-import android.content.pm.ServiceInfo[m
[31m-import android.os.Build[m
[31m-import android.os.IBinder[m
[31m-import android.os.PowerManager[m
[31m-import androidx.core.app.NotificationCompat[m
[31m-import androidx.core.app.ServiceCompat[m
[31m-import androidx.core.content.ContextCompat[m
[31m-[m
[31m-class DownloadForegroundService : Service() {[m
[31m-[m
[31m-    private var wakeLock: PowerManager.WakeLock? = null[m
[31m-[m
[31m-    companion object {[m
[31m-        private const val CHANNEL_ID = "mi_musica_downloads_channel"[m
[31m-        private const val NOTIFICATION_ID = 4201[m
[31m-        private const val EXTRA_TITLE = "extra_title"[m
[31m-        private const val EXTRA_ACTIVE_COUNT = "extra_active_count"[m
[31m-        private const val EXTRA_PROGRESS = "extra_progress"[m
[31m-[m
[31m-        @Volatile[m
[31m-        private var instance: DownloadForegroundService? = null[m
[31m-[m
[31m-        @Volatile[m
[31m-        private var lastUpdateMs: Long = 0L[m
[31m-[m
[31m-        fun startOrUpdate(context: Context, title: String, activeCount: Int, progress: Int) {[m
[31m-            val running = instance[m
[31m-            if (running != null) {[m
[31m-                running.updateNotification(title, activeCount, progress)[m
[31m-                return[m
[31m-            }[m
[31m-[m
[31m-            val intent = Intent(context, DownloadForegroundService::class.java).apply {[m
[31m-                putExtra(EXTRA_TITLE, title)[m
[31m-                putExtra(EXTRA_ACTIVE_COUNT, activeCount)[m
[31m-                putExtra(EXTRA_PROGRESS, progress)[m
[31m-            }[m
[31m-            try {[m
[31m-                ContextCompat.startForegroundService(context, intent)[m
[31m-            } catch (_: Exception) {[m
[31m-            }[m
[31m-        }[m
[31m-[m
[31m-        fun updateProgressThrottled(title: String, activeCount: Int, progress: Int) {[m
[31m-            val now = System.currentTimeMillis()[m
[31m-            if (now - lastUpdateMs < 400L) return[m
[31m-            lastUpdateMs = now[m
[31m-            instance?.updateNotification(title, activeCount, progress)[m
[31m-        }[m
[31m-[m
[31m-        fun stop(context: Context) {[m
[31m-            val running = instance[m
[31m-            if (running != null) {[m
[31m-                running.stopServiceSafely()[m
[31m-            } else {[m
[31m-                try {[m
[31m-                    context.stopService(Intent(context, DownloadForegroundService::class.java))[m
[31m-                } catch (_: Exception) {[m
[31m-                }[m
[31m-            }[m
[31m-        }[m
[31m-    }[m
[31m-[m
[31m-    override fun onCreate() {[m
[31m-        super.onCreate()[m
[31m-        instance = this[m
[31m-        createNotificationChannel()[m
[31m-        acquireWakeLock()[m
[31m-    }[m
[31m-[m
[31m-    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {[m
[31m-        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Preparando descarga..."[m
[31m-        val activeCount = intent?.getIntExtra(EXTRA_ACTIVE_COUNT, 1) ?: 1[m
[31m-        val progress = intent?.getIntExtra(EXTRA_PROGRESS, -1) ?: -1[m
[31m-[m
[31m-        val notification = buildNotification(title, activeCount, progress)[m
[31m-        val serviceType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {[m
[31m-            ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC[m
[31m-        } else {[m
[31m-            0[m
[31m-        }[m
[31m-[m
[31m-        ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, serviceType)[m
[31m-        return START_NOT_STICKY[m
[31m-    }[m
[31m-[m
[31m-    override fun onDestroy() {[m
[31m-        instance = null[m
[31m-        releaseWakeLock()[m
[31m-        super.onDestroy()[m
[31m-    }[m
[31m-[m
[31m-    override fun onBind(intent: Intent?): IBinder? = null[m
[31m-[m
[31m-    private fun stopServiceSafely() {[m
[31m-        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)[m
[31m-        stopSelf()[m
[31m-    }[m
[31m-[m
[31m-    private fun updateNotification(title: String, activeCount: Int, progress: Int) {[m
[31m-        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager[m
[31m-        manager.notify(NOTIFICATION_ID, buildNotification(title, activeCount, progress))[m
[31m-    }[m
[31m-[m
[31m-    private fun buildNotification(title: String, activeCount: Int, progress: Int): Notification {[m
[31m-        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)[m
[31m-        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {[m
[31m-            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE[m
[31m-        } else {[m
[31m-            PendingIntent.FLAG_UPDATE_CURRENT[m
[31m-        }[m
[31m-        val contentIntent = launchIntent?.let {[m
[31m-            PendingIntent.getActivity(this, 0, it, pendingFlags)[m
[31m-        }[m
[31m-[m
[31m-        val headerText = if (activeCount > 1) {[m
[31m-            "Descargando música ($activeCount a la vez)"[m
[31m-        } else {[m
[31m-            "Descargando música"[m
[31m-        }[m
[31m-[m
[31m-        val builder = NotificationCompat.Builder(this, CHANNEL_ID)[m
[31m-            .setSmallIcon(applicationInfo.icon)[m
[31m-            .setContentTitle(headerText)[m
[31m-            .setContentText(title)[m
[31m-            .setOngoing(true)[m
[31m-            .setOnlyAlertOnce(true)[m
[31m-            .setSilent(true)[m
[31m-            .setPriority(NotificationCompat.PRIORITY_LOW)[m
[31m-            .setCategory(NotificationCompat.CATEGORY_PROGRESS)[m
[31m-[m
[31m-        if (contentIntent != null) {[m
[31m-            builder.setContentIntent(contentIntent)[m
[31m-        }[m
[31m-[m
[31m-        if (progress in 0..100) {[m
[31m-            builder.setProgress(100, progress, false)[m
[31m-        } else {[m
[31m-            builder.setProgress(100, 0, true)[m
[31m-        }[m
[31m-[m
[31m-        return builder.build()[m
[31m-    }[m
[31m-[m
[31m-    private fun createNotificationChannel() {[m
[31m-        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {[m
[31m-            val channel = NotificationChannel([m
[31m-                CHANNEL_ID,[m
[31m-                "Descargas en segundo plano",[m
[31m-                NotificationManager.IMPORTANCE_LOW[m
[31m-            ).apply {[m
[31m-                description = "Mantiene activas las descargas de canciones al salir de la app"[m
[31m-                setShowBadge(false)[m
[31m-            }[m
[31m-            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager[m
[31m-            manager.createNotificationChannel(channel)[m
[31m-        }[m
[31m-    }[m
[31m-[m
[31m-    private fun acquireWakeLock() {[m
[31m-        try {[m
[31m-            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager[m
[31m-            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "MiMusica::DownloadWakeLock")[m
[31m-                .apply {[m
[31m-                    setReferenceCounted(false)[m
[31m-                    acquire(60 * 60 * 1000L) // Máximo 1 hora por seguridad[m
[31m-                }[m
[31m-        } catch (_: Exception) {[m
[31m-        }[m
[31m-    }[m
[31m-[m
[31m-    private fun releaseWakeLock() {[m
[31m-        try {[m
[31m-            if (wakeLock?.isHeld == true) {[m
[31m-                wakeLock?.release()[m
[31m-            }[m
[31m-        } catch (_: Exception) {[m
[31m-        } finally {[m
[31m-            wakeLock = null[m
[31m-        }[m
[31m-    }[m
[31m-}[m
\ No newline at end of file[m
[1mdiff --git a/android/app/src/main/kotlin/com/example/mi_musica_app/LyricsNotificationManager.kt b/android/app/src/main/kotlin/com/example/mi_musica_app/LyricsNotificationManager.kt[m
[1mdeleted file mode 100644[m
[1mindex 85e2002..0000000[m
[1m--- a/android/app/src/main/kotlin/com/example/mi_musica_app/LyricsNotificationManager.kt[m
[1m+++ /dev/null[m
[36m@@ -1,125 +0,0 @@[m
[31m-package com.example.mi_musica_app[m
[31m-[m
[31m-import android.app.NotificationChannel[m
[31m-import android.app.NotificationManager[m
[31m-import android.app.PendingIntent[m
[31m-import android.content.Context[m
[31m-import android.content.Intent[m
[31m-import android.os.Build[m
[31m-import android.view.View[m
[31m-import android.widget.RemoteViews[m
[31m-import androidx.core.app.NotificationCompat[m
[31m-[m
[31m-object LyricsNotificationManager {[m
[31m-    private const val CHANNEL_ID = "com.mimusica.app.channel.lyrics"[m
[31m-    private const val CHANNEL_NAME = "Letra sincronizada"[m
[31m-    private const val NOTIFICATION_ID = 9002[m
[31m-[m
[31m-    const val ACTION_PREV = "com.example.mi_musica_app.LYRICS_PREV"[m
[31m-    const val ACTION_PLAY_PAUSE = "com.example.mi_musica_app.LYRICS_PLAY_PAUSE"[m
[31m-    const val ACTION_NEXT = "com.example.mi_musica_app.LYRICS_NEXT"[m
[31m-    const val ACTION_CLOSE = "com.example.mi_musica_app.LYRICS_CLOSE"[m
[31m-[m
[31m-    @Volatile[m
[31m-    var onActionFromNotification: ((String) -> Unit)? = null[m
[31m-[m
[31m-    private fun ensureChannel(context: Context) {[m
[31m-        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {[m
[31m-            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager[m
[31m-            if (manager.getNotificationChannel(CHANNEL_ID) == null) {[m
[31m-                val channel = NotificationChannel([m
[31m-                    CHANNEL_ID,[m
[31m-                    CHANNEL_NAME,[m
[31m-                    NotificationManager.IMPORTANCE_LOW[m
[31m-                ).apply {[m
[31m-                    description = "Muestra la letra sincronizada con controles arriba"[m
[31m-                    setShowBadge(false)[m
[31m-                    setSound(null, null)[m
[31m-                    enableVibration(false)[m
[31m-                }[m
[31m-                manager.createNotificationChannel(channel)[m
[31m-            }[m
[31m-        }[m
[31m-    }[m
[31m-[m
[31m-    private fun buildActionIntent(context: Context, action: String, requestCode: Int): PendingIntent {[m
[31m-        val intent = Intent(context, LyricsNotificationReceiver::class.java).apply {[m
[31m-            this.action = action[m
[31m-        }[m
[31m-        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE[m
[31m-        return PendingIntent.getBroadcast(context, requestCode, intent, flags)[m
[31m-    }[m
[31m-[m
[31m-    fun showOrUpdate([m
[31m-        context: Context,[m
[31m-        songHeader: String,[m
[31m-        prevLine: String,[m
[31m-        currentLine: String,[m
[31m-        nextLine: String,[m
[31m-        isPlaying: Boolean[m
[31m-    ) {[m
[31m-        ensureChannel(context)[m
[31m-[m
[31m-        val remoteViews = RemoteViews(context.packageName, R.layout.notification_lyrics_expanded).apply {[m
[31m-            setTextViewText(R.id.tv_song_header, songHeader)[m
[31m-[m
[31m-            if (prevLine.isBlank()) {[m
[31m-                setViewVisibility(R.id.tv_lyric_prev, View.GONE)[m
[31m-            } else {[m
[31m-                setViewVisibility(R.id.tv_lyric_prev, View.VISIBLE)[m
[31m-                setTextViewText(R.id.tv_lyric_prev, prevLine)[m
[31m-            }[m
[31m-[m
[31m-            setTextViewText(R.id.tv_lyric_current, currentLine)[m
[31m-[m
[31m-            if (nextLine.isBlank()) {[m
[31m-                setViewVisibility(R.id.tv_lyric_next, View.GONE)[m
[31m-            } else {[m
[31m-                setViewVisibility(R.id.tv_lyric_next, View.VISIBLE)[m
[31m-                setTextViewText(R.id.tv_lyric_next, nextLine)[m
[31m-            }[m
[31m-[m
[31m-            setImageViewResource([m
[31m-                R.id.btn_play_pause,[m
[31m-                if (isPlaying) R.drawable.ic_notif_pause else R.drawable.ic_notif_play[m
[31m-            )[m
[31m-[m
[31m-            setOnClickPendingIntent(R.id.btn_prev, buildActionIntent(context, ACTION_PREV, 101))[m
[31m-            setOnClickPendingIntent(R.id.btn_play_pause, buildActionIntent(context, ACTION_PLAY_PAUSE, 102))[m
[31m-            setOnClickPendingIntent(R.id.btn_next, buildActionIntent(context, ACTION_NEXT, 103))[m
[31m-            setOnClickPendingIntent(R.id.btn_close_lyrics, buildActionIntent(context, ACTION_CLOSE, 104))[m
[31m-        }[m
[31m-[m
[31m-        val notification = NotificationCompat.Builder(context, CHANNEL_ID)[m
[31m-            .setSmallIcon(R.drawable.ic_lyrics_on)[m
[31m-            .setCustomContentView(remoteViews)[m
[31m-            .setCustomBigContentView(remoteViews)[m
[31m-            .setOnlyAlertOnce(true)[m
[31m-            .setSilent(true)[m
[31m-            .setOngoing(false)[m
[31m-            .setAutoCancel(false)[m
[31m-            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)[m
[31m-            .setDeleteIntent(buildActionIntent(context, ACTION_CLOSE, 105))[m
[31m-            .build()[m
[31m-[m
[31m-        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager[m
[31m-        manager.notify(NOTIFICATION_ID, notification)[m
[31m-    }[m
[31m-[m
[31m-    fun hide(context: Context) {[m
[31m-        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager[m
[31m-        manager.cancel(NOTIFICATION_ID)[m
[31m-    }[m
[31m-[m
[31m-    fun dispatchAction(context: Context, action: String) {[m
[31m-        when (action) {[m
[31m-            ACTION_PREV -> onActionFromNotification?.invoke("prev")[m
[31m-            ACTION_PLAY_PAUSE -> onActionFromNotification?.invoke("play_pause")[m
[31m-            ACTION_NEXT -> onActionFromNotification?.invoke("next")[m
[31m-            ACTION_CLOSE -> {[m
[31m-                hide(context)[m
[31m-                onActionFromNotification?.invoke("close")[m
[31m-            }[m
[31m-        }[m
[31m-    }[m
[31m-}[m
\ No newline at end of file[m
[1mdiff --git a/android/app/src/main/kotlin/com/example/mi_musica_app/LyricsNotificationReceiver.kt b/android/app/src/main/kotlin/com/example/mi_musica_app/LyricsNotificationReceiver.kt[m
[1mdeleted file mode 100644[m
[1mindex 6c648c9..0000000[m
[1m--- a/android/app/src/main/kotlin/com/example/mi_musica_app/LyricsNotificationReceiver.kt[m
[1m+++ /dev/null[m
[36m@@ -1,12 +0,0 @@[m
[31m-package com.example.mi_musica_app[m
[31m-[m
[31m-import android.content.BroadcastReceiver[m
[31m-import android.content.Context[m
[31m-import android.content.Intent[m
[31m-[m
[31m-class LyricsNotificationReceiver : BroadcastReceiver() {[m
[31m-    override fun onReceive(context: Context, intent: Intent?) {[m
[31m-        val action = intent?.action ?: return[m
[31m-        LyricsNotificationManager.dispatchAction(context.applicationContext, action)[m
[31m-    }[m
[31m-}[m
\ No newline at end of file[m
[1mdiff --git a/android/app/src/main/kotlin/com/example/mi_musica_app/MainActivity.kt b/android/app/src/main/kotlin/com/example/mi_musica_app/MainActivity.kt[m
[1mdeleted file mode 100644[m
[1mindex 1f37cd3..0000000[m
[1m--- a/android/app/src/main/kotlin/com/example/mi_musica_app/MainActivity.kt[m
[1m+++ /dev/null[m
[36m@@ -1,219 +0,0 @@[m
[31m-package com.example.mi_musica_app[m
[31m-[m
[31m-import android.os.Handler[m
[31m-import android.os.Looper[m
[31m-import com.ryanheise.audioservice.AudioServiceActivity[m
[31m-import com.yausername.youtubedl_android.YoutubeDL[m
[31m-import com.yausername.youtubedl_android.YoutubeDLRequest[m
[31m-import io.flutter.embedding.engine.FlutterEngine[m
[31m-import io.flutter.plugin.common.MethodChannel[m
[31m-import java.util.concurrent.Executors[m
[31m-import java.util.concurrent.atomic.AtomicInteger[m
[31m-[m
[31m-class MainActivity : AudioServiceActivity() {[m
[31m-    private val channelName = "mi_musica/yt_dlp"[m
[31m-    private val lyricsChannelName = "mi_musica/lyrics_notification"[m
[31m-    private val executor = Executors.newCachedThreadPool()[m
[31m-    private val mainHandler = Handler(Looper.getMainLooper())[m
[31m-    private val activeDownloads = AtomicInteger(0)[m
[31m-[m
[31m-    @Volatile[m
[31m-    private var isYtDlpInitialized = false[m
[31m-[m
[31m-    @Volatile[m
[31m-    private var isBatchSessionActive = false[m
[31m-[m
[31m-    private val initLock = Any()[m
[31m-[m
[31m-    private val stopServiceRunnable = Runnable {[m
[31m-        if (!isBatchSessionActive && activeDownloads.get() <= 0) {[m
[31m-            DownloadForegroundService.stop(applicationContext)[m
[31m-        }[m
[31m-    }[m
[31m-[m
[31m-    private fun ensureInitialized() {[m
[31m-        if (isYtDlpInitialized) return[m
[31m-        synchronized(initLock) {[m
[31m-            if (!isYtDlpInitialized) {[m
[31m-                YoutubeDL.getInstance().init(applicationContext)[m
[31m-                isYtDlpInitialized = true[m
[31m-            }[m
[31m-        }[m
[31m-    }[m
[31m-[m
[31m-    private fun scheduleServiceStopIfIdle() {[m
[31m-        mainHandler.removeCallbacks(stopServiceRunnable)[m
[31m-        // Margen de 4 segundos para no apagar el servicio entre canción y canción de un lote[m
[31m-        mainHandler.postDelayed(stopServiceRunnable, 4000L)[m
[31m-    }[m
[31m-[m
[31m-    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {[m
[31m-        super.configureFlutterEngine(flutterEngine)[m
[31m-[m
[31m-        // Canal 1: Notificación personalizada de letra sincronizada[m
[31m-        val lyricsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, lyricsChannelName)[m
[31m-        LyricsNotificationManager.onActionFromNotification = { actionName ->[m
[31m-            mainHandler.post {[m
[31m-                lyricsChannel.invokeMethod("onAction", actionName)[m
[31m-            }[m
[31m-        }[m
[31m-[m
[31m-        lyricsChannel.setMethodCallHandler { call, result ->[m
[31m-            when (call.method) {[m
[31m-                "showOrUpdate" -> {[m
[31m-                    val songHeader = call.argument<String>("songHeader") ?: "B.S.I.D.E."[m
[31m-                    val prevLine = call.argument<String>("prevLine") ?: ""[m
[31m-                    val currentLine = call.argument<String>("currentLine") ?: ""[m
[31m-                    val nextLine = call.argument<String>("nextLine") ?: ""[m
[31m-                    val isPlaying = call.argument<Boolean>("isPlaying") ?: false[m
[31m-[m
[31m-                    LyricsNotificationManager.showOrUpdate([m
[31m-                        applicationContext,[m
[31m-                        songHeader = songHeader,[m
[31m-                        prevLine = prevLine,[m
[31m-                        currentLine = currentLine,[m
[31m-                        nextLine = nextLine,[m
[31m-                        isPlaying = isPlaying[m
[31m-                    )[m
[31m-                    result.success(true)[m
[31m-                }[m
[31m-[m
[31m-                "hide" -> {[m
[31m-                    LyricsNotificationManager.hide(applicationContext)[m
[31m-                    result.success(true)[m
[31m-                }[m
[31m-[m
[31m-                else -> result.notImplemented()[m
[31m-            }[m
[31m-        }[m
[31m-[m
[31m-        // Canal 2: Motor de descargas yt-dlp[m
[31m-        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)[m
[31m-[m
[31m-        channel.setMethodCallHandler { call, result ->[m
[31m-            when (call.method) {[m
[31m-                "beginBackgroundSession" -> {[m
[31m-                    isBatchSessionActive = true[m
[31m-                    mainHandler.removeCallbacks(stopServiceRunnable)[m
[31m-                    val total = call.argument<Int>("total") ?: 1[m
[31m-                    DownloadForegroundService.startOrUpdate([m
[31m-                        applicationContext,[m
[31m-                        "Preparando descarga de $total canciones...",[m
[31m-                        total,[m
[31m-                        -1[m
[31m-                    )[m
[31m-                    result.success(true)[m
[31m-                }[m
[31m-[m
[31m-                "endBackgroundSession" -> {[m
[31m-                    isBatchSessionActive = false[m
[31m-                    if (activeDownloads.get() <= 0) {[m
[31m-                        scheduleServiceStopIfIdle()[m
[31m-                    }[m
[31m-                    result.success(true)[m
[31m-                }[m
[31m-[m
[31m-                "download" -> {[m
[31m-                    val songId = call.argument<String>("songId")[m
[31m-                    val queryOrUrl = call.argument<String>("queryOrUrl")[m
[31m-                    val outputPath = call.argument<String>("outputPath")[m
[31m-                    val songTitle = call.argument<String>("songTitle") ?: "Descargando canción..."[m
[31m-[m
[31m-                    if (songId == null || queryOrUrl == null || outputPath == null) {[m
[31m-                        result.error("INVALID_ARGS", "Faltan argumentos para la descarga", null)[m
[31m-                        return@setMethodCallHandler[m
[31m-                    }[m
[31m-[m
[31m-                    mainHandler.removeCallbacks(stopServiceRunnable)[m
[31m-                    val currentActive = activeDownloads.incrementAndGet()[m
[31m-                    DownloadForegroundService.startOrUpdate([m
[31m-                        applicationContext,[m
[31m-                        songTitle,[m
[31m-                        currentActive,[m
[31m-                        -1[m
[31m-                    )[m
[31m-[m
[31m-                    executor.execute {[m
[31m-                        try {[m
[31m-                            ensureInitialized()[m
[31m-[m
[31m-                            val request = YoutubeDLRequest(queryOrUrl)[m
[31m-                            request.addOption("-f", "ba[ext=m4a]/ba")[m
[31m-                            request.addOption("-o", outputPath)[m
[31m-                            request.addOption("--no-playlist")[m
[31m-                            request.addOption("--no-part")[m
[31m-                            request.addOption("--force-overwrites")[m
[31m-                            request.addOption("--no-warnings")[m
[31m-[m
[31m-                            YoutubeDL.getInstance().execute(request, songId) { progress, _, _ ->[m
[31m-                                if (progress >= 0f) {[m
[31m-                                    DownloadForegroundService.updateProgressThrottled([m
[31m-                                        songTitle,[m
[31m-                                        activeDownloads.get().coerceAtLeast(1),[m
[31m-                                        progress.toInt().coerceIn(0, 100)[m
[31m-                                    )[m
[31m-                                    runOnUiThread {[m
[31m-                                        channel.invokeMethod([m
[31m-                                         