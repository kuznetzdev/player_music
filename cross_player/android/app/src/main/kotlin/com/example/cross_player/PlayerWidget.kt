package com.example.cross_player

import android.app.Activity
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.widget.RemoteViews
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel

class SmallWidget : PlayerWidget()
class WideWidget : PlayerWidget()

open class PlayerWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        render(context, this is WideWidget, manager, ids)
    }

    companion object {
        var channel: MethodChannel? = null
        var pending: String? = null
        private var song = "Волна"
        private var artist = "Открыть плеер"
        private var playing = false

        fun update(context: Context, title: String?, subtitle: String?, active: Boolean) {
            song = title?.take(256) ?: "Волна"
            artist = subtitle?.take(256) ?: "Открыть плеер"
            playing = active
            val manager = AppWidgetManager.getInstance(context) ?: return
            for (provider in listOf(SmallWidget::class.java, WideWidget::class.java)) {
                val ids = manager.getAppWidgetIds(ComponentName(context, provider))
                if (ids.isNotEmpty()) render(context, provider == WideWidget::class.java, manager, ids)
            }
        }

        private fun render(context: Context, wide: Boolean, manager: AppWidgetManager, ids: IntArray) {
            val views = RemoteViews(context.packageName, if (wide) R.layout.widget_wide else R.layout.widget_small)
            val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            val open = Intent(context, MainActivity::class.java)
            views.setOnClickPendingIntent(R.id.panel, PendingIntent.getActivity(context, 0, open, flags))
            if (wide) {
                views.setTextViewText(R.id.song, song)
                views.setTextViewText(R.id.artist, artist)
            }
            views.setImageViewResource(R.id.play, if (playing) R.drawable.widget_pause else R.drawable.widget_play)
            views.setContentDescription(R.id.play, if (playing) "Пауза" else "Воспроизвести")
            for ((id, action) in listOf(R.id.prev to "previous", R.id.play to "toggle", R.id.next to "next")) {
                val intent = Intent(context, WidgetControlActivity::class.java).setAction(action)
                views.setOnClickPendingIntent(id, PendingIntent.getActivity(context, id, intent, flags))
            }
            manager.updateAppWidget(ids, views)
        }
    }
}

class WidgetControlActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val command = intent.action
        val channel = PlayerWidget.channel
        if (channel == null) {
            PlayerWidget.pending = command
            startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } else {
            channel.invokeMethod("control", command)
        }
        finish()
    }
}

class WidgetPlugin : FlutterPlugin {
    private lateinit var channel: MethodChannel

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "dev.kuznetz.volna/widgets")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "ready" -> {
                    PlayerWidget.channel = channel
                    result.success(PlayerWidget.pending)
                    PlayerWidget.pending = null
                }
                "update" -> {
                    PlayerWidget.update(binding.applicationContext, call.argument("title"),
                        call.argument("artist"), call.argument<Boolean>("playing") == true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        if (PlayerWidget.channel === channel) {
            PlayerWidget.channel = null
            PlayerWidget.update(binding.applicationContext, null, null, false)
        }
    }
}
