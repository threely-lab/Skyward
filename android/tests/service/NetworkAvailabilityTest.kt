package com.follow.clash.service

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NetworkAvailabilityTest {
    @Test
    fun `recovery waits for both suspension and policy block to clear`() {
        val network = NetworkAvailability()
        network.blocked(true)
        network.capabilities(suspended = true, validated = true)
        network.blocked(false)
        assertFalse(network.consumeRecovery())
        network.capabilities(suspended = false, validated = true)
        assertTrue(network.consumeRecovery())
        assertFalse(network.consumeRecovery())
    }

    @Test
    fun `short block between DNS updates still triggers recovery`() {
        val network = NetworkAvailability()
        network.blocked(true)
        network.blocked(false)
        assertTrue(network.consumeRecovery())
        assertFalse(network.blocked(false))
        assertFalse(network.consumeRecovery())
    }

    @Test
    fun `validation changes prefer reachable cellular without resetting a lone wifi`() {
        val wifi = NetworkAvailability()
        val cellular = NetworkAvailability()
        cellular.capabilities(suspended = false, validated = true)
        assertTrue(wifi.penalty > cellular.penalty + 4)
        wifi.capabilities(suspended = false, validated = true)
        assertTrue(wifi.penalty < cellular.penalty + 4)
        assertFalse(wifi.consumeRecovery())
        assertFalse(wifi.capabilities(suspended = false, validated = true))
    }
}
