package com.example.mi_musica_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class LyricsNotificationReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        LyricsNotificationManager.dispatchAction(context.applicationContext, action)
    }
}