package io.nextwavelab.nextofferwall.internal

/**
 * When something is done again (the settings call). Counted on the clock it is given, which must never jump:
 * the time since the device started, sleep included. The clock the user can set is not used, so setting the device
 * time forward and back again cannot keep the settings from being asked for. Not saved: a new app start asks at once.
 */
internal class NextCheck(private val now: () -> Long) {
    @Volatile
    private var at = Long.MIN_VALUE

    fun inMs(ms: Long) {
        at = now() + ms
    }

    fun atOnce() {
        at = Long.MIN_VALUE
    }

    fun due(): Boolean = now() >= at
}
