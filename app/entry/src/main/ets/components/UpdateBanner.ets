import { common } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import { AppInfo, StoreData } from '../model/AppInfo';
import { UpdateNotice } from '../service/InstalledStore';
import { StoreRepository } from '../service/StoreRepository';
import { flatApps } from '../service/UpdateCompare';
import { Theme } from '../common/constants/ThemeConstants';

/**
 * 首页顶部的「你下载过的应用有新版」横幅。
 *
 * 系统不允许三方应用查设备上已装应用的版本，所以这里的「已装」
 * 指的是用户在本 App 下载过。点一条直接进对应应用详情页去下载新版。
 *
 * 必须用 @Component + @Prop：@Builder 按值传参是快照，
 * notices 变化后横幅不会刷新（上一轮列表日期不刷新的 bug 就是这个根因）。
 */
@Component
export struct UpdateBannerView {
  @Prop notices: UpdateNotice[] = [];
  /** 最多展示几条，多的折叠成「等 N 个」 */
  @Prop maxShow: number = 3;
  onDismiss: () => void = () => {};

  private shown(): UpdateNotice[] {
    const n: number = this.notices.length > this.maxShow ? this.maxShow : this.notices.length;
    return this.notices.slice(0, n);
  }

  /**
   * 详情页只认完整的 app 对象（见 DetailPage.aboutToAppear），
   * 所以这里先从本地快照把应用查出来再传过去。
   */
  private async openApp(appId: string): Promise<void> {
    try {
      const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const data: StoreData = await new StoreRepository(ctx).load();
      const apps: AppInfo[] = flatApps(data);
      for (let i = 0; i < apps.length; i++) {
        if (apps[i].id === appId) {
          router.pushUrl({ url: 'pages/DetailPage', params: { app: JSON.stringify(apps[i]) } });
          return;
        }
      }
    } catch (e) {
      // 查不到就静默失败，横幅本身不影响浏览
    }
  }

  build() {
    Column({ space: 8 }) {
      Row() {
        Text(`你下载过的 ${this.notices.length} 个应用有新版本`)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.textMain)
          .layoutWeight(1)
        Text('忽略')
          .fontSize(12)
          .fontColor(Theme.textSub)
          .padding({ left: 10, right: 4, top: 4, bottom: 4 })
          .onClick(() => {
            this.onDismiss();
          })
      }
      .width('100%')

      ForEach(this.shown(), (item: UpdateNotice) => {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(item.appName)
              .fontSize(13)
              .fontColor(Theme.textMain)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(`${item.installedTag} → ${item.latestTag}`)
              .fontSize(11)
              .fontColor(Theme.primary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text('去更新')
            .fontSize(12)
            .fontColor(Theme.primary)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(14)
            .backgroundColor(Theme.primaryLight)
        }
        .width('100%')
        .onClick(() => {
          this.openApp(item.appId);
        })      }, (item: UpdateNotice) => `${item.appId}|${item.installedTag}|${item.latestTag}`)

      if (this.notices.length > this.maxShow) {
        Text(`还有 ${this.notices.length - this.maxShow} 个，去「更新」页查看全部`)
          .fontSize(11)
          .fontColor(Theme.textSub)
          .width('100%')
      }
    }
    .width('100%')
    .padding(12)
    .borderRadius(Theme.radius)
    .backgroundColor(Theme.card)
    .margin({ left: 16, right: 16, bottom: 10 })
    .alignItems(HorizontalAlign.Start)
  }
}
