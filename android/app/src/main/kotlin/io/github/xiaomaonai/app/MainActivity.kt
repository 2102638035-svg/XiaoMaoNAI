package io.github.xiaomaonai.app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var tagDictEngine: TagDictEngine? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val engine = TagDictEngine(applicationContext)
        tagDictEngine = engine
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "io.github.xiaomaonai.app/tagdict"
        ).setMethodCallHandler { call, result ->
            engine.handle(call, result)
        }
    }

    override fun onDestroy() {
        tagDictEngine?.dispose()
        tagDictEngine = null
        super.onDestroy()
    }
}
