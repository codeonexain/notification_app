package com.example.notification_app

import io.flutter.embedding.android.FlutterActivity
import android.os.Bundle

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Set splash theme for fullscreen experience
        setTheme(R.style.SplashTheme)
    }
}
