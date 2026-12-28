package com.tunahan.namaz_vakitleri

import android.content.Context
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter

/**
 * Son olayların küçük günlüğü (tanılama ekranı için). Yalnızca telefonda durur,
 * hiçbir yere gönderilmez.
 */
object EventLog {
    private const val PREFS = "EventLog"
    private const val KEY = "lines"
    private const val MAX_LINES = 80
    private val FORMAT = DateTimeFormatter.ofPattern("dd.MM HH:mm:ss")

    @Synchronized
    fun add(context: Context, message: String) {
        val lines = read(context) + "${LocalDateTime.now().format(FORMAT)} $message"
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString(KEY, lines.takeLast(MAX_LINES).joinToString("\n")).apply()
    }

    fun read(context: Context): List<String> =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY, "").orEmpty().split("\n").filter { it.isNotEmpty() }
}
