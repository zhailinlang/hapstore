import { common } from '@kit.AbilityKit';
import { router } from '@kit.ArkUI';
import { DownloadItem } from '../model/DownloadRecord';
import { UpdateNotice } from '../service/InstalledStore';
import { DownloadService } from '../service/DownloadService';
import { Theme } from '../common/constants/ThemeConstants';
import { DownloadItemCard } from './DownloadItemCard';

/** noticeOf() 找不到时传给卡片的占位，@Prop 需要完整对象。 */
const EMPTY_NOTICE: UpdateNotice = {
  appId: '',
  appName: '',
  installedTag: '',
  latestTag: '',
  iconUrl: '',
  publishedAt: '',
  lastDownloadAt: 0
};

const POLL_MS: number = 1500;
const MAX_SHOW: number = 5;

/**
 * 「更新」Tab 里的「下载与新版本」区块。
 *
 * 下载记录与更新提醒合并成一张列表：
 * - 每个应用只占一行 —— 这个应用有下载记录就显示下载记录，没有记录只登记过版本
 *   （比如用户清过下载历史）就只显示一行「有新版」；
 * - 有新版本的应用在卡片内嵌一条红色提醒，点「去下载」直接进详情页；
 * - 右上角「全部记录」进完整下载管理页。
 *
 * Tab 内组件没有 onPageShow，所以用定时器轮询；离开页面时清理。
 */
@Component
export struct DownloadPanel {
  @State items: DownloadItem[] = [];
  /** 用户下载过、且快照里已有新版本的应用（由 UpdateCenter 写入 AppStorage） */
  @Prop notices: UpdateNotice[] = [];
  onOpenApp: (appId: string) => void = (): void => {};
  private timer: number = -1;
  private busy: boolean = false;

  aboutToAppear(): void {
    this.refresh();
    this.startPoll();
  }

  aboutToDisappear(): void {
    this.stopPoll();
  }

  startPoll(): void {
    if (this.timer < 0) {
      this.timer = setInterval(() => {
        this.refresh();
      }, POLL_MS);
    }
  }

