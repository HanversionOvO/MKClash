@Entry
@Component
struct StatusCard {
  @LocalStorageProp('status') status: string = '';
  @LocalStorageProp('mode') mode: string = '';
  @LocalStorageProp('running') running: boolean = false;
  @LocalStorageProp('stamp') stamp: string = '';

  private open(page: string): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: { mkPage: page }
    });
  }

  @Builder
  shortcut(title: Resource, page: string) {
    Text(title)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .maxLines(1)
      .fontColor('#DAE9FF')
      .textAlign(TextAlign.Center)
      .backgroundColor('#23344F')
      .borderRadius(13)
      .height(32)
      .layoutWeight(1)
      .onClick(() => this.open(page))
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 5 }) {
        Image($r('app.media.mkclash_foreground')).width(26).height(26)
        Text('MKClash').fontSize(15).fontWeight(FontWeight.Bold).fontColor('#EFF5FF')
      }.width('100%')
      Column({ space: 4 }) {
        Text(this.status || $r('app.string.card_open'))
          .fontColor(this.running ? '#48E2C2' : '#CFDDFA')
          .fontSize(20).fontWeight(FontWeight.Bold).maxLines(1)
        Text(this.mode + '  ' + this.stamp).fontSize(11).fontColor('#A8BDDD').maxLines(1)
      }
      .width('100%').layoutWeight(1).alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Center)
      Row({ space: 6 }) {
        this.shortcut($r('app.string.card_profiles'), 'profiles')
        this.shortcut($r('app.string.card_proxies'), 'proxies')
      }.width('100%')
    }
    .backgroundColor('#111E33').padding(13).width('100%').height('100%')
    .onClick(() => this.open('dashboard'))
  }
}
