package com.navideck.universal_ble

import android.bluetooth.BluetoothAdapter
import android.bluetooth.le.ScanFilter
import java.util.UUID
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import org.mockito.ArgumentMatchers.anyString
import org.mockito.MockedConstruction
import org.mockito.MockedStatic
import org.mockito.Mockito.mock
import org.mockito.Mockito.mockConstruction
import org.mockito.Mockito.mockStatic
import org.mockito.Mockito.verify
import org.mockito.Mockito.`when`

internal class DeviceAddressScanFilterTest {
    private val address = Regex("^([0-9A-F]{2}:){5}[0-9A-F]{2}$")

    private fun filter(
        deviceIds: List<String>,
        namePrefix: List<String> = emptyList(),
    ) = UniversalScanFilter(emptyList(), namePrefix, emptyList(), deviceIds)

    private fun <T> withAndroidFilters(
        body: (MockedConstruction<ScanFilter.Builder>) -> T,
    ): T = mockStatic(BluetoothAdapter::class.java).use { adapter: MockedStatic<BluetoothAdapter> ->
        adapter.`when`<Boolean> { BluetoothAdapter.checkBluetoothAddress(anyString()) }
            .thenAnswer { address.matches(it.getArgument<String>(0)) }
        mockConstruction(ScanFilter.Builder::class.java) { builder, _ ->
            `when`(builder.setDeviceAddress(anyString())).thenReturn(builder)
            `when`(builder.build()).thenReturn(mock(ScanFilter::class.java))
        }.use(body)
    }

    @Test
    fun deviceIdsBecomeUpperCaseOsAddressFilters() {
        val (filters, builders) = withAndroidFilters { builders ->
            filter(listOf("aa:bb:cc:dd:ee:01", "AA:BB:CC:DD:EE:02"))
                .toScanFilters(emptyList()) to builders.constructed().toList()
        }

        assertEquals(2, filters.size)
        verify(builders[0]).setDeviceAddress("AA:BB:CC:DD:EE:01")
        verify(builders[1]).setDeviceAddress("AA:BB:CC:DD:EE:02")
    }

    @Test
    fun anInvalidDeviceIdRejectsTheScan() {
        val (error, builders) = withAndroidFilters { builders ->
            assertFailsWith<FlutterError> {
                filter(listOf("AA:BB:CC:DD:EE:01", "not-an-address"))
                    .toScanFilters(emptyList())
            } to builders.constructed().size
        }

        assertEquals(UniversalBleErrorCode.ILLEGAL_ARGUMENT.raw.toString(), error.code)
        assertEquals(1, builders)
    }

    @Test
    fun deviceIdsAloneKeepTheOsFilterPath() {
        assertFalse(filter(listOf("AA:BB:CC:DD:EE:01")).usesCustomFilters())
        assertTrue(
            filter(listOf("AA:BB:CC:DD:EE:01"), namePrefix = listOf("PEARL"))
                .usesCustomFilters()
        )
    }

    @Test
    fun customFilterPathOrsDeviceIdsWithNames() {
        val util = UniversalBleFilterUtil().apply {
            scanFilter = filter(listOf("aa:bb:cc:dd:ee:01"), namePrefix = listOf("PEARL"))
        }
        val noServices = emptyArray<UUID>()

        assertTrue(util.filterDevice(null, emptyList(), noServices, "AA:BB:CC:DD:EE:01"))
        assertTrue(util.filterDevice("PEARL-1", emptyList(), noServices, "AA:BB:CC:DD:EE:02"))
        assertFalse(util.filterDevice("LUNAR", emptyList(), noServices, "AA:BB:CC:DD:EE:02"))
    }
}