  stopPoll(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer);
      this.timer = -1;
    }
  }

  async refresh(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const service: DownloadService = DownloadService.shared(ctx);
      this.items = await service.snapshot(0);
    } catch (e) {
      // 刷新失败保持上一次的列表
    } finally {
      this.busy = false;
    }
  }

  /** 取这个应用的更新提醒，没有就返回 null。 */
  private noticeOf(appId: string): UpdateNotice | null {
    if (appId.length === 0) {
      return null;
    }
    for (let i = 0; i < this.notices.length; i++) {
      if (this.notices[i].appId === appId) {
        return this.notices[i];
      }
    }
    return null;
  }

  /**
   * 每个应用只保留最近一条下载记录。
   *
   * 一个应用可能有多个版本的下载记录，逐条摆出来会让列表又长又乱，
   * 而用户关心的是「这个应用现在什么状态、要不要更新」。
   */
  private merged(): DownloadItem[] {
    const seen: string[] = [];
    const out: DownloadItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it: DownloadItem = this.items[i];
      // 没 appId 的老记录按 tid 去重，避免被当成一个应用挤掉别人
      const key: string = it.appId.length > 0 ? it.appId : `__tid_${it.tid}`;
      if (seen.indexOf(key) >= 0) {
        continue;
      }
      seen.push(key);
      out.push(it);
    }
    return out;
  }

  /** 有更新提醒、但下载记录里已经没有的应用 —— 只显示一行「有新版」。 */
  private orphanNotices(): UpdateNotice[] {
    const out: UpdateNotice[] = [];
    for (let i = 0; i < this.notices.length; i++) {
      const n: UpdateNotice = this.notices[i];
      let covered: boolean = false;
      for (let j = 0; j < this.items.length; j++) {
        if (this.items[j].appId === n.appId) {
          covered = true;
          break;
        }
      }
      if (!covered) {
        out.push(n);
      }
    }
    return out;
  }

  private shownItems(): DownloadItem[] {
    const all: DownloadItem[] = this.merged();
    return all.length > MAX_SHOW ? all.slice(0, MAX_SHOW) : all;
  }

  private shownOrphans(): UpdateNotice[] {
    const all: UpdateNotice[] = this.orphanNotices();
    // 下载记录占掉的名额之外还能放几条
    const room: number = MAX_SHOW - this.shownItems().length;
    if (room <= 0) {
      return [];
    }
    return all.length > room ? all.slice(0, room) : all;
  }

  private updateTotal(): number {
    return this.notices.length;
  }

  /** 被 MAX_SHOW 截掉的数量，大于 0 才提示「还有 N 个」。 */
  private hiddenCount(): number {
    const total: number = this.merged().length + this.orphanNotices().length;
    const shown: number = this.shownItems().length + this.shownOrphans().length;
    return total > shown ? total - shown : 0;
  }

  private hasMore(): boolean {
    return this.hiddenCount() > 0;
  }

  private moreText(): string {
    return `还有 ${this.hiddenCount()} 个，点「全部记录」查看`;
  }

  build() {
    Column({ space: 10 }) {
      Row() {
        Text('下载与新版本')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.textMain)
          .layoutWeight(1)
        if (this.updateTotal() > 0) {
          Text(`${this.updateTotal()} 个有新版本`)
            .fontSize(11)
            .fontColor(Theme.white)
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            .borderRadius(10)
            .backgroundColor(Theme.danger)
            .margin({ right: 10 })
        }
        Text('全部记录 →')
          .fontSize(12)
          .fontColor(Theme.primary)
          .onClick(() => {
            router.pushUrl({ url: 'pages/DownloadsPage' });
          })
      }
      .width('100%')

      if (this.items.length === 0 && this.notices.length === 0) {
        Text('还没有下载任务，在应用详情页点「下载」后会出现在这里')
          .fontSize(12)
          .fontColor(Theme.textSub)
          .width('100%')
      }

      // 有下载记录的应用：记录 + 内嵌的「有新版」提醒
      ForEach(this.shownItems(), (item: DownloadItem) => {
        DownloadItemCard({
          item: item,
          notice: this.noticeOf(item.appId) ?? EMPTY_NOTICE,
          onChanged: (): void => {
            this.refresh();
          },
          onOpenApp: (id: string): void => {
            this.onOpenApp(id);
          }
        })
      }, (item: DownloadItem) => {
        const n: UpdateNotice | null = this.noticeOf(item.appId);
        const nk: string = n === null ? '' : `${n.installedTag}>${n.latestTag}`;
        return `${item.tid}|${item.status}|${item.percent}|${item.alive}|${item.stateText}|${nk}`;
      })

      // 只有版本登记、没有下载记录的应用
      ForEach(this.shownOrphans(), (n: UpdateNotice) => {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(n.appName)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(Theme.textMain)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(`有新版本 ${n.installedTag} → ${n.latestTag}`)
              .fontSize(12)
              .fontColor(Theme.primary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text('去下载')
            .fontSize(12)
            .fontColor(Theme.primary)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(14)
            .backgroundColor(Theme.primaryLight)
            .flexShrink(0)
        }
        .width('100%')
        .padding(14)
        .borderRadius(Theme.radius)
        .backgroundColor(Theme.card)
        .onClick(() => {
          this.onOpenApp(n.appId);
        })
      }, (n: UpdateNotice) => `${n.appId}|${n.installedTag}|${n.latestTag}`)

      if (this.hasMore()) {
        Text(this.moreText())
          .fontSize(12)
          .fontColor(Theme.textSub)
          .width('100%')
      }
    }
    .width('100%')
    .padding(14)
    .borderRadius(Theme.radius)
    .backgroundColor(Theme.card)
    .alignItems(HorizontalAlign.Start)
  }
}
