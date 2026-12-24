package io.github.lavidevs.bside

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class LyricsNotificationReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        LyricsNotificationManager.dispatchAction(context.applicationContext, action)
    }
}