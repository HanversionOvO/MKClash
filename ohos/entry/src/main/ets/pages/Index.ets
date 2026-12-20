
import { FlutterPage } from '@ohos/flutter_ohos'

let storage = LocalStorage.getShared()
const EVENT_BACK_PRESS = 'EVENT_BACK_PRESS'

@Entry(storage)
@Component
struct Index {
  @LocalStorageLink('viewId') viewId: string = "";

  @Builder
  launchScreen() {
    Stack({ alignContent: Alignment.Center }) {
      Image($r('app.media.mkclash_foreground'))
        .width(202)
        .height(202)
        .objectFit(ImageFit.Contain)
        .syncLoad(true)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.start_window_background'))
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT])
  }

  build() {
    Column() {
      FlutterPage({ viewId: this.viewId, splashScreenView: this.launchScreen })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.start_window_background'))
  }

  onBackPress(): boolean {
    this.getUIContext().getHostContext()?.eventHub.emit(EVENT_BACK_PRESS)
    return true
  }
}
