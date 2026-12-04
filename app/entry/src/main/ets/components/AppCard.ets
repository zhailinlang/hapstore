import { AppInfo, EMPTY_APP, appDisplayDate, appReleases, formatDate, formatSize, preferredAsset, statusText } from '../model/AppInfo';
import { Theme } from '../common/constants/ThemeConstants';
import { AppIconView } from './AppIcon';

/** 最新 release 的版本号标签；没有就空串。 */
function latestTag(app: AppInfo): string {
  const rels = appReleases(app);
  return rels.length > 0 ? (rels[0].tag ?? '') : '';
}

/** 卡片上最多露出的标签数，超出折成「+N」。 */
const MAX_TAGS: number = 2;

/** 卡片上实际显示的标签。 */
function shownTags(app: AppInfo): string[] {
  const tags: string[] = app.tags ?? [];
  return tags.length > MAX_TAGS ? tags.slice(0, MAX_TAGS) : tags;
}

/** 被折掉的标签数量。 */
function extraTagCount(app: AppInfo): number {
  const total: number = (app.tags ?? []).length;
  return total > MAX_TAGS ? total - MAX_TAGS : 0;
}

/**
 * 列表卡片。
 *
 * 用 @Component + @Prop，而不是全局 @Builder：@Builder 按值传参是快照，
 * 快照更新后父组件换成新对象，子组件仍读旧值 —— 日期/版本号会一直冻结在
 * 首次渲染的那份数据上，必须退出 App 重进才刷新。
 * 同理 AppIconView 也改成了 @Component。
 */
@Component
export struct AppCardView {
  @Prop app: AppInfo = EMPTY_APP;
  /** 注意不能叫 onClick：与 CustomComponent 内置的 onClick() 属性方法冲突。 */
  onCardTap: () => void = () => {};
  @Prop density: string = 'normal';

  build() {
    Row() {
      AppIconView({ app: this.app, iconSize: 48, iconRadius: 12 })

      Column({ space: 4 }) {
        Row() {
          Text(this.app.name)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.textMain)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(statusText(this.app.status))
            .fontSize(11)
            .fontColor(this.app.status === 'ok' ? Theme.success : Theme.textSub)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(4)
            .backgroundColor(this.app.status === 'ok' ? Theme.successBg : Theme.chipBg)
        }
        .width('100%')

        // 描述固定 1 行：2 行会让卡片高度参差，首屏能看到的应用数也少一半
        Text(this.app.desc)
          .fontSize(13)
          .fontColor(Theme.textSub)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row({ space: 8 }) {
          // 版本号取最新 release 的 tag，跟详情页「最近发布」保持一致
          if (latestTag(this.app).length > 0) {
            Text(latestTag(this.app))
              .fontSize(11)
              .fontColor(Theme.primary)
          }
          Text(formatSize(preferredAsset(this.app)?.size ?? 0))
            .fontSize(11)
            .fontColor(Theme.textSub)
          if (preferredAsset(this.app)?.isZip === true) {
            Text('压缩包')
              .fontSize(10)
              .fontColor(Theme.textSub)
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              .borderRadius(4)
              .backgroundColor(Theme.chipBg)
          }
          // 日期跟「最近更新」排序用同一个时间源，排序和显示才一致
          Text(formatDate(appDisplayDate(this.app)))
            .fontSize(11)
            .fontColor(Theme.textSub)
        }
        .width('100%')

        if ((this.app.funcType ?? '').length > 0 || (this.app.tags ?? []).length > 0) {
          Flex({ wrap: FlexWrap.Wrap }) {
            if ((this.app.funcType ?? '').length > 0) {
              Text(this.app.funcType ?? '')
                .fontSize(10)
                .fontColor(Theme.primary)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(4)
                .backgroundColor(Theme.primaryLight)
                .margin({ right: 6, bottom: 4 })
            }
            // 标签只露 2 个，其余折成「+N」：标签行是卡片里视觉噪音最重的一层
            ForEach(shownTags(this.app), (t: string) => {
              Text(t)
                .fontSize(10)
                .fontColor(Theme.textSub)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(4)
                .backgroundColor(Theme.chipBg)
                .margin({ right: 6, bottom: 4 })
            }, (t: string) => t)
            if (extraTagCount(this.app) > 0) {
              Text(`+${extraTagCount(this.app)}`)
                .fontSize(10)
                .fontColor(Theme.textSub)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(4)
                .backgroundColor(Theme.chipBg)
                .margin({ right: 6, bottom: 4 })
            }
          }
          .width('100%')
          .margin({ top: 2 })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 12 })
    }
    .width('100%')
    .padding(this.density === 'compact' ? 10 : 14)
    .borderRadius(Theme.radius)
    .backgroundColor(Theme.card)
    .alignItems(VerticalAlign.Center)
    .onClick(this.onCardTap)
  }
}
