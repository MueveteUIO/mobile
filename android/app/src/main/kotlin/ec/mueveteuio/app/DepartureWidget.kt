package ec.mueveteuio.app

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.text.SpannableString
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.text.style.TypefaceSpan
import android.view.View
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import org.json.JSONArray

/**
 * The next departure of the saved trips, on the home screen. The app works
 * them out for three weeks (departures.dart) and here one gives way to the
 * next, with the app closed.
 */
class DepartureWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        refresh(context)

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) = refresh(context)

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            NEXT, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED -> refresh(context)
            else -> super.onReceive(context, intent)
        }
    }

    override fun onDisabled(context: Context) =
        context.getSystemService(AlarmManager::class.java).cancel(nextIntent(context))

    private class Departure(
        val leave: Long,
        val until: Long,
        val time: String,
        val how: String,
        val reach: String,
        val link: String,
    )

    companion object {
        private const val NEXT = "ec.mueveteuio.app.NEXT_DEPARTURE"
        private const val STORE = "departures"

        /** From this height the hour to arrive fits as well. */
        private const val TALL_DP = 88

        /** And from this one, long names in full. */
        private const val ROOMY_DP = 140

        /** What the app worked out, in place of what there was. */
        fun save(context: Context, json: String) {
            context.getSharedPreferences(STORE, Context.MODE_PRIVATE)
                .edit().putString(STORE, json).apply()
            refresh(context)
        }

        /** True while it can be offered: the home screen takes it and it is not there. */
        fun canPin(context: Context): Boolean {
            val manager = AppWidgetManager.getInstance(context) ?: return false
            return Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                manager.isRequestPinAppWidgetSupported &&
                manager.getAppWidgetIds(name(context)).isEmpty()
        }

        fun pin(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            AppWidgetManager.getInstance(context)?.requestPinAppWidget(name(context), null, null)
        }

        private fun name(context: Context) = ComponentName(context, DepartureWidget::class.java)

        private fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(name(context))
            if (ids.isEmpty()) return
            val all = read(context)
            val now = System.currentTimeMillis()
            // On the way it still says which bus it was.
            val next = all.firstOrNull { it.until > now }
            for (id in ids) {
                val height = manager.getAppWidgetOptions(id)
                    .getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, TALL_DP)
                manager.updateAppWidget(
                    id,
                    when {
                        next != null -> departure(context, next, now, height)
                        all.isEmpty() ->
                            message(context, R.string.widget_no_trips, "/planner")
                        else -> message(context, R.string.widget_old, "/planner")
                    },
                )
            }
            if (next == null) return
            // "Mañana" is over at midnight. It does not wake the phone up:
            // nobody is looking.
            context.getSystemService(AlarmManager::class.java)
                .set(AlarmManager.RTC, minOf(next.until, midnight(now)), nextIntent(context))
        }

        private fun read(context: Context): List<Departure> {
            val json = context.getSharedPreferences(STORE, Context.MODE_PRIVATE)
                .getString(STORE, null) ?: return emptyList()
            val list = JSONArray(json)
            return List(list.length()) {
                val d = list.getJSONObject(it)
                Departure(
                    leave = d.getLong("leave"),
                    until = d.getLong("until"),
                    time = d.getString("time"),
                    how = d.getString("how"),
                    reach = d.getString("reach"),
                    link = d.getString("link"),
                )
            }
        }

        private fun departure(
            context: Context,
            next: Departure,
            now: Long,
            height: Int,
        ): RemoteViews {
            val leave = "Sal ${day(next.leave, now)}a las ${next.time}"
            val title = SpannableString(leave)
            val hour = leave.length - next.time.length
            for (span in listOf(
                RelativeSizeSpan(HOUR_SIZE),
                TypefaceSpan("sans-serif-condensed"),
                ForegroundColorSpan(context.getColor(R.color.widget_hour)),
            )) {
                title.setSpan(span, hour, leave.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
            return views(context, title, next.link).apply {
                setTextViewText(R.id.widget_how, next.how)
                setTextViewText(R.id.widget_reach, next.reach)
                val lines = if (height >= ROOMY_DP) 2 else 1
                setInt(R.id.widget_how, "setMaxLines", lines)
                setInt(R.id.widget_reach, "setMaxLines", lines)
                setViewVisibility(R.id.widget_how, View.VISIBLE)
                setViewVisibility(R.id.widget_reach, if (height >= TALL_DP) View.VISIBLE else View.GONE)
                setContentDescription(
                    android.R.id.background,
                    "$leave. ${next.how} ${next.reach}.",
                )
            }
        }

        private fun message(context: Context, text: Int, link: String) =
            views(context, context.getString(text), link).apply {
                setViewVisibility(R.id.widget_how, View.GONE)
                setViewVisibility(R.id.widget_reach, View.GONE)
                setContentDescription(android.R.id.background, context.getString(text))
            }

        private fun views(context: Context, title: CharSequence, link: String) =
            RemoteViews(context.packageName, R.layout.widget_departure).apply {
                setTextViewText(R.id.widget_leave, title)
                setOnClickPendingIntent(
                    android.R.id.background,
                    PendingIntent.getActivity(
                        context,
                        0,
                        Intent(context, MainActivity::class.java)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            .putExtra(MainActivity.LINK, link),
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                    ),
                )
            }

        /** "", "mañana ", "el lunes " or "el viernes 8 ", as departureLabel says it in the app. */
        private fun day(leave: Long, now: Long): String {
            var days = 0
            var end = midnight(now)
            while (leave >= end) {
                days++
                end = midnight(end)
            }
            fun say(pattern: String) =
                SimpleDateFormat(pattern, Locale.forLanguageTag("es-EC")).format(Date(leave))
            return when {
                days == 0 -> ""
                days == 1 -> "mañana "
                days < 7 -> "el ${say("EEEE")} "
                else -> "el ${say("EEEE d")} "
            }
        }

        /** The end of the day of [time]. */
        private fun midnight(time: Long) = Calendar.getInstance().run {
            timeInMillis = time
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
            add(Calendar.DAY_OF_MONTH, 1)
            timeInMillis
        }

        private fun nextIntent(context: Context) = PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, DepartureWidget::class.java).setAction(NEXT),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        private const val HOUR_SIZE = 1.9f
    }
}
