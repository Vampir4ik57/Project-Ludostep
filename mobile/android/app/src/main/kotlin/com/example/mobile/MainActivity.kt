
package com.example.mobile

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity()
{
    private val CHANNEL = "com.example.mobile/health_connect"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine)
    {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        ).setMethodCallHandler { call, result ->

            when (call.method)
            {
                "openHealthConnectSettings" ->
                {
                    result.success(openHealthConnectSettings())
                }

                else ->
                {
                    result.notImplemented()
                }
            }
        }
    }

    private fun openHealthConnectSettings(): Boolean
    {
        // Первый вариант: открыть разрешения конкретного приложения

        if (Build.VERSION.SDK_INT >= 34)
        {
            val permissionsIntent = Intent(
                "android.health.connect.action.MANAGE_HEALTH_PERMISSIONS"
            ).putExtra(
                Intent.EXTRA_PACKAGE_NAME,
                packageName
            )

            if (tryOpenIntent(permissionsIntent, "Manage permissions"))
            {
                return true
            }

            // Второй вариант: открыть главную страницу Health Connect

            val healthHomeIntent = Intent(
                "android.health.connect.action.HEALTH_HOME_SETTINGS"
            )

            if (tryOpenIntent(healthHomeIntent, "Health Connect home"))
            {
                return true
            }
        }
        else
        {
            // Для Android 9–13 используется отдельное приложение

            val healthSettingsIntent = Intent(
                "androidx.health.ACTION_HEALTH_CONNECT_SETTINGS"
            ).setPackage(
                "com.google.android.apps.healthdata"
            )

            if (tryOpenIntent(healthSettingsIntent, "Legacy Health Connect"))
            {
                return true
            }

            // Запасной вариант: открыть само приложение

            val launchIntent = packageManager.getLaunchIntentForPackage(
                "com.google.android.apps.healthdata"
            )

            if (launchIntent != null &&
                tryOpenIntent(launchIntent, "Health Connect app"))
            {
                return true
            }
        }

        // Последний запасной вариант:
        // открыть настройки самого Ludo-Step

        val appSettingsIntent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.parse("package:$packageName")
        )

        if (tryOpenIntent(appSettingsIntent, "Application settings"))
        {
            return true
        }

        Log.e(CHANNEL, "Unable to open Health Connect settings")

        return false
    }


    // Безопасная попытка открыть системное окно

    private fun tryOpenIntent(
        intent: Intent,
        description: String
    ): Boolean
    {
        return try
        {
            startActivity(intent)

            Log.i(CHANNEL, "Opened: $description")

            true
        }
        catch (e: ActivityNotFoundException)
        {
            Log.w(CHANNEL, "Activity not found: $description")

            false
        }
        catch (e: SecurityException)
        {
            Log.e(CHANNEL, "Permission denied: $description", e)

            false
        }
    }
}
