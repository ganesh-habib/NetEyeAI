package com.neteyeai.neteye_ai

import android.content.Context
import android.os.Build
import android.telephony.CellInfo
import android.telephony.CellInfoGsm
import android.telephony.CellInfoLte
import android.telephony.CellInfoNr
import android.telephony.CellInfoWcdma
import android.telephony.TelephonyManager
import android.util.Log

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val CHANNEL = "com.neteyeai.neteye_ai/network"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        ).setMethodCallHandler { call, result ->

            when (call.method) {

                "getSignalStrength" -> {
                    val signalData = getSignalStrength()

                    if (signalData != null) {
                        result.success(signalData)
                    } else {
                        result.error(
                            "UNAVAILABLE",
                            "Signal strength not available.",
                            null
                        )
                    }
                }

                "getNetworkType" -> {
                    val networkType = getNetworkType()
                    result.success(networkType)
                }

                "getRawTelemetry" -> {
                    val telemetryData = getRawTelemetry()
                    result.success(telemetryData)
                }

                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    private fun safeValue(value: Int): Int? {
        // Android API often uses Int.MAX_VALUE (2147483647) for UNAVAILABLE
        return if (value != CellInfo.UNAVAILABLE && value != Int.MAX_VALUE) value else null
    }

    private fun safeValueLong(value: Long): Long? {
        // Android API uses Long.MAX_VALUE for UNAVAILABLE in some new CellIdentity fields
        return if (value != CellInfo.UNAVAILABLE.toLong() && value != Long.MAX_VALUE) value else null
    }

    /**
     * Extracts raw cellular telemetry for the feasibility test.
     */
    private fun getRawTelemetry(): Map<String, Any?> {
        val telephonyManager = getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager
        val telemetry = mutableMapOf<String, Any?>()

        telemetry["network_type"] = getNetworkType()

        try {
            val allCellInfo = telephonyManager.allCellInfo

            if (allCellInfo.isNullOrEmpty()) {
                telemetry["error"] = "No CellInfo available. Ensure Location is ON."
                return telemetry
            }

            // Look for a registered cell. Prefer NR (5G), then LTE.
            var activeCell: CellInfo? = null
            
            // 1. Try to find 5G NR registered cell
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                activeCell = allCellInfo.firstOrNull { it.isRegistered && it is CellInfoNr }
            }

            // 2. Fallback to LTE registered cell
            if (activeCell == null) {
                activeCell = allCellInfo.firstOrNull { it.isRegistered && it is CellInfoLte }
            }

            if (activeCell == null) {
                telemetry["error"] = "No registered NR/LTE cell found."
                return telemetry
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && activeCell is CellInfoNr) {
                val identity = activeCell.cellIdentity as android.telephony.CellIdentityNr
                val signal = activeCell.cellSignalStrength as android.telephony.CellSignalStrengthNr

                telemetry["cell_id"] = safeValueLong(identity.nci)
                telemetry["pci"] = safeValue(identity.pci)
                telemetry["arfcn"] = safeValue(identity.nrarfcn)

                telemetry["rsrp"] = safeValue(signal.ssRsrp)
                telemetry["rsrq"] = safeValue(signal.ssRsrq)
                telemetry["sinr"] = safeValue(signal.ssSinr)
                
            } else if (activeCell is CellInfoLte) {
                val identity = activeCell.cellIdentity
                val signal = activeCell.cellSignalStrength

                telemetry["cell_id"] = safeValue(identity.ci)?.toLong()
                telemetry["pci"] = safeValue(identity.pci)
                telemetry["arfcn"] = safeValue(identity.earfcn)

                telemetry["rsrp"] = safeValue(signal.rsrp)
                telemetry["rsrq"] = safeValue(signal.rsrq)
                telemetry["sinr"] = safeValue(signal.rssnr)
            }

        } catch (e: SecurityException) {
            telemetry["error"] = "SecurityException: Location permission denied."
        } catch (e: Exception) {
            telemetry["error"] = "Exception: ${e.message}"
        }

        return telemetry
    }


    // -------------------------------------------------------------
    // EXISTING METHODS RETAINED FOR PRODUCTION COMPATIBILITY
    // -------------------------------------------------------------

    private fun getSignalStrength(): Map<String, Any>? {
        val telephonyManager = getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager
        try {
            val allCellInfo = telephonyManager.allCellInfo
            if (allCellInfo.isNullOrEmpty()) return null

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                for (info in allCellInfo) {
                    if (info.isRegistered && info is CellInfoNr) {
                        val dbm = info.cellSignalStrength.dbm
                        if (dbm != Int.MAX_VALUE) {
                            return mapOf("dbm" to dbm, "level" to calculate5GLevel(dbm))
                        }
                    }
                }
            }

            for (info in allCellInfo) {
                if (info.isRegistered && info is CellInfoLte) {
                    val dbm = info.cellSignalStrength.dbm
                    if (dbm != Int.MAX_VALUE) {
                        return mapOf("dbm" to dbm, "level" to calculate4GLevel(dbm))
                    }
                }
            }

            for (info in allCellInfo) {
                if (info.isRegistered && info is CellInfoGsm) {
                    val signal = info.cellSignalStrength
                    val dbm = signal.dbm
                    val level = signal.level
                    if (dbm != Int.MAX_VALUE) return mapOf("dbm" to dbm, "level" to level)
                }
            }

            for (info in allCellInfo) {
                if (info.isRegistered && info is CellInfoWcdma) {
                    val signal = info.cellSignalStrength
                    val dbm = signal.dbm
                    val level = signal.level
                    if (dbm != Int.MAX_VALUE) return mapOf("dbm" to dbm, "level" to level)
                }
            }
        } catch (e: Exception) {}
        return null
    }

    private fun calculate4GLevel(dbm: Int): Int {
        return when {
            dbm >= -80 -> 4
            dbm >= -91 -> 3
            dbm >= -106 -> 2
            dbm >= -120 -> 1
            else -> 0
        }
    }

    private fun calculate5GLevel(dbm: Int): Int {
        return when {
            dbm >= -80 -> 4
            dbm >= -96 -> 3
            dbm >= -111 -> 2
            dbm >= -125 -> 1
            else -> 0
        }
    }

    private fun getNetworkType(): String {
        val telephonyManager = getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager
        try {
            val networkType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                telephonyManager.dataNetworkType
            } else {
                @Suppress("DEPRECATION")
                telephonyManager.networkType
            }

            return when (networkType) {
                TelephonyManager.NETWORK_TYPE_GPRS,
                TelephonyManager.NETWORK_TYPE_EDGE,
                TelephonyManager.NETWORK_TYPE_CDMA,
                TelephonyManager.NETWORK_TYPE_1xRTT,
                TelephonyManager.NETWORK_TYPE_IDEN -> "2G"

                TelephonyManager.NETWORK_TYPE_UMTS,
                TelephonyManager.NETWORK_TYPE_EVDO_0,
                TelephonyManager.NETWORK_TYPE_EVDO_A,
                TelephonyManager.NETWORK_TYPE_HSDPA,
                TelephonyManager.NETWORK_TYPE_HSUPA,
                TelephonyManager.NETWORK_TYPE_HSPA,
                TelephonyManager.NETWORK_TYPE_EVDO_B,
                TelephonyManager.NETWORK_TYPE_EHRPD,
                TelephonyManager.NETWORK_TYPE_HSPAP -> "3G"

                TelephonyManager.NETWORK_TYPE_LTE -> "4G"
                TelephonyManager.NETWORK_TYPE_NR -> "5G NSA"
                else -> "Unknown"
            }
        } catch (e: Exception) {
            return "Error"
        }
    }
}