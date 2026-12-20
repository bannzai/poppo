#if DEBUG
/// キーボード拡張が、スクリーンショットを撮った知らせ (UIApplication.userDidTakeScreenshotNotification) を受け取った時に、
/// 本体アプリへ送る Darwin notification の名前。キーボードを出している状態で撮ったスクリーンショットを検知できるかを実機で測るためのもので
/// ( https://github.com/bannzai/poppo/issues/159#issuecomment-7884434187 )、本体アプリは受け取ったことを控えるだけ (DebugScreenshotDetectionLogger)
let debugKeyboardScreenshotDarwinNotificationName = "com.bannzai.poppo.debug-keyboard-screenshot"
#endif
