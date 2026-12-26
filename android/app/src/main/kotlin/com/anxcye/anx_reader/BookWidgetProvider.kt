package com.anxcye.anx_reader

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

// Home screen shortcut back into the book being read.
class BookWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        draw(context, manager, ids)
    }

    companion object {
        const val OPEN_LAST_BOOK = "openLastBook"

        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, BookWidgetProvider::class.java)
            )
            draw(context, manager, ids)
        }

        private fun draw(context: Context, manager: AppWidgetManager, ids: IntArray) {
            // Written by the Flutter side through shared_preferences.
            val title = context
                .getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getString("flutter.lastReadTitle", "Open a book to see it here")
            val open = Intent(context, MainActivity::class.java)
                .putExtra(OPEN_LAST_BOOK, true)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            val pending = PendingIntent.getActivity(
                context, 4207, open,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val views = RemoteViews(context.packageName, R.layout.book_widget)
            views.setTextViewText(R.id.book_widget_title, title)
            views.setOnClickPendingIntent(R.id.book_widget, pending)
            manager.updateAppWidget(ids, views)
        }
    }
}
