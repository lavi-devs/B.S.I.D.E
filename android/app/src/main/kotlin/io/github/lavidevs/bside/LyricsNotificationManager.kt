package io.github.lavidevs.bside

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat

object LyricsNotificationManager {
    private const val CHANNEL_ID = "io.github.lavidevs.bside.channel.lyrics"
    private const val CHANNEL_NAME = "Letra sincronizada"
    private const val NOTIFICATION_ID = 9002

    const val ACTION_PREV = "io.github.lavidevs.bside.LYRICS_PREV"
    const val ACTION_PLAY_PAUSE = "io.github.lavidevs.bside.LYRICS_PLAY_PAUSE"
    const val ACTION_NEXT = "io.github.lavidevs.bside.LYRICS_NEXT"
    const val ACTION_CLOSE = "io.github.lavidevs.bside.LYRICS_CLOSE"

    @Volatile
    var onActionFromNotification: ((String) -> Unit)? = null

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (manager.getNotificationChannel(CHANNEL_ID) == null) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    CHANNEL_NAME,
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Muestra la letra sincronizada con controles arriba"
                    setShowBadge(false)
                    setSound(null, null)
                    enableVibration(false)
                }
                manager.createNotificationChannel(channel)
            }
        }
    }

    private fun buildActionIntent(context: Context, action: String, requestCode: Int): PendingIntent {
        val intent = Intent(context, LyricsNotificationReceiver::class.java).apply {
            this.action = action
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getBroadcast(context, requestCode, intent, flags)
    }

    fun showOrUpdate(
        context: Context,
        songHeader: String,
        prevLine: String,
        currentLine: String,
        nextLine: String,
        isPlaying: Boolean
    ) {
        ensureChannel(context)

        val remoteViews = RemoteViews(context.packageName, R.layout.notification_lyrics_expanded).apply {
            setTextViewText(R.id.tv_song_header, songHeader)

            if (prevLine.isBlank()) {
                setViewVisibility(R.id.tv_lyric_prev, View.GONE)
            } else {
                setViewVisibility(R.id.tv_lyric_prev, View.VISIBLE)
                setTextViewText(R.id.tv_lyric_prev, prevLine)
            }

            setTextViewText(R.id.tv_lyric_current, currentLine)

            if (nextLine.isBlank()) {
                setViewVisibility(R.id.tv_lyric_next, View.GONE)
            } else {
                setViewVisibility(R.id.tv_lyric_next, View.VISIBLE)
                setTextViewText(R.id.tv_lyric_next, nextLine)
            }

            setImageViewResource(
                R.id.btn_play_pause,
                if (isPlaying) R.drawable.ic_notif_pause else R.drawable.ic_notif_play
            )

            setOnClickPendingIntent(R.id.btn_prev, buildActionIntent(context, ACTION_PREV, 101))
            setOnClickPendingIntent(R.id.btn_play_pause, buildActionIntent(context, ACTION_PLAY_PAUSE, 102))
            setOnClickPendingIntent(R.id.btn_next, buildActionIntent(context, ACTION_NEXT, 103))
            setOnClickPendingIntent(R.id.btn_close_lyrics, buildActionIntent(context, ACTION_CLOSE, 104))
        }

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_lyrics_on)
            .setCustomContentView(remoteViews)
            .setCustomBigContentView(remoteViews)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setOngoing(false)
            .setAutoCancel(false)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setDeleteIntent(buildActionIntent(context, ACTION_CLOSE, 105))
            .build()

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(NOTIFICATION_ID, notification)
    }

    fun hide(context: Context) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(NOTIFICATION_ID)
    }

    fun dispatchAction(context: Context, action: String) {
        when (action) {
            ACTION_PREV -> onActionFromNotification?.invoke("prev")
            ACTION_PLAY_PAUSE -> onActionFromNotification?.invoke("play_pause")
            ACTION_NEXT -> onActionFromNotification?.invoke("next")
            ACTION_CLOSE -> {
                hide(context)
                onActionFromNotification?.invoke("close")
            }
        }
    }
}