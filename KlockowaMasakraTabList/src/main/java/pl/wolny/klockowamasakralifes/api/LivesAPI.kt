package pl.wolny.klockowamasakralifes.api

import org.bukkit.entity.Player

/**
 * Stub API for KlockowaMasakraLifes plugin
 * The actual plugin needs to be built separately
 */
class LivesAPI {
    fun getLives(p0: Player): Int = 0
    fun setLives(p0: Player, p1: Int) {}
    fun addLives(p0: Player, p1: Int) {}
    fun removeLives(p0: Player, p1: Int) {}
    fun getFormattedLives(p0: Player): String = "0"
}
