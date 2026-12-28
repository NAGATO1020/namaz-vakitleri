package com.tunahan.namaz_vakitleri

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import kotlin.concurrent.thread

/**
 * Yarım günde bir yeni sürüme bakar. Alarm yerine sistem işi kullanılır, çünkü
 * indirme dakikalar sürebilir; sistem iş bitene dek telefonu uyanık tutar.
 */
class UpdateJob : JobService() {

    override fun onStartJob(params: JobParameters): Boolean {
        thread {
            try {
                SelfUpdater.runInBackground(applicationContext)
            } finally {
                jobFinished(params, false)
            }
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean = true

    companion object {
        private const val ID = 7001
        private const val PERIOD_MS = 12 * 60 * 60_000L

        fun ensureScheduled(context: Context) {
            val scheduler = context.getSystemService(JobScheduler::class.java) ?: return
            if (scheduler.getPendingJob(ID) != null) return
            scheduler.schedule(
                JobInfo.Builder(ID, ComponentName(context, UpdateJob::class.java))
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPeriodic(PERIOD_MS)
                    .setPersisted(true)
                    .build()
            )
        }
    }
}
