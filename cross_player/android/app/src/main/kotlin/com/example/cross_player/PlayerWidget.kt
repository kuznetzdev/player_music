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

class SoloWidget : PlayerWidget()
class CardWidget : PlayerWidget()
class TalkWidget : PlayerWidget()
class SmallWidget : PlayerWidget()
class WideWidget : PlayerWidget()

open class PlayerWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        render(context, layouts.getValue(javaClass), manager, ids)
    }

    companion object {
        private val layouts = mapOf<Class<out PlayerWidget>, Int>(
            SoloWidget::class.java to R.layout.widget_solo,
            SmallWidget::class.java to R.layout.widget_small,
            WideWidget::class.java to R.layout.widget_wide,
            CardWidget::class.java to R.layout.widget_card,
            TalkWidget::class.java to R.layout.widget_talk
        )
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
            for ((provider, layout) in layouts) {
                val ids = manager.getAppWidgetIds(ComponentName(context, provider))
                if (ids.isNotEmpty()) render(context, layout, manager, ids)
            }
        }

        private fun render(context: Context, layout: Int, manager: AppWidgetManager, ids: IntArray) {
            val views = RemoteViews(context.packageName, layout)
            val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            val open = Intent(context, MainActivity::class.java)
            views.setOnClickPendingIntent(R.id.panel, PendingIntent.getActivity(context, 0, open, flags))
            if (layout != R.layout.widget_small && layout != R.layout.widget_solo) {
                views.setTextViewText(R.id.song, song)
                views.setTextViewText(R.id.artist, artist)
            }
            views.setImageViewResource(R.id.play, if (playing) R.drawable.widget_pause else R.drawable.widget_play)
            views.setContentDescription(R.id.play, if (playing) "Пауза" else "Воспроизвести")
            fun bind(id: Int, action: String) {
                val intent = Intent(context, WidgetControlActivity::class.java).setAction(action)
                views.setOnClickPendingIntent(id, PendingIntent.getActivity(context, id, intent, flags))
            }
            bind(R.id.play, "toggle")
            if (layout != R.layout.widget_solo) {
                bind(R.id.prev, "previous")
                bind(R.id.next, "next")
            }
            if (layout == R.layout.widget_talk) {
                bind(R.id.rewind, "rewind")
                bind(R.id.forward, "forward")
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
