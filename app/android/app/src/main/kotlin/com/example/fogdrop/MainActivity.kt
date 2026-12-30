package com.example.fogdrop

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var share: ShareIntentChannel? = null
    private var update: AppUpdateChannel? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        share = ShareIntentChannel(engine.dartExecutor.binaryMessenger)
        update = AppUpdateChannel(this, engine.dartExecutor.binaryMessenger)
        VaultChannel(this, engine.dartExecutor.binaryMessenger)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) share?.receive(intent, launch = true)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (update?.handle(intent) == true) return
        setIntent(intent)
        share?.receive(intent, launch = false)
    }
}
